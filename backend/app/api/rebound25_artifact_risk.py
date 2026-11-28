"""Read-only owner-scoped risk diagnostics for artificial closed trades."""
from typing import Annotated
from fastapi import APIRouter, Depends, HTTPException
from app.api.auth import current_account
from app.services.rebound25_closed_trade_risk_service import closed_trade_risk

router = APIRouter(prefix="/api/v1/research/strategies/rebound25/artifacts",
                   tags=["private-synthetic-strategy-risk"])


@router.get("/{artifact_hash}/closed-trade-risk")
def get_closed_trade_risk(artifact_hash: str,
                          account: Annotated[dict, Depends(current_account)]) -> dict:
    from app.api import rebound25_artifacts
    owner = account.get("id")
    if type(owner) is not int or owner <= 0:
        raise HTTPException(status_code=401, detail="Credenciales no válidas.")
    try:
        artifact = rebound25_artifacts.artifact_service.get(owner_id=owner, artifact_hash=artifact_hash)
        return {"data": closed_trade_risk(artifact)}
    except LookupError as exc:
        raise HTTPException(status_code=404, detail="Artefacto sintético no encontrado.") from exc
    except Exception as exc:
        raise HTTPException(status_code=503, detail="Diagnóstico de simulación no disponible.") from exc
