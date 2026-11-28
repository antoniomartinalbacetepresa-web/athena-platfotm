"""Direct walk-forward entry must reject ambiguous controls before fitting."""
from datetime import datetime, timezone

import pytest

from app.services.recommendation_shadow_walk_forward_service import (
    RecommendationShadowWalkForwardService,
)


class ForbiddenConsumer:
    def build(self, **kwargs):
        pytest.fail("Invalid controls reached temporal split")


def service(**kwargs):
    return RecommendationShadowWalkForwardService(
        candidate_service=object(), split_service=ForbiddenConsumer(),
        macro_preprocessing_service=object(), macro_comparison_service=object(),
        **kwargs,
    )


@pytest.mark.parametrize("minimum", [True, False, 2.9, "3", None, 0, 1])
def test_minimum_must_be_exact_integer_before_dependencies(minimum):
    with pytest.raises(ValueError):
        service(minimum_evaluated_folds=minimum)


@pytest.mark.parametrize("horizon", [True, False, 1.5, "30", None, 0, -1])
def test_invalid_horizon_never_reaches_split(horizon):
    fold = {name: datetime(2026, month, 1, tzinfo=timezone.utc)
            for name, month in [("train_end", 1), ("validation_end", 2), ("as_of", 3)]}
    with pytest.raises(ValueError):
        service().evaluate(folds=[fold, dict(fold, as_of=datetime(2026, 4, 1, tzinfo=timezone.utc))], horizon_days=horizon)


@pytest.mark.parametrize("folds", [None, {}, "ab", [None, None], [{}, None]])
def test_invalid_fold_container_raises_protocol_error(folds):
    with pytest.raises(ValueError):
        service().evaluate(folds=folds, horizon_days=30)
