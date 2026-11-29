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


@router.get("/{artifact_hash}/compare/{comparison_hash}")
def compare_artifacts(artifact_hash: str, comparison_hash: str,
                      account: Annotated[dict, Depends(current_account)]) -> dict:
    from app.api import rebound25_artifacts
    from app.services.rebound25_artifact_comparison_service import (
        IncompatibleArtifactComparison, compare_closed_trade_artifacts,
    )
    owner = account.get("id")
    if type(owner) is not int or owner <= 0:
        raise HTTPException(status_code=401, detail="Credenciales no válidas.")
    try:
        service = rebound25_artifacts.artifact_service
        service.initialize()
        # Both immutable inputs are verified from the same SQLite read snapshot.
        with service.repository._database.connect() as connection:
            connection.execute("BEGIN")
            left = service.get(owner_id=owner, artifact_hash=artifact_hash, connection=connection)
            right = service.get(owner_id=owner, artifact_hash=comparison_hash, connection=connection)
            return {"data": compare_closed_trade_artifacts(left, right)}
    except LookupError as exc:
        raise HTTPException(status_code=404, detail="Artefacto sintético no encontrado.") from exc
    except IncompatibleArtifactComparison as exc:
        raise HTTPException(status_code=400, detail="Simulaciones incompatibles para esta comparación.") from exc
    except Exception as exc:
        raise HTTPException(status_code=503, detail="Comparación de simulaciones no disponible.") from exc


@router.get("/{artifact_hash}/cost-sensitivity")
def get_cost_sensitivity(artifact_hash: str,
                         account: Annotated[dict, Depends(current_account)]) -> dict:
    from app.api import rebound25_artifacts
    from app.services.rebound25_cost_sensitivity_service import cost_sensitivity
    owner = account.get("id")
    if type(owner) is not int or owner <= 0:
        raise HTTPException(status_code=401, detail="Credenciales no válidas.")
    try:
        artifact = rebound25_artifacts.artifact_service.get(owner_id=owner, artifact_hash=artifact_hash)
        return {"data": cost_sensitivity(artifact)}
    except LookupError as exc:
        raise HTTPException(status_code=404, detail="Artefacto sintético no encontrado.") from exc
    except Exception as exc:
        raise HTTPException(status_code=503, detail="Sensibilidad de costes no disponible.") from exc
