"""Read-only synthetic cost stress: fixed strategy, never an optimization rule."""
from copy import deepcopy
from datetime import datetime, timezone
import math

from app.api.rebound25_synthetic import Rebound25ParametersRequest
from app.repositories.rebound25_artifact_repository import FIXTURE_ID, canonical_json
from app.services.rebound25_artifact_service import Rebound25ArtifactService, build_server_rebound25_fixture
from app.services.rebound25_closed_trade_risk_service import closed_trade_risk


COST_FIELDS = ("commission_bps", "spread_bps", "slippage_bps")


def cost_sensitivity(artifact: dict) -> dict:
    """Consume only a freshly owner-verified server artifact; do not persist variants."""
    if (artifact.get("fixtureId") != FIXTURE_ID
            or artifact.get("serverFixtureGenerated") is not True):
        raise ValueError("Not a server synthetic fixture.")
    baseline = closed_trade_risk(artifact)
    request = artifact["request"]
    original_parameters = Rebound25ParametersRequest.model_validate(request["parameters"])
    regenerated = build_server_rebound25_fixture(original_parameters)
    if (canonical_json(request) != canonical_json(regenerated)
            or canonical_json(artifact["result"]) != canonical_json(Rebound25ArtifactService._calculate(regenerated))):
        raise ValueError("Synthetic baseline no longer reproducible.")
    original_costs = {key: artifact["result"]["parameters"][key] for key in COST_FIELDS}
    aliases = dict(zip(COST_FIELDS, ("commissionBps", "spreadBps", "slippageBps")))
    scenarios = []
    for multiplier in (1, 2, 4):
        stressed_request = deepcopy(regenerated)
        costs = {key: original_costs[key] * multiplier for key in COST_FIELDS}
        try:
            if not all(math.isfinite(value) for value in costs.values()):
                raise ValueError("Non-finite stressed costs.")
            for key, value in costs.items():
                stressed_request["parameters"][aliases[key]] = value
            result = Rebound25ArtifactService._calculate(stressed_request)
            risk = closed_trade_risk({**artifact, "result": result})
            delta = result["totalNetPnl"] - baseline["totalNetPnl"]
            if not math.isfinite(delta):
                raise ValueError("Non-finite stressed delta.")
        except ValueError:
            if multiplier == 1:
                raise
            scenarios.append({"multiplier": multiplier, "status": "unavailable",
                              "reason": "invalid_stressed_cost_assumptions"})
            continue
        scenarios.append({"multiplier": multiplier, "status": "calculated",
                          "costAssumptions": costs, "resultFingerprint": result["resultFingerprint"],
                          "closedTradeCount": result["closedTradeCount"], "totalNetPnl": result["totalNetPnl"],
                          "maxClosedTradeDrawdown": risk["maxClosedTradeDrawdown"],
                          "deltaNetPnlFromBaseline": delta})
    return {"schema": "athena.synthetic-rebound25-cost-sensitivity.v1",
            "artifactHash": artifact["artifactHash"],
            "resultFingerprint": artifact["result"]["resultFingerprint"], "fixtureId": FIXTURE_ID,
            "availableAt": artifact["createdAt"], "seriesAsOf": artifact["result"]["asOf"],
            "reportGeneratedAt": datetime.now(timezone.utc).isoformat(),
            "stressDefinition": "multiply_commission_full_spread_slippage_only",
            "availabilityBasis": "input_artifact_created_at_not_stress_report",
            "stressPrecommitted": False,
            "readOnly": True, "scenarios": scenarios, "strategyWinner": None,
            "capitalNormalized": False, "fullEquityDrawdownAvailable": False,
            **Rebound25ArtifactService._flags()}
