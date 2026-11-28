from copy import deepcopy
from datetime import datetime
from fastapi import FastAPI
from fastapi.testclient import TestClient
import pytest
from app.api import rebound25_artifact_risk as api, rebound25_artifacts
from app.api.rebound25_synthetic import Rebound25ParametersRequest
from app.database.athena_database import AthenaDatabase
from app.services.rebound25_artifact_service import Rebound25ArtifactService
from app.services.rebound25_artifact_comparison_service import IncompatibleArtifactComparison, compare_closed_trade_artifacts

PARAMETERS = {'takeProfitPct':2.,'stopLossPct':1.,'maxHoldingSessions':5,
    'commissionBps':1.,'spreadBps':10.,'slippageBps':5.,'orderUnits':1.,
    'minAverageVolume':1.,'maxVolumeParticipation':.01,'minRelativeVolume':0.}

@pytest.fixture
def context(tmp_path, monkeypatch):
    service = Rebound25ArtifactService(AthenaDatabase(tmp_path/'comparison.db'))
    def create(owner=17, **overrides):
        return service.create(owner_id=owner, fixture_id='synthetic-rebound25-demo-v1',
            parameters=Rebound25ParametersRequest.model_validate({**PARAMETERS, **overrides}))
    left, right = create(), create(commissionBps=3., orderUnits=2.)
    monkeypatch.setattr(rebound25_artifacts, 'artifact_service', service)
    app = FastAPI(); app.include_router(api.router)
    app.dependency_overrides[api.current_account] = lambda: {'id':17}
    return service, create, left, right, app, TestClient(app)

def path(left, right):
    return '/api/v1/research/strategies/rebound25/artifacts/'+left['artifactHash']+'/compare/'+right['artifactHash']

def test_metrics_costs_units_and_no_mutation(context):
    service, _, left, right, _, client = context
    original = deepcopy((left, right))
    response = client.get(path(left, right)); assert response.status_code == 200, response.text
    data = response.json()['data']
    assert data['schema'] == 'athena.synthetic-closed-trade-comparison.v1'
    assert data['basis'] == 'same_server_fixture_closed_net_pnl_not_alpha'
    assert data['deltaNetPnl'] == right['result']['totalNetPnl'] - left['result']['totalNetPnl']
    assert data['deltaMaxClosedTradeDrawdown'] == data['right']['maxClosedTradeDrawdown'] - data['left']['maxClosedTradeDrawdown']
    assert data['changedParameters'] == ['commission_bps','order_units']
    assert data['sameCostAssumptions'] is data['samePositionUnits'] is data['capitalAndExposureComparable'] is False
    assert data['strategyWinner'] is None
    assert datetime.fromisoformat(data['reportGeneratedAt']) >= max(datetime.fromisoformat(data[side]['reportGeneratedAt']) for side in ('left','right'))
    assert service.get(owner_id=17, artifact_hash=left['artifactHash']) == original[0]
    assert service.get(owner_id=17, artifact_hash=right['artifactHash']) == original[1]
    with service.repository._database.connect() as connection:
        assert connection.execute('SELECT COUNT(*) FROM athena_rebound25_synthetic_artifacts').fetchone()[0] == 2

def test_same_costs_and_units_different_strategy_parameters(context):
    _, create, left, _, _, client = context
    data = client.get(path(left, create(takeProfitPct=3.))).json()['data']
    assert data['sameCostAssumptions'] is data['samePositionUnits'] is True
    assert data['changedParameters'] == ['take_profit_pct']

@pytest.mark.parametrize('field', ['fixtureId','instrumentId','currency','asOf','inputFingerprint'])
def test_incompatible_inputs_rejected(context, field):
    _, _, left, right, _, _ = context
    right = deepcopy(right)
    if field == 'fixtureId': right[field] = 'different'
    else: right['result'][field] = 'c'*64 if field == 'inputFingerprint' else 'different'
    with pytest.raises(IncompatibleArtifactComparison): compare_closed_trade_artifacts(left, right)

def test_same_foreign_missing_corruption_and_anonymous(context, monkeypatch):
    service, create, left, right, app, client = context
    assert client.get(path(left,left)).status_code == 400
    foreign = create(owner=19, takeProfitPct=3.)
    with service.repository._database.connect() as connection:
        connection.execute("UPDATE athena_rebound25_synthetic_artifacts SET result_json='secret-corruption' WHERE owner_id=19")
    assert client.get(path(left,foreign)).status_code == 404
    assert client.get(path(foreign,left)).status_code == 404
    assert client.get(path(left,{'artifactHash':'0'*64})).status_code == 404
    app.dependency_overrides.clear()
    monkeypatch.setattr(service, 'get', lambda **kwargs: pytest.fail('unauthenticated evidence read'))
    assert client.get(path(left,right)).status_code == 401
    monkeypatch.undo()
    monkeypatch.setattr(rebound25_artifacts, 'artifact_service', service)
    app.dependency_overrides[api.current_account] = lambda: {'id':17}
    with service.repository._database.connect() as connection:
        connection.execute("UPDATE athena_rebound25_synthetic_artifacts SET result_json='secret-corruption' WHERE artifact_hash=?",(right['artifactHash'],))
    response = client.get(path(left,right))
    assert response.status_code == 503
    assert response.json() == {'detail':'Comparación de simulaciones no disponible.'}


def test_both_reads_share_one_transaction_snapshot(context, monkeypatch):
    service, _, left, right, _, client = context
    original_get = service.get
    connections = []
    def tracked_get(**kwargs):
        connection = kwargs['connection']
        assert connection.in_transaction
        connections.append(connection)
        return original_get(**kwargs)
    monkeypatch.setattr(service, 'get', tracked_get)
    assert client.get(path(left,right)).status_code == 200
    assert len(connections) == 2 and connections[0] is connections[1]


def test_delta_overflow_rejected_and_api_sanitized(context, monkeypatch):
    service, _, left, right, _, client = context
    left, right = deepcopy(left), deepcopy(right)
    for artifact, pnl in ((left,1e308),(right,-1e308)):
        result = artifact['result']
        result['totalNetPnl'] = pnl
        result['closedTradeCount'] = 1
        result['trades'] = [{'exitSession':'2026-02-01','netPnl':pnl}]
    with pytest.raises(ValueError, match='overflow'):
        compare_closed_trade_artifacts(left,right)
    monkeypatch.setattr(service, 'get', lambda artifact_hash, **kwargs: left if artifact_hash == left['artifactHash'] else right)
    response = client.get(path(left,right))
    assert response.status_code == 503
    assert response.json() == {'detail':'Comparación de simulaciones no disponible.'}


def test_incompatible_pair_api_returns_sanitized_400(context, monkeypatch):
    service, _, left, right, _, client = context
    right = deepcopy(right)
    right['result']['inputFingerprint'] = 'c'*64
    monkeypatch.setattr(service, 'get', lambda artifact_hash, **kwargs: left if artifact_hash == left['artifactHash'] else right)
    response = client.get(path(left,right))
    assert response.status_code == 400
    assert response.json() == {'detail':'Simulaciones incompatibles para esta comparación.'}
