"""Monetary closed-trade statistics, never portfolio/equity risk or advice."""
from datetime import date, datetime, timezone
import math
import re


def _number(value: object) -> float:
    if type(value) not in (int, float):
        raise ValueError("Invalid closed-trade amount.")
    try:
        result = float(value)
    except OverflowError as exc:
        raise ValueError("Closed-trade amount overflow.") from exc
    if not math.isfinite(result):
        raise ValueError("Non-finite closed-trade amount.")
    return result


def closed_trade_risk(artifact: dict) -> dict:
    """Summarize an already owner-verified artifact without mutating its evidence."""
    if not isinstance(artifact, dict) or artifact.get("ownerBindingVerified") is not True:
        raise ValueError("Unverified synthetic artifact.")
    if artifact.get("evidenceKind") != "synthetic_fixture":
        raise ValueError("Not synthetic evidence.")
    result = artifact.get("result")
    if not isinstance(result, dict):
        raise ValueError("Missing calculation.")
    for digest in (artifact.get("artifactHash"), result.get("resultFingerprint")):
        if not isinstance(digest, str) or re.fullmatch(r"[a-f0-9]{64}", digest) is None:
            raise ValueError("Invalid calculation identity.")
    for field in ("instrumentId", "currency"):
        if not isinstance(result.get(field), str) or not result[field]:
            raise ValueError("Missing instrument identity.")
    available, as_of = datetime.fromisoformat(artifact["createdAt"]), datetime.fromisoformat(result["asOf"])
    generated_at = datetime.now(timezone.utc)
    if (available.utcoffset() is None or as_of.utcoffset() is None
            or available < as_of or available > generated_at):
        raise ValueError("Invalid availability.")
    trades = result.get("trades")
    count = result.get("closedTradeCount")
    if not isinstance(trades, list) or type(count) is not int or count != len(trades):
        raise ValueError("Inconsistent closed-trade count.")
    wins = losses = flats = 0
    profit = loss = cumulative = peak = drawdown = 0.0
    previous = None
    for trade in trades:
        if not isinstance(trade, dict):
            raise ValueError("Invalid closed trade.")
        session_text = trade.get("exitSession")
        if not isinstance(session_text, str):
            raise ValueError("Missing exit session.")
        session = date.fromisoformat(session_text)
        if session.isoformat() != session_text or (previous is not None and session < previous) or session > as_of.date():
            raise ValueError("Non-chronological closed trades.")
        previous = session
        pnl = _number(trade.get("netPnl"))
        wins += pnl > 0
        losses += pnl < 0
        flats += pnl == 0
        profit = _number(profit + max(pnl, 0))
        loss = _number(loss + max(-pnl, 0))
        cumulative = _number(cumulative + pnl)
        peak = max(peak, cumulative)
        drawdown = max(drawdown, _number(peak - cumulative))
    if cumulative != _number(result.get("totalNetPnl")):
        raise ValueError("Inconsistent total net PnL.")
    factor = _number(profit / loss) if loss else None
    return {"schema": "athena.synthetic-closed-trade-risk.v1",
            "artifactHash": artifact["artifactHash"], "resultFingerprint": result["resultFingerprint"],
            "instrumentId": result["instrumentId"], "currency": result["currency"],
            "availableAt": artifact["createdAt"], "seriesAsOf": result["asOf"],
            "reportGeneratedAt": generated_at.isoformat(),
            "availabilityBasis": "artifact_created_at_not_report_generation",
            "basis": "closed_trade_net_pnl_excludes_open_positions",
            "grossAmountsBasis": "positive_and_absolute_negative_net_pnl_after_costs",
            "closedTradeCount": count, "winCount": wins, "lossCount": losses, "flatCount": flats,
            "grossProfit": profit, "grossLoss": loss, "totalNetPnl": cumulative,
            "maxClosedTradeDrawdown": drawdown, "profitFactor": factor,
            "winRate": wins / count if count else None,
            "ownerBindingVerified": True, "evidenceKind": "synthetic_fixture",
            "productionEligible": False, "outOfSampleValidated": False, "licenseVerified": False,
            "ordersEnabled": False, "automaticTrading": False,
            "capitalNormalized": False, "fullEquityDrawdownAvailable": False}
