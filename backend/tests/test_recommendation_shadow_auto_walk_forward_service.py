from datetime import datetime, timezone

import pytest

from app.services.recommendation_shadow_auto_walk_forward_service import (
    RecommendationShadowAutoWalkForwardService,
)


class FakePlanService:
    def __init__(self, fold_counts):
        self.fold_counts = fold_counts
        self.calls = []

    def build(self, **kwargs):
        self.calls.append(kwargs)
        horizon = kwargs["horizon_days"]
        folds = [
            {
                "train_end": datetime(2024, 1, index + 1, tzinfo=timezone.utc),
                "validation_end": datetime(2024, 2, index + 1, tzinfo=timezone.utc),
                "as_of": datetime(2024, 3, index + 1, tzinfo=timezone.utc),
            }
            for index in range(self.fold_counts.get(horizon, 0))
        ]
        return {
            "status": "shadow_walk_forward_plan_ready" if folds else "insufficient",
            "horizonDays": horizon,
            "readyFoldCount": len(folds),
            "folds": folds,
            "diagnostics": [],
            "productionEligible": False,
        }


class FakeMultiHorizonService:
    def __init__(self):
        self.calls = []

    def evaluate(self, **kwargs):
        self.calls.append(kwargs)
        return {
            "status": "shadow_multi_horizon_evaluated",
            "requestedHorizons": list(kwargs["horizons"]),
            "productionEligible": False,
        }


def test_automatically_passes_only_horizons_with_enough_purged_folds():
    plan = FakePlanService({7: 3, 30: 2, 90: 4})
    multi = FakeMultiHorizonService()
    service = RecommendationShadowAutoWalkForwardService(
        plan_service=plan,
        multi_horizon_service=multi,
        minimum_folds_per_horizon=3,
    )

    result = service.evaluate(
        as_of=datetime(2025, 1, 1, tzinfo=timezone.utc),
        horizons=(7, 30, 90),
    )

    assert result["plannedHorizonCount"] == 2
    assert set(multi.calls[0]["folds_by_horizon"]) == {7, 90}
    assert len(multi.calls[0]["folds_by_horizon"][7]) == 3
    assert len(multi.calls[0]["folds_by_horizon"][90]) == 4
    assert multi.calls[0]["horizons"] == (7, 30, 90)
    assert all(call["require_benchmark"] is True for call in plan.calls)
    assert all("folds" not in public_plan for public_plan in result["plans"].values())
    assert result["advisoryStatus"] == "no_advice"
    assert result["productionEligible"] is False


def test_missing_horizon_evidence_is_not_silently_imputed():
    plan = FakePlanService({7: 1, 30: 0})
    multi = FakeMultiHorizonService()
    service = RecommendationShadowAutoWalkForwardService(
        plan_service=plan,
        multi_horizon_service=multi,
        minimum_folds_per_horizon=3,
    )

    result = service.evaluate(
        as_of=datetime(2025, 1, 1, tzinfo=timezone.utc),
        horizons=(7, 30),
    )

    assert result["plannedHorizonCount"] == 0
    assert multi.calls[0]["folds_by_horizon"] == {}
    assert result["plans"]["7"]["readyFoldCount"] == 1
    assert result["plans"]["30"]["readyFoldCount"] == 0


def test_requires_timezone_aware_cutoff():
    service = RecommendationShadowAutoWalkForwardService(
        plan_service=FakePlanService({}),
        multi_horizon_service=FakeMultiHorizonService(),
    )

    with pytest.raises(ValueError, match="zona horaria"):
        service.evaluate(as_of=datetime(2025, 1, 1), horizons=(30,))


def test_rejects_duplicate_or_non_positive_horizons():
    service = RecommendationShadowAutoWalkForwardService(
        plan_service=FakePlanService({}),
        multi_horizon_service=FakeMultiHorizonService(),
    )
    cutoff = datetime(2025, 1, 1, tzinfo=timezone.utc)

    with pytest.raises(ValueError, match="repetirse"):
        service.evaluate(as_of=cutoff, horizons=(30, 30))
    with pytest.raises(ValueError, match="positivos"):
        service.evaluate(as_of=cutoff, horizons=(0, 30))


def test_minimum_folds_per_horizon_cannot_drop_below_walk_forward_requirement():
    with pytest.raises(ValueError, match="al menos 2"):
        RecommendationShadowAutoWalkForwardService(minimum_folds_per_horizon=1)


@pytest.mark.parametrize("minimum", [2.9, 3.0, True, "3", None])
def test_minimum_fold_count_requires_exact_integer(minimum):
    with pytest.raises(ValueError):
        RecommendationShadowAutoWalkForwardService(minimum_folds_per_horizon=minimum)


