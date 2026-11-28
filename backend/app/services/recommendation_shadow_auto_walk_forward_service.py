from __future__ import annotations

from datetime import datetime, timezone
from typing import Any

from app.services.recommendation_shadow_multi_horizon_service import (
    RecommendationShadowMultiHorizonService,
)
from app.services.recommendation_shadow_walk_forward_plan_service import (
    RecommendationShadowWalkForwardPlanService,
)


class RecommendationShadowAutoWalkForwardService:
    """Plan and evaluate PIT walk-forward evidence across target horizons.

    This closes the gap between the persisted calibration dataset and the
    existing multi-horizon evaluator: folds are generated from real feature
    timestamps, purged before use, and then passed to the diagnostic evaluator.
    No successful result from this service is an investment recommendation.
    """

    DEFAULT_HORIZONS = (7, 30, 90, 180, 365)

    def __init__(
        self,
        *,
        plan_service: RecommendationShadowWalkForwardPlanService | None = None,
        multi_horizon_service: RecommendationShadowMultiHorizonService | None = None,
        minimum_folds_per_horizon: int = 3,
    ) -> None:
        if type(minimum_folds_per_horizon) is not int or minimum_folds_per_horizon < 2:
            raise ValueError("minimum_folds_per_horizon debe ser al menos 2.")
        self._plan_service = (
            plan_service
            if plan_service is not None
            else RecommendationShadowWalkForwardPlanService()
        )
        self._multi_horizon_service = (
            multi_horizon_service
            if multi_horizon_service is not None
            else RecommendationShadowMultiHorizonService()
        )
        self._minimum_folds_per_horizon = minimum_folds_per_horizon

    def evaluate(
        self,
        *,
        as_of: datetime,
        horizons: tuple[int, ...] | list[int] = DEFAULT_HORIZONS,
    ) -> dict[str, Any]:
        cutoff = self._aware_utc(as_of, "as_of")
        normalized_horizons = self._validate_horizons(horizons)

        plans: dict[str, dict[str, Any]] = {}
        folds_by_horizon: dict[int, list[dict[str, datetime]]] = {}
        for horizon in normalized_horizons:
            plan = self._plan_service.build(
                as_of=cutoff,
                horizon_days=horizon,
                require_benchmark=True,
            )
            folds = self._validate_plan(plan, horizon=horizon, cutoff=cutoff)
            plans[str(horizon)] = self._public_plan(plan)
            if len(folds) >= self._minimum_folds_per_horizon:
                folds_by_horizon[horizon] = folds

        evaluation = self._multi_horizon_service.evaluate(
            folds_by_horizon=folds_by_horizon,
            horizons=normalized_horizons,
        )

        return {
            "status": "shadow_auto_walk_forward_evaluated",
            "asOf": cutoff.isoformat(),
            "requestedHorizons": list(normalized_horizons),
            "minimumFoldsPerHorizon": self._minimum_folds_per_horizon,
            "plannedHorizonCount": len(folds_by_horizon),
            "plans": plans,
            "evaluation": evaluation,
            "advisoryStatus": "no_advice",
            "productionEligible": False,
            "policy": {
                "foldGeneration": "automatic_from_point_in_time_feature_timestamps",
                "foldAcceptance": "purged_counts_must_meet_minimums",
                "horizonEvaluation": "independent",
                "actions": "not_assigned",
                "automaticModelMutation": False,
                "productionEligibility": False,
            },
        }

    def _public_plan(self, plan: dict[str, Any]) -> dict[str, Any]:
        # Datetime fold objects are an internal hand-off to the evaluator. The
        # outward diagnostic keeps only serialized boundaries and counts.
        return {
            key: value
            for key, value in plan.items()
            if key != "folds"
        }

    def _validate_horizons(self, horizons: tuple[int, ...] | list[int]) -> tuple[int, ...]:
        if not isinstance(horizons, (tuple, list)) or not horizons:
            raise ValueError("Se requiere una secuencia ordenada de horizontes.")
        if any(type(value) is not int or value <= 0 for value in horizons):
            raise ValueError("Todos los horizontes deben ser enteros positivos.")
        if len(set(horizons)) != len(horizons):
            raise ValueError("Los horizontes no pueden repetirse.")
        return tuple(horizons)

    def _validate_plan(
        self, plan: object, *, horizon: int, cutoff: datetime,
    ) -> list[dict[str, datetime]]:
        # Validate the planner hand-off before any evaluator can consume it.
        # Public metadata must describe exactly the folds actually evaluated.
        if not isinstance(plan, dict):
            raise ValueError("El plan debe ser un diccionario.")
        if type(plan.get("horizonDays")) is not int or plan["horizonDays"] != horizon:
            raise ValueError("El horizonte del plan no coincide con el solicitado.")
        if plan.get("productionEligible") is not False:
            raise ValueError("El plan requiere productionEligible=False.")
        folds = plan.get("folds")
        if not isinstance(folds, list):
            raise ValueError("Los folds del plan deben ser una lista.")
        count = plan.get("readyFoldCount")
        if type(count) is not int or count != len(folds):
            raise ValueError("readyFoldCount debe coincidir exactamente con los folds.")
        validated = []
        previous = None
        for fold in folds:
            if not isinstance(fold, dict):
                raise ValueError("Cada fold debe ser un diccionario temporal.")
            boundaries = tuple(
                self._aware_utc(fold.get(key), key)
                for key in ("train_end", "validation_end", "as_of")
            )
            train_end, validation_end, test_end = boundaries
            if not train_end < validation_end < test_end <= cutoff:
                raise ValueError("El fold debe cumplir train < validation < test <= as_of.")
            # Expanding folds can overlap or share validation endpoints.
            # Test endpoints must strictly advance, as required by the evaluator.
            if previous is not None and (
                test_end <= previous[2] or any(
                    current < earlier for current, earlier in zip(boundaries, previous)
                )
            ):
                raise ValueError("Los folds deben estar ordenados y no repetirse.")
            previous = boundaries
            validated.append({**fold, **dict(zip(
                ("train_end", "validation_end", "as_of"), boundaries,
            ))})
        return validated

    def _aware_utc(self, value: datetime, field: str) -> datetime:
        if not isinstance(value, datetime):
            raise ValueError(f"{field} debe ser datetime.")
        if value.tzinfo is None or value.utcoffset() is None:
            raise ValueError(f"{field} debe incluir zona horaria.")
        return value.astimezone(timezone.utc)
