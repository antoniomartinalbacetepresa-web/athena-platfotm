"""Invalid calibration requests must fail before any persistent access."""
from datetime import datetime, timezone

import pytest

from app.services.recommendation_shadow_calibration_dataset_service import (
    RecommendationShadowCalibrationDatasetService,
)


class ForbiddenRepository:
    def initialize(self):
        pytest.fail("Invalid input reached persistent storage")


@pytest.mark.parametrize("overrides", [
    {"horizon_days": True}, {"horizon_days": False},
    {"horizon_days": 1.5}, {"horizon_days": "30"},
    {"horizon_days": 0}, {"horizon_days": -1},
    {"require_benchmark": "false"}, {"require_benchmark": 1},
    {"require_benchmark": None}, {"as_of": "2026-01-01"},
    {"as_of": None}, {"as_of": datetime(2026, 1, 1)},
])
def test_invalid_request_is_rejected_before_storage(overrides):
    service = RecommendationShadowCalibrationDatasetService.__new__(
        RecommendationShadowCalibrationDatasetService
    )
    service._shadow_repository = ForbiddenRepository()
    arguments = {"as_of": datetime(2026, 1, 1, tzinfo=timezone.utc)}
    with pytest.raises(ValueError):
        service.build(**(arguments | overrides))
