"""Private research evidence must not enter browser or intermediary caches."""
from fastapi import FastAPI
from fastapi.responses import JSONResponse
from fastapi.testclient import TestClient
import pytest

from app.security.http_headers import SecurityHeadersMiddleware


PRIVATE_PATHS = [
    '/api/v1/research/strategies/rebound25/artifacts/' + 'a' * 64 + '/cost-sensitivity',
    '/api/v1/recommendations/professional-research/research-cycle/private/' + 'b' * 64 + '/news-synthesis',
    '/api/v1/recommendations/professional-research/market-history-reference/private/' + 'c' * 64,
]


@pytest.fixture
def client():
    app = FastAPI()
    app.add_middleware(SecurityHeadersMiddleware)

    @app.api_route('/{path:path}', methods=['GET', 'POST', 'OPTIONS'])
    def response(path: str, status: int = 200):
        return JSONResponse({'synthetic': True}, status_code=status,
                            headers={'Cache-Control': 'public, max-age=3600'})

    with TestClient(app) as value:
        yield value


@pytest.mark.parametrize('path', PRIVATE_PATHS)
@pytest.mark.parametrize('status', [200, 401, 404, 503])
@pytest.mark.parametrize('method', ['GET', 'POST', 'OPTIONS'])
def test_private_evidence_and_errors_override_cacheable_upstream(client, path, status, method):
    response = client.request(method, path, params={'status': status})
    assert response.status_code == status
    assert response.headers['cache-control'] == 'no-store'
    assert response.headers['pragma'] == 'no-cache'


@pytest.mark.parametrize('path', [
    '/api/v1/research/strategies/rebound25/artifacts-public',
    '/api/v1/recommendations/professional-research/research-cycle/private-public',
])
def test_similar_public_path_retains_its_policy(client, path):
    response = client.get(path)
    assert response.headers['cache-control'] == 'public, max-age=3600'
    assert 'pragma' not in response.headers


@pytest.mark.parametrize('authorization', ['Bearer synthetic-only', '', 'invalid'])
def test_authorization_header_disables_cache_on_other_namespaces(client, authorization):
    response = client.get('/api/v1/synthetic-future-private-route',
                          headers={'Authorization': authorization})
    assert response.headers['cache-control'] == 'no-store'
    assert response.headers['pragma'] == 'no-cache'
