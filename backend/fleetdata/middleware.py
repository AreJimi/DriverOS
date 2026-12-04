"""Minimal CORS support for the fleet snapshot and ML engine endpoints.

The presentation pages are plain static HTML that may be opened from
``file://`` or served from a different port than the Django backend, so
the browser needs explicit ``Access-Control-Allow-Origin`` headers on
the snapshot API responses. django-cors-headers is not a dependency of
this project, so a small middleware covers exactly what these
endpoints need (no credentials, JSON bodies only).
"""

from django.conf import settings


ALLOW_ORIGIN = '*'
ALLOW_HEADERS = 'Content-Type'
ALLOW_METHODS = 'GET, POST, OPTIONS'


def _allowed_path(path: str) -> bool:
    prefixes = tuple(getattr(
        settings,
        'FLEETDATA_CORS_PATH_PREFIXES',
        ('/api/fleet/', '/api/ml/'),
    ))
    return path.startswith(prefixes)


class FleetDataCorsMiddleware:
    """Attach permissive CORS headers to fleet snapshot API responses."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        if request.method == 'OPTIONS' and _allowed_path(request.path):
            from django.http import HttpResponse
            response = HttpResponse(status=204)
        else:
            response = self.get_response(request)
        if _allowed_path(request.path):
            response['Access-Control-Allow-Origin'] = ALLOW_ORIGIN
            response['Access-Control-Allow-Methods'] = ALLOW_METHODS
            response['Access-Control-Allow-Headers'] = ALLOW_HEADERS
        return response