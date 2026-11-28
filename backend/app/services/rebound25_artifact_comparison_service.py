"""Read-only comparison of owned artificial calculations, without ranking strategies."""
from datetime import datetime, timezone
import math
import re

from app.services.rebound25_closed_trade_risk_service import closed_trade_risk


class IncompatibleArtifactComparison(ValueError):
    """A valid pair cannot be compared under the same-fixture contract."""


def compare_closed_trade_artifacts(left: dict, right: dict) -> dict:
    if left.get("artifactHash") == right.get("artifactHash"):
        raise IncompatibleArtifactComparison("Distinct artifacts required.")
    for record in (left, right):
        fingerprint = record.get("result", {}).get("inputFingerprint")
        if not isinstance(fingerprint, str) or re.fullmatch(r"[a-f0-9]{64}", fingerprint) is None:
            raise ValueError("Invalid input fingerprint.")
    if left.get("fixtureId") != right.get("fixtureId") or any(
        left["result"].get(field) != right["result"].get(field)
        for field in ("instrumentId", "currency", "asOf", "inputFingerprint")
    ):
        raise IncompatibleArtifactComparison("Different input evidence.")
    left_risk, right_risk = closed_trade_risk(left), closed_trade_risk(right)
    left_parameters, right_parameters = left["result"].get("parameters"), right["result"].get("parameters")
    if not isinstance(left_parameters, dict) or not isinstance(right_parameters, dict):
        raise ValueError("Missing parameter protocols.")
    required = ("commission_bps", "spread_bps", "slippage_bps", "order_units")
    if any(key not in parameters for parameters in (left_parameters, right_parameters) for key in required):
        raise ValueError("Missing comparison assumptions.")
    delta_pnl = right_risk["totalNetPnl"] - left_risk["totalNetPnl"]
    delta_drawdown = right_risk["maxClosedTradeDrawdown"] - left_risk["maxClosedTradeDrawdown"]
    if not math.isfinite(delta_pnl) or not math.isfinite(delta_drawdown):
        raise ValueError("Comparison overflow.")
    generated = datetime.now(timezone.utc)
    if any(datetime.fromisoformat(risk["reportGeneratedAt"]) > generated for risk in (left_risk, right_risk)):
        raise ValueError("Invalid report chronology.")
    return {"schema": "athena.synthetic-closed-trade-comparison.v1",
            "basis": "same_server_fixture_closed_net_pnl_not_alpha",
            "left": left_risk, "right": right_risk,
            "deltaNetPnl": delta_pnl, "deltaMaxClosedTradeDrawdown": delta_drawdown,
            "changedParameters": sorted(key for key in left_parameters.keys() | right_parameters.keys()
                                        if left_parameters.get(key) != right_parameters.get(key)),
            "sameCostAssumptions": all(left_parameters[key] == right_parameters[key] for key in required[:3]),
            "samePositionUnits": left_parameters["order_units"] == right_parameters["order_units"],
            "capitalAndExposureComparable": False, "strategyWinner": None,
            "reportGeneratedAt": generated.isoformat(),
            "ownerBindingVerified": True, "evidenceKind": "synthetic_fixture",
            "licenseVerified": False, "productionEligible": False,
            "outOfSampleValidated": False, "ordersEnabled": False,
            "automaticTrading": False, "capitalNormalized": False}
