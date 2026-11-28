"""Stable owner-scoped keyset pages, including timestamps shared by many rows."""
from datetime import datetime, timezone
from fastapi import FastAPI
from fastapi.testclient import TestClient
import pytest
from app.api import rebound25_artifacts as api
from app.api.rebound25_synthetic import Rebound25ParametersRequest
from app.database.athena_database import AthenaDatabase
from app.repositories import rebound25_artifact_repository as repo
from app.services.rebound25_artifact_service import Rebound25ArtifactService

PATH = '/api/v1/research/strategies/rebound25/artifacts'

@pytest.fixture
def context(tmp_path, monkeypatch):
    service = Rebound25ArtifactService(AthenaDatabase(tmp_path / 'pages.db'))
    monkeypatch.setattr(api, 'artifact_service', service)
    app = FastAPI()
    app.include_router(api.router)
    app.dependency_overrides[api.current_account] = lambda: {'id': 17}
    return service, TestClient(app)

def create(service, target, owner=17):
    parameters = Rebound25ParametersRequest.model_validate({
        'takeProfitPct': float(target), 'stopLossPct': 1.0, 'maxHoldingSessions': 5,
        'commissionBps': 1.0, 'spreadBps': 10.0, 'slippageBps': 5.0,
        'orderUnits': 1.0, 'minAverageVolume': 1.0,
        'maxVolumeParticipation': 0.01, 'minRelativeVolume': 0.0})
    return service.create(owner_id=owner, fixture_id=repo.FIXTURE_ID, parameters=parameters)

def test_tied_timestamps_replay_and_multiple_pages(context, monkeypatch):
    service, client = context
    class Fixed(datetime):
        @classmethod
        def now(cls, tz=None):
            return datetime(2026, 11, 1, tzinfo=timezone.utc)
    monkeypatch.setattr(repo, 'datetime', Fixed)
    records = [create(service, target) for target in (2, 3, 4, 5, 6)]
    expected = sorted(row['artifactHash'] for row in records)
    first = client.get(PATH, params={'limit': 2}).json()['data']
    assert [row['artifactHash'] for row in first['items']] == expected[:2]
    assert first['nextCursor'] == expected[1]
    assert create(service, 2) == records[0]
    rows, cursor = first['items'][:], first['nextCursor']
    while cursor is not None:
        response = client.get(PATH, params={'limit': 2, 'before': cursor})
        assert response.status_code == 200, response.text
        page = response.json()['data']
        rows.extend(page['items'])
        cursor = page['nextCursor']
    assert [row['artifactHash'] for row in rows] == expected
    assert len({row['artifactHash'] for row in rows}) == 5
    assert page['hasMore'] is False

def test_newer_insert_does_not_displace_older_page(context):
    service, client = context
    records = [create(service, target) for target in (2, 3, 4)]
    first = client.get(PATH, params={'limit': 2}).json()['data']
    newer = create(service, 5)
    second = client.get(PATH, params={'limit': 2, 'before': first['nextCursor']}).json()['data']
    hashes = [row['artifactHash'] for row in first['items'] + second['items']]
    assert hashes == [row['artifactHash'] for row in reversed(records)]
    assert newer['artifactHash'] not in hashes and second['nextCursor'] is None

@pytest.mark.parametrize('cursor', ['', 'bad', 'A' * 64, '0' * 64])
def test_unknown_cursor_404(context, cursor):
    _, client = context
    response = client.get(PATH, params={'before': cursor})
    assert response.status_code == 404
    assert response.json() == {'detail': 'Artefacto sintético no encontrado.'}

def test_foreign_cursor_not_decoded_or_used_as_filter(context):
    service, client = context
    foreign = create(service, 2, owner=19)
    create(service, 3)
    with service.repository._database.connect() as connection:
        connection.execute("UPDATE athena_rebound25_synthetic_artifacts SET request_json='invalid' WHERE owner_id=19")
    response = client.get(PATH, params={'before': foreign['artifactHash']})
    assert response.status_code == 404
    assert client.get(PATH).json()['data']['returnedCount'] == 1
