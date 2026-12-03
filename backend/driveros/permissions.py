"""Role-based and object-level permissions (SKILL.md section 5.3).

Driver-facing endpoints derive driver identity from the authenticated
user's linked Driver record — a client can never submit an arbitrary
driver ID and read another driver's data.
"""

from rest_framework.permissions import BasePermission, SAFE_METHODS


class IsDriver(BasePermission):
    """Authenticated user linked to a Driver profile."""

    message = 'Only authenticated drivers may access this resource.'

    def has_permission(self, request, view) -> bool:
        return bool(
            request.user
            and request.user.is_authenticated
            and not request.user.is_staff
            and hasattr(request.user, 'driver_profile')
        )


class IsStaffRole(BasePermission):
    """Operations/campaign managers, analysts, support, admins."""

    message = 'Only staff roles may access this resource.'

    def has_permission(self, request, view) -> bool:
        return bool(request.user and request.user.is_authenticated and request.user.is_staff)


class IsOwnerDriverOrStaff(BasePermission):
    """Object-level: the linked driver or staff."""

    message = 'You do not have access to this object.'

    def has_object_permission(self, request, view, obj) -> bool:
        if request.user and request.user.is_authenticated and request.user.is_staff:
            return True
        driver = getattr(obj, 'driver', None)
        return bool(
            driver is not None
            and hasattr(request.user, 'driver_profile')
            and driver.user_id == request.user.pk
        )
