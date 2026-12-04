"""Permissions for the fleet snapshot API."""

from django.conf import settings
from rest_framework.permissions import BasePermission


class PublicInDebugOrStaff(BasePermission):
    """Open while ``DEBUG`` (demo dashboard, mobile dev); staff-only otherwise.

    The management dataset is internal data, so a deployed (non-DEBUG)
    backend must not serve it to anonymous clients. For the hackathon
    demo the backend runs with ``DEBUG=1`` and the pages need no login.
    """

    message = 'Authentication required for fleet data.'

    def has_permission(self, request, view) -> bool:
        if settings.DEBUG:
            return True
        user = request.user
        return bool(user and user.is_authenticated and user.is_staff)