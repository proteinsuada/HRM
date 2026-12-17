from unittest.mock import Mock
from urllib.error import URLError

import pytest

from app import map_search
from test_employees import api, HEADERS


@pytest.fixture(autouse=True)
def reset_map_cache(monkeypatch):
    monkeypatch.setattr(map_search, '_cache', map_search.OrderedDict())
    monkeypatch.setattr(map_search, '_last_request', float('-inf'))


def feature(point=None, **properties):
    return {'geometry': {'type': 'Point', 'coordinates': point or [105.8, 21.03]},
            'properties': {'name': 'Cầu Giấy', 'city': 'Hà Nội', **properties}}


def test_admin_search_validates_geographic_results_caches_and_throttles(api, monkeypatch):
    client, _ = api
    fetch = Mock(return_value={'features': [feature(), feature([181, 21]),
        feature([105, 91]), feature([True, 21]), feature(['bad', 21])]})
    monkeypatch.setattr(map_search, '_fetch', fetch)
    result = client.post('/api/admin/map/search', headers=HEADERS, json={'query': '  Cầu Giấy  '})
    assert result.status_code == 200
    assert result.json()['places'] == [{'name': 'Cầu Giấy', 'address': 'Cầu Giấy, Hà Nội',
        'latitude': 21.03, 'longitude': 105.8}]
    cached = client.post('/api/admin/map/search', headers=HEADERS, json={'query': 'cầu   giấy'})
    assert cached.json() == result.json()
    fetch.assert_called_once_with('Cầu Giấy')
    assert client.post('/api/admin/map/search', headers=HEADERS,
                       json={'query': 'Địa chỉ khác'}).status_code == 429


def test_search_is_admin_only_and_does_not_forward_invalid_queries(api, monkeypatch):
    client, _ = api
    fetch = Mock()
    monkeypatch.setattr(map_search, '_fetch', fetch)
    assert client.post('/api/admin/map/search', json={'query': 'Hà Nội'}).status_code == 401
    assert client.post('/api/admin/map/search', headers={'Authorization': 'Bearer employee-1'},
                       json={'query': 'Hà Nội'}).status_code == 403
    for query in ('  ', 'ab', 'x' * 201):
        assert client.post('/api/admin/map/search', headers=HEADERS,
                           json={'query': query}).status_code == 422
    fetch.assert_not_called()


@pytest.mark.parametrize('failure', [URLError('unavailable'), ValueError('bad response')])
def test_search_provider_error_is_retryable_and_never_exposes_provider_details(api, monkeypatch, failure):
    client, _ = api
    monkeypatch.setattr(map_search, '_fetch', Mock(side_effect=failure))
    response = client.post('/api/admin/map/search', headers=HEADERS, json={'query': 'Hà Nội'})
    assert response.status_code == 503
    assert 'chọn trực tiếp trên bản đồ' in response.json()['detail']
    monkeypatch.setattr(map_search, '_last_request', float('-inf'))
    monkeypatch.setattr(map_search, '_fetch', lambda _: {'features': []})
    assert client.post('/api/admin/map/search', headers=HEADERS,
                       json={'query': 'Hà Nội'}).json() == {'places': []}
