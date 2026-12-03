"""Role-based and object-level permissions (SKILL.md section 5.3).

Driver-facing endpoints derive driver identity from the authenticated
user's linked Driver record — a client can never submit an arbitrary
driver ID and read another driver's data.

Staff (operations, support, analysts, admins) may also read driver
data, but only for an explicitly selected driver
(``?driver_ref=...``) and never for themselves implicitly. Mutations
that change a driver's own data stay driver-only.
"""

from rest_framework.permissions import BasePermission, SAFE_METHODS


class IsDriver(BasePermission):
    """Authenticated user linked to a Driver profile (drivers only)."""

    message = 'Only authenticated drivers may access this resource.'

    def has_permission(self, request, view) -> bool:
        return bool(
            request.user
            and request.user.is_authenticated
            and not request.user.is_staff
            and hasattr(request.user, 'driver_profile')
        )


class IsDriverOrStaff(BasePermission):
    """A signed-in driver, or a staff member inspecting a driver.

    Drivers resolve to their own profile. Staff must name the driver
    they are inspecting via the ``driver_ref`` query parameter, so a
    staff request can never silently read an arbitrary driver's data.
    """

    message = 'Only authenticated drivers or staff may access this resource.'

    def has_permission(self, request, view) -> bool:
        if not (request.user and request.user.is_authenticated):
            return False
        if request.user.is_staff:
            return True
        return hasattr(request.user, 'driver_profile')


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
