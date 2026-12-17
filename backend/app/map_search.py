"""Occasional, user-initiated place searches for store setup."""
from collections import OrderedDict
import json
import math
import os
from threading import Lock
import time
from urllib.error import URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from fastapi import HTTPException

_lock = Lock()
_cache = OrderedDict()
_last_request = float('-inf')


def _fetch(query):
    # Configurable for a self-hosted Photon deployment. This public instance is
    # only for occasional searches, not autocomplete or bulk geocoding.
    endpoint = os.getenv('HRM_MAP_SEARCH_URL', 'https://photon.komoot.io/api/').strip()
    separator = '&' if '?' in endpoint else '?'
    request = Request(endpoint + separator + urlencode({
        'q': query, 'limit': 5, 'lat': 16.0, 'lon': 106.0,
    }), headers={'User-Agent': 'HRM-DATN/1.0 (store-location-picker)',
                 'Accept': 'application/json'})
    with urlopen(request, timeout=8) as response:
        content = response.read(256 * 1024 + 1)
    if len(content) > 256 * 1024:
        raise ValueError('Oversized search response')
    return json.loads(content)


def _places(data):
    if not isinstance(data, dict) or not isinstance(data.get('features'), list):
        raise ValueError('Invalid search response')
    result = []
    for feature in data['features'][:5]:
        if not isinstance(feature, dict):
            continue
        geometry = feature.get('geometry') or {}
        properties = feature.get('properties') or {}
        if not isinstance(geometry, dict) or not isinstance(properties, dict):
            continue
        point = geometry.get('coordinates')
        if geometry.get('type') != 'Point' or not isinstance(point, list) or len(point) < 2:
            continue
        longitude, latitude = point[:2]
        if any(isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v)
               for v in (latitude, longitude)):
            continue
        if not (-90 <= latitude <= 90 and -180 <= longitude <= 180):
            continue
        parts = []
        for key in ('name', 'housenumber', 'street', 'district', 'city', 'county', 'state', 'country'):
            value = properties.get(key)
            if isinstance(value, str) and value.strip() and value.strip() not in parts:
                parts.append(value.strip())
        if not parts:
            continue
        result.append({'name': parts[0][:160], 'address': ', '.join(parts)[:500],
                       'latitude': latitude, 'longitude': longitude})
    return result


def search_places(query):
    global _last_request
    key = ' '.join(query.split()).casefold()
    if not _lock.acquire(blocking=False):
        raise HTTPException(429, 'Đang tìm vị trí. Vui lòng chờ rồi thử lại.')
    try:
        now = time.monotonic()
        cached = _cache.get(key)
        if cached and now - cached[0] < 86400:
            _cache.move_to_end(key)
            return cached[1]
        if now - _last_request < 1:
            raise HTTPException(429, 'Vui lòng đợi một giây trước khi tìm tiếp.')
        _last_request = now
        try:
            places = _places(_fetch(query))
        except (URLError, OSError, ValueError, TypeError):
            raise HTTPException(503, 'Chưa tìm được địa chỉ. Bạn có thể thử lại hoặc chọn trực tiếp trên bản đồ.') from None
        _cache[key] = (now, places)
        _cache.move_to_end(key)
        while len(_cache) > 128:
            _cache.popitem(last=False)
        return places
    finally:
        _lock.release()
