"""Reject ambiguous horizon protocols before invoking the evaluator."""
import pytest

from app.services.recommendation_shadow_multi_horizon_service import (
    RecommendationShadowMultiHorizonService,
)


class Evaluator:
    def evaluate(self, **kwargs):
        pytest.fail("Invalid protocol reached evaluator")


@pytest.mark.parametrize("minimum", [True, False, 1.5, "3", None, 0, -1])
def test_minimum_requires_exact_positive_integer(minimum):
    with pytest.raises(ValueError):
        RecommendationShadowMultiHorizonService(
            walk_forward_service=Evaluator(), minimum_evaluated_horizons=minimum
        )


@pytest.mark.parametrize("horizons", [(True,), (1.5,), ("7",), (0,), (), (7, 7), {7}, None])
def test_invalid_horizons_do_not_reach_evaluator(horizons):
    service = RecommendationShadowMultiHorizonService(walk_forward_service=Evaluator())
    with pytest.raises(ValueError):
        service.evaluate(folds_by_horizon={1: ["sentinel"], 7: ["sentinel"]}, horizons=horizons)


@pytest.mark.parametrize("horizons", [(7, 30), [7, 30]])
def test_ordered_valid_horizons_preserve_missing_evidence(horizons):
    service = RecommendationShadowMultiHorizonService(walk_forward_service=Evaluator())
    result = service.evaluate(folds_by_horizon={}, horizons=horizons)
    assert result["requestedHorizons"] == [7, 30]
    assert result["evaluatedHorizonCount"] == 0
    assert result["status"] == "insufficient_multi_horizon_evidence"
    assert result["productionEligible"] is False
