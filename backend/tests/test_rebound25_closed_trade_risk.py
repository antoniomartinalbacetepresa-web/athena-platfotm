from copy import deepcopy
from datetime import datetime, timezone
from fastapi import FastAPI
from fastapi.testclient import TestClient
import pytest
from app.api import rebound25_artifact_risk as api, rebound25_artifacts
from app.api.rebound25_synthetic import Rebound25ParametersRequest
from app.database.athena_database import AthenaDatabase
from app.services.rebound25_artifact_service import Rebound25ArtifactService
from app.services.rebound25_closed_trade_risk_service import closed_trade_risk


def evidence(pnls):
    return {'ownerBindingVerified': True, 'evidenceKind': 'synthetic_fixture', 'artifactHash': 'a'*64,
        'createdAt': '2026-11-28T10:00:00+00:00', 'result': {'resultFingerprint': 'b'*64,
        'instrumentId': 'SYNTHETIC-LAB-25', 'currency': 'USD', 'asOf': '2026-02-09T18:00:00+00:00',
        'closedTradeCount': len(pnls), 'totalNetPnl': sum(pnls),
        'trades': [{'netPnl': pnl, 'exitSession': f'2026-02-{i+1:02d}'} for i,pnl in enumerate(pnls)]}}

@pytest.mark.parametrize('pnls,expected', [([], (0,0,0,0.,0.,0.,None,None)),
    ([5.,0.,3.], (2,0,1,8.,0.,0.,None,2/3)), ([-2.,-3.], (0,2,0,0.,5.,5.,0.,0.)),
    ([4.,-6.,3.,-2.,5.], (3,2,0,12.,8.,6.,1.5,.6))])
def test_statistics(pnls, expected):
    artifact = evidence(pnls)
    artifact['result']['openPosition'] = {'hypotheticalLiquidation': {'netPnlAfterAllCosts': -999999}}
    original = deepcopy(artifact)
    result = closed_trade_risk(artifact)
    assert tuple(result[key] for key in ('winCount','lossCount','flatCount','grossProfit','grossLoss','maxClosedTradeDrawdown','profitFactor','winRate')) == expected
    assert result['totalNetPnl'] == sum(pnls)
    assert result['availableAt'] == artifact['createdAt']
    assert datetime.fromisoformat(result['availableAt']) <= datetime.fromisoformat(result['reportGeneratedAt']) <= datetime.now(timezone.utc)
    assert result['availabilityBasis'] == 'artifact_created_at_not_report_generation'
    assert result['capitalNormalized'] is result['fullEquityDrawdownAvailable'] is result['licenseVerified'] is False
    assert artifact == original

@pytest.mark.parametrize('bad', [True,'1',None,float('nan'),float('inf'),-float('inf'),10**400])
def test_invalid_amounts(bad):
    artifact = evidence([1.])
    artifact['result']['trades'][0]['netPnl'] = bad
    with pytest.raises(ValueError): closed_trade_risk(artifact)

@pytest.mark.parametrize('pnls', [[1e308,1e308],[-1e308,-1e308],[1e308,-1e308,-1e308]])
def test_overflow(pnls):
    with pytest.raises(ValueError): closed_trade_risk(evidence(pnls))

@pytest.mark.parametrize('defect', ['count','boolcount','total','order','date','future'])
def test_corruption(defect):
    artifact = evidence([1.,-2.]); result = artifact['result']
    if defect == 'count': result['closedTradeCount'] = 3
    elif defect == 'boolcount': result['closedTradeCount'] = True
    elif defect == 'total': result['totalNetPnl'] = 99
    elif defect == 'order': result['trades'].reverse()
    elif defect == 'date': result['trades'][0]['exitSession'] = '2026-02-30'
    else: result['trades'][1]['exitSession'] = '2027-01-01'
    with pytest.raises(ValueError): closed_trade_risk(artifact)


def test_api_ownership_and_tamper(tmp_path, monkeypatch):
    service = Rebound25ArtifactService(AthenaDatabase(tmp_path/'risk.db'))
    parameters = Rebound25ParametersRequest.model_validate({'takeProfitPct':2.,'stopLossPct':1.,
        'maxHoldingSessions':5,'commissionBps':1.,'spreadBps':10.,'slippageBps':5.,
        'orderUnits':1.,'minAverageVolume':1.,'maxVolumeParticipation':.01,'minRelativeVolume':0.})
    artifact = service.create(owner_id=17, fixture_id='synthetic-rebound25-demo-v1', parameters=parameters)
    monkeypatch.setattr(rebound25_artifacts, 'artifact_service', service)
    app = FastAPI(); app.include_router(api.router); client = TestClient(app)
    path = '/api/v1/research/strategies/rebound25/artifacts/'+artifact['artifactHash']+'/closed-trade-risk'
    original_get = service.get
    monkeypatch.setattr(service, 'get', lambda **kwargs: pytest.fail('anonymous read private evidence'))
    assert client.get(path).status_code == 401
    monkeypatch.setattr(service, 'get', original_get)
    app.dependency_overrides[api.current_account] = lambda: {'id':17}
    response = client.get(path)
    assert response.status_code == 200, response.text
    risk = response.json()['data']
    assert risk['artifactHash'] == artifact['artifactHash']
    assert risk['totalNetPnl'] == artifact['result']['totalNetPnl']
    assert risk['lossCount'] == 1 and risk['maxClosedTradeDrawdown'] > 0
    assert service.get(owner_id=17, artifact_hash=artifact['artifactHash']) == artifact
    app.dependency_overrides[api.current_account] = lambda: {'id':19}
    assert client.get(path).status_code == 404
    app.dependency_overrides[api.current_account] = lambda: {'id':17}
    with service.repository._database.connect() as connection:
        connection.execute("UPDATE athena_rebound25_synthetic_artifacts SET result_json='private-secret-corruption'")
    response = client.get(path)
    assert response.status_code == 503
    assert response.json() == {'detail':'Diagnóstico de simulación no disponible.'}


def test_future_artifact_availability_rejected():
    artifact = evidence([])
    artifact['createdAt'] = '9999-01-01T00:00:00+00:00'
    with pytest.raises(ValueError): closed_trade_risk(artifact)