@pytest.mark.parametrize("horizons", [("7",), (True,), (7.0,), (7.9,), "7", {7}, None])
def test_horizons_reject_coercion_and_unordered_containers(horizons):
    plan = FakePlanService({7: 3})
    multi = FakeMultiHorizonService()
    service = RecommendationShadowAutoWalkForwardService(plan_service=plan, multi_horizon_service=multi)
    with pytest.raises(ValueError):
        service.evaluate(as_of=datetime(2025, 1, 1, tzinfo=timezone.utc), horizons=horizons)
    assert plan.calls == multi.calls == []


class ModifiedPlanService(FakePlanService):
    def __init__(self, modify):
        super().__init__({7: 3})
        self.modify = modify

    def build(self, **kwargs):
        plan = super().build(**kwargs)
        return self.modify(plan)


def _set_plan(**values):
    return lambda plan: {**plan, **values}


@pytest.mark.parametrize("modify", [
    lambda plan: None,
    _set_plan(horizonDays=30), _set_plan(horizonDays=7.0),
    _set_plan(productionEligible=True), _set_plan(productionEligible=0),
    _set_plan(folds=()), _set_plan(readyFoldCount=99),
    _set_plan(readyFoldCount=3.0), _set_plan(readyFoldCount=True),
    lambda plan: {**plan, "folds": [plan["folds"][0]] * 3},
    lambda plan: {**plan, "folds": list(reversed(plan["folds"]))},
    lambda plan: {**plan, "folds": [{**fold, "train_end": fold["validation_end"]} for fold in plan["folds"]]},
    lambda plan: {**plan, "folds": [{**fold, "as_of": datetime(2026, 1, 1, tzinfo=timezone.utc)} for fold in plan["folds"]]},
    lambda plan: {**plan, "folds": [{**fold, "train_end": datetime(2024, 1, 1)} for fold in plan["folds"]]},
    lambda plan: {**plan, "folds": [None, *plan["folds"][1:]]},
])
def test_invalid_plan_fails_before_multi_horizon_evaluation(modify):
    multi = FakeMultiHorizonService()
    service = RecommendationShadowAutoWalkForwardService(
        plan_service=ModifiedPlanService(modify), multi_horizon_service=multi,
    )
    with pytest.raises(ValueError):
        service.evaluate(as_of=datetime(2025, 1, 1, tzinfo=timezone.utc), horizons=(7,))
    assert multi.calls == []


def test_ordered_list_horizons_keep_existing_callers_and_exact_counts():
    multi = FakeMultiHorizonService()
    result = RecommendationShadowAutoWalkForwardService(
        plan_service=FakePlanService({7: 3, 30: 2}), multi_horizon_service=multi,
    ).evaluate(as_of=datetime(2025, 1, 1, tzinfo=timezone.utc), horizons=[30, 7])
    assert result["requestedHorizons"] == [30, 7]
    assert result["plannedHorizonCount"] == len(multi.calls[0]["folds_by_horizon"]) == 1



def test_valid_expanding_folds_can_share_validation_endpoints():
    def shared_endpoints(plan):
        for fold in plan["folds"]:
            fold["validation_end"] = datetime(2024, 2, 10, tzinfo=timezone.utc)
        return plan

    multi = FakeMultiHorizonService()
    result = RecommendationShadowAutoWalkForwardService(
        plan_service=ModifiedPlanService(shared_endpoints), multi_horizon_service=multi,
    ).evaluate(as_of=datetime(2025, 1, 1, tzinfo=timezone.utc), horizons=(7,))
    assert result["plannedHorizonCount"] == 1
    assert len(multi.calls[0]["folds_by_horizon"][7]) == 3


def test_backward_test_boundary_is_rejected_even_when_train_advances():
    def retreat(plan):
        plan["folds"][1]["as_of"] = datetime(2024, 2, 28, tzinfo=timezone.utc)
        return plan

    multi = FakeMultiHorizonService()
    with pytest.raises(ValueError, match="ordenados"):
        RecommendationShadowAutoWalkForwardService(
            plan_service=ModifiedPlanService(retreat), multi_horizon_service=multi,
        ).evaluate(as_of=datetime(2025, 1, 1, tzinfo=timezone.utc), horizons=(7,))
    assert multi.calls == []


def test_shared_test_endpoints_are_rejected_before_real_evaluator():
    def repeated_end(plan):
        plan["folds"][1]["as_of"] = plan["folds"][0]["as_of"]
        return plan
    multi = FakeMultiHorizonService()
    with pytest.raises(ValueError, match="ordenados"):
        RecommendationShadowAutoWalkForwardService(
            plan_service=ModifiedPlanService(repeated_end), multi_horizon_service=multi,
        ).evaluate(as_of=datetime(2025, 1, 1, tzinfo=timezone.utc), horizons=(7,))
    assert multi.calls == []
