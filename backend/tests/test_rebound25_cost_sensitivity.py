"""Costs are recomputed on the same trusted artificial bars; no variants saved."""
from copy import deepcopy

from fastapi import FastAPI
from fastapi.testclient import TestClient
import pytest

from app.api import rebound25_artifact_risk as api, rebound25_artifacts
from app.api.rebound25_synthetic import Rebound25ParametersRequest
from app.database.athena_database import AthenaDatabase
from app.services.rebound25_artifact_service import Rebound25ArtifactService
from app.services.rebound25_cost_sensitivity_service import cost_sensitivity


PARAMETERS = {'takeProfitPct': 2., 'stopLossPct': 1., 'maxHoldingSessions': 5,
              'commissionBps': 1., 'spreadBps': 10., 'slippageBps': 5.,
              'orderUnits': 1., 'minAverageVolume': 1., 'maxVolumeParticipation': .01,
              'minRelativeVolume': 0.}


def create(tmp_path, **overrides):
    service = Rebound25ArtifactService(AthenaDatabase(tmp_path / 'stress.db'))
    artifact = service.create(owner_id=17, fixture_id='synthetic-rebound25-demo-v1',
                              parameters=Rebound25ParametersRequest.model_validate(PARAMETERS | overrides))
    return service, artifact


def test_costs_recomputed_without_mutation_or_persistence(tmp_path):
    service, artifact = create(tmp_path)
    original = deepcopy(artifact)
    report = cost_sensitivity(artifact)
    assert artifact == original
    assert report['artifactHash'] == artifact['artifactHash']
    assert report['availableAt'] == artifact['createdAt']
    assert report['seriesAsOf'] == artifact['result']['asOf']
    assert report['strategyWinner'] is None
    baseline, double, quadruple = report['scenarios']
    assert baseline['resultFingerprint'] == artifact['result']['resultFingerprint']
    assert baseline['totalNetPnl'] == artifact['result']['totalNetPnl']
    assert baseline['deltaNetPnlFromBaseline'] == 0
    for scenario, multiplier in zip(report['scenarios'], (1, 2, 4)):
        assert scenario['status'] == 'calculated'
        assert scenario['costAssumptions'] == {
            key: artifact['result']['parameters'][key] * multiplier
            for key in ('commission_bps', 'spread_bps', 'slippage_bps')}
        assert scenario['totalNetPnl'] - baseline['totalNetPnl'] == scenario['deltaNetPnlFromBaseline']
    assert baseline['totalNetPnl'] > double['totalNetPnl'] > quadruple['totalNetPnl']
    assert report['availabilityBasis'] == 'input_artifact_created_at_not_stress_report'
    assert report['stressPrecommitted'] is False
    assert report['readOnly'] is True
    for key in ('productionEligible', 'outOfSampleValidated', 'licenseVerified', 'ordersEnabled',
                'automaticTrading', 'capitalNormalized', 'fullEquityDrawdownAvailable'):
        assert report[key] is False
    assert service.list(owner_id=17)['returnedCount'] == 1
    assert service.get(owner_id=17, artifact_hash=artifact['artifactHash']) == original


def test_zero_costs_remain_zero_and_results_identical(tmp_path):
    _, artifact = create(tmp_path, commissionBps=0., spreadBps=0., slippageBps=0.)
    report = cost_sensitivity(artifact)
    assert all(s['resultFingerprint'] == artifact['result']['resultFingerprint']
               and s['deltaNetPnlFromBaseline'] == 0 for s in report['scenarios'])


def test_impossible_stressed_exit_cost_is_unavailable_not_fabricated(tmp_path):
    _, artifact = create(tmp_path, spreadBps=6000., slippageBps=0.)
    report = cost_sensitivity(artifact)
    assert report['scenarios'][0]['status'] == 'calculated'
    assert report['scenarios'][1]['status'] == 'calculated'
    assert report['scenarios'][2] == {'multiplier': 4, 'status': 'unavailable',
                                     'reason': 'invalid_stressed_cost_assumptions'}


@pytest.mark.parametrize('defect', ['owner', 'kind', 'fixture', 'request', 'result'])
def test_corrupt_or_non_synthetic_baseline_rejected(tmp_path, defect):
    _, artifact = create(tmp_path)
    if defect == 'owner': artifact['ownerBindingVerified'] = False
    elif defect == 'kind': artifact['evidenceKind'] = 'real'
    elif defect == 'fixture': artifact['serverFixtureGenerated'] = False
    elif defect == 'request': artifact['request']['bars'][0]['volume'] = 999
    else: artifact['result']['parameters']['commission_bps'] = 99
    with pytest.raises(ValueError):
        cost_sensitivity(artifact)


def test_private_api_auth_owner_isolation_corruption_and_no_side_effect(tmp_path, monkeypatch):
    service, artifact = create(tmp_path)
    monkeypatch.setattr(rebound25_artifacts, 'artifact_service', service)
    app = FastAPI()
    app.include_router(api.router)
    client = TestClient(app)
    path = '/api/v1/research/strategies/rebound25/artifacts/' + artifact['artifactHash'] + '/cost-sensitivity'
    assert client.get(path).status_code == 401
    app.dependency_overrides[api.current_account] = lambda: {'id': 17}
    response = client.get(path)
    assert response.status_code == 200, response.text
    assert response.json()['data']['artifactHash'] == artifact['artifactHash']
    assert client.get(path).json()['data']['scenarios'] == response.json()['data']['scenarios']
    assert service.list(owner_id=17)['returnedCount'] == 1
    assert client.post(path).status_code == 405
    app.dependency_overrides[api.current_account] = lambda: {'id': 19}
    assert client.get(path).status_code == 404
    app.dependency_overrides[api.current_account] = lambda: {'id': True}
    assert client.get(path).status_code == 401
    app.dependency_overrides[api.current_account] = lambda: {'id': 17}
    with service.repository._database.connect() as connection:
        connection.execute("UPDATE athena_rebound25_synthetic_artifacts SET result_json='private-secret-corruption'")
    response = client.get(path)
    assert response.status_code == 503
    assert 'private-secret' not in response.text
