"""Authentication endpoints for the DriverOS driver-facing API.

Two flows are supported:

1.  **Direct login** — the driver signs in with username (or email)
    and password and receives a DRF token (``POST /api/v1/auth/login/``).
2.  **Superapp handoff** — a superapp that already has an authenticated
    session for the driver requests a single-use, short-lived handoff
    token (``POST /api/v1/auth/superapp/handoff/``) and passes it to
    the DriverOS app via a deep link. The DriverOS app exchanges it for
    a normal driver token (``POST /api/v1/auth/superapp/exchange/``).

Handoff tokens are single-use and expire quickly so a leaked value has
minimal value. Every login, handoff issuance, and exchange is
audit-logged.

**Why these are DRF ``APIView`` endpoints and not Django's login view**:
``django.contrib.auth.views.LoginView`` is a *browser* form view. It
renders an HTML form, requires a CSRF cookie + token, and authenticates
into the session. A native Flutter client that POSTs plain JSON to it
gets Django's CSRF middleware rejection — HTTP 403 ("CSRF verification
failed. Request aborted.") — because a native app has no CSRF cookie
and no browser session to attach one to. DRF views are CSRF-exempt at
the middleware level by design; CSRF is *re-enforced selectively* by
``SessionAuthentication`` for session-authenticated (browser) requests
only. Token-authenticated mobile requests and these credential-based
login endpoints do not run ``SessionAuthentication``, so no CSRF check
applies — without touching the global CSRF middleware, which stays
fully active for the Django admin and any browser flows.

**A 403 from this endpoint is never a CSRF problem.** The endpoint
returns 403 only when the credentials are valid but the account cannot
use the driver app (no linked ``Driver`` profile, or a deactivated
driver). Every error response carries both a human-readable ``detail``
and a stable machine-readable ``code`` so clients can show an actionable
message instead of a generic "access denied".

**Staff accounts may sign in too.** Operations, support, and analytics
staff use the same app to inspect a driver. The login response then
carries ``role: 'staff'`` (instead of ``role: 'driver'``) and no driver
payload; staff must name the driver they are inspecting with
``?driver_ref=...`` on the driver-facing endpoints, and driver-reported
mutations stay driver-only.
"""

from __future__ import annotations

import datetime as dt
import secrets

from django.contrib.auth import authenticate, get_user_model
from django.db import transaction
from django.utils import timezone
from rest_framework import serializers, status
from rest_framework.authtoken.models import Token
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from driveros.models import AccountStatus, AuditEvent, Driver, SuperappHandoffToken

User = get_user_model()

# Handoff tokens live for a short window only; the superapp deep link
# is expected to open the DriverOS app within this period.
HANDOFF_TOKEN_TTL_SECONDS = 120

# Stable machine-readable error codes returned alongside ``detail`` so
# clients can react without parsing human-readable prose. The mobile
# app maps them to localized, actionable messages.
ERROR_NOT_A_DRIVER = 'not_a_driver'
ERROR_ACCOUNT_NOT_ACTIVE = 'account_not_active'
ERROR_INVALID_CREDENTIALS = 'invalid_credentials'
ERROR_MISSING_FIELDS = 'missing_fields'


def _error(detail: str, code: str, status_code: int, **extra) -> Response:
    """Build a stable error response: ``detail`` + machine-readable ``code``."""
    payload = {'detail': detail, 'code': code}
    payload.update(extra)
    return Response(payload, status=status_code)


class AuthRateThrottle(ScopedRateThrottle):
    """Scoped throttle for authentication endpoints (SKILL.md section 10).

    ``ScopedRateThrottle`` reads ``throttle_scope`` from the *view*, so
    every view using this throttle must also set
    ``throttle_scope = 'auth_login'``.
    """


class LoginRequestSerializer(serializers.Serializer):
    """Login payload; ``username`` accepts a username or email address."""

    username = serializers.CharField(max_length=254)
    password = serializers.CharField(trim_whitespace=False)

    def validate(self, attrs):
        if not attrs.get('username', '').strip():
            raise serializers.ValidationError('username is required.')
        if not attrs.get('password'):
            raise serializers.ValidationError('password is required.')
        return attrs


def _driver_payload(driver: Driver) -> dict:
    return {
        'driver_ref': driver.driver_ref,
        'city': driver.city,
        'account_status': driver.account_status,
    }


def _authenticate_identifier(request, identifier: str, password: str):
    """Authenticate by username, falling back to email lookup.

    Uses Django's standard authentication backend chain for every
    attempt (so password hashing, ``is_active``, and backend signals
    behave exactly as elsewhere in Django). Returns the user or None.
    """
    user = authenticate(request, username=identifier, password=password)
    if user is not None:
        return user
    if '@' in identifier:
        candidates = User.objects.filter(email__iexact=identifier, is_active=True)
        for candidate in candidates[:5]:
            user = authenticate(request, username=candidate.username, password=password)
            if user is not None:
                return user
    return None


class LoginView(APIView):
    """Native-client login: plain JSON POST, no CSRF token, no cookies.

    Replaces Django's browser-only ``django.contrib.auth.views.LoginView``
    for the mobile API (see module docstring for the 403 root cause).

    Security notes:

    - No CSRF check is needed here because the view runs no session
      authenticators and never establishes a session — it returns an
      opaque token. The credential check plus the scoped rate limit
      (``auth_login: 20/hour``) protect it from brute force.
    - CSRF protection is *not* disabled globally: the middleware stays
      active and DRF still enforces it for session-authenticated
      requests (Django admin, browser flows).
    """

    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [AuthRateThrottle]
    throttle_scope = 'auth_login'

    def post(self, request, *args, **kwargs):
        serializer = LoginRequestSerializer(data=request.data)
        if not serializer.is_valid():
            return _error(
                'Enter both your username and password.',
                ERROR_MISSING_FIELDS,
                status.HTTP_400_BAD_REQUEST,
                fields=serializer.errors,
            )

        user = _authenticate_identifier(
            request,
            serializer.validated_data['username'].strip(),
            serializer.validated_data['password'],
        )
        if user is None:
            # The same message is used for an unknown username and a wrong
            # password so the endpoint does not disclose which accounts
            # exist.
            return _error(
                'Invalid credentials.',
                ERROR_INVALID_CREDENTIALS,
                status.HTTP_400_BAD_REQUEST,
            )

        driver = getattr(user, 'driver_profile', None)
        if driver is None:
            if user.is_staff:
                # Staff sign in to the same app and inspect a driver by
                # reference (?driver_ref=...). The response tells the
                # client which role was granted so the UI can adjust.
                token, _ = Token.objects.get_or_create(user=user)
                AuditEvent.objects.create(
                    actor=user,
                    action='auth.login',
                    object_type='User',
                    object_id=str(user.pk),
                    detail={'source': 'mobile_app', 'role': 'staff'},
                )
                return Response({
                    'token': token.key,
                    'role': 'staff',
                    'user': {'username': user.username},
                })
            return _error(
                'This account is not linked to a driver profile. Contact '
                'support to link your driver account.',
                ERROR_NOT_A_DRIVER,
                status.HTTP_403_FORBIDDEN,
            )

        # A deactivated driver must not be able to sign in. Other statuses
        # (pending/active/suspended) still sign in; the app surfaces the
        # account status so the driver sees what state the account is in.
        if driver.account_status == AccountStatus.DEACTIVATED:
            return _error(
                'Your driver account is deactivated. Contact support for help.',
                ERROR_ACCOUNT_NOT_ACTIVE,
                status.HTTP_403_FORBIDDEN,
            )

        token, _ = Token.objects.get_or_create(user=user)
        AuditEvent.objects.create(
            actor=user,
            action='auth.login',
            object_type='Driver',
            object_id=str(driver.pk),
            detail={'source': 'mobile_app', 'role': 'driver'},
        )
        return Response({
            'token': token.key,
            'role': 'driver',
            'driver': _driver_payload(driver),
        })


class SuperappHandoffView(APIView):
    """Issue a single-use handoff token for the authenticated driver.

    Called by the superapp (with its own authenticated session) before
    deep-linking into the DriverOS app. Token-authenticated superapp
    requests bypass CSRF (no session); browser clients using sessions
    keep full CSRF protection via ``SessionAuthentication``.
    """

    permission_classes = [IsAuthenticated]
    throttle_classes = [AuthRateThrottle]
    throttle_scope = 'auth_login'

    def post(self, request, *args, **kwargs):
        driver = getattr(request.user, 'driver_profile', None)
        if driver is None:
            return _error(
                'This account is not linked to a driver profile.',
                ERROR_NOT_A_DRIVER,
                status.HTTP_403_FORBIDDEN,
            )

        token = SuperappHandoffToken.objects.create(
            key=secrets.token_urlsafe(32),
            driver=driver,
            created_by=request.user,
            expires_at=timezone.now() + dt.timedelta(seconds=HANDOFF_TOKEN_TTL_SECONDS),
        )
        AuditEvent.objects.create(
            actor=request.user,
            action='auth.superapp_handoff_issued',
            object_type='Driver',
            object_id=str(driver.pk),
            detail={'token_id': token.pk},
        )
        return Response(
            {
                'handoff_token': token.key,
                'expires_in': HANDOFF_TOKEN_TTL_SECONDS,
                'deep_link': f'driveros://superapp?token={token.key}',
            },
            status=status.HTTP_201_CREATED,
        )


class SuperappExchangeView(APIView):
    """Exchange a single-use handoff token for a driver API token.

    The DriverOS app calls this when opened via a superapp deep link.
    The handoff token is consumed atomically (row-locked) so it can
    never be used twice.
    """

    authentication_classes: list = []
    permission_classes = [AllowAny]
    throttle_classes = [AuthRateThrottle]
    throttle_scope = 'auth_login'

    def post(self, request, *args, **kwargs):
        key = (request.data.get('handoff_token') or '').strip()
        if not key:
            return _error(
                'handoff_token is required.',
                ERROR_MISSING_FIELDS,
                status.HTTP_400_BAD_REQUEST,
            )

        now = timezone.now()
        with transaction.atomic():
            token = (
                SuperappHandoffToken.objects.select_for_update()
                .filter(key=key, used_at__isnull=True, expires_at__gt=now)
                .first()
            )
            if token is None:
                return _error(
                    'This link is no longer valid. '
                    'Please start again from the superapp.',
                    'invalid_handoff_token',
                    status.HTTP_400_BAD_REQUEST,
                )

            token.used_at = now
            token.save(update_fields=['used_at'])

        user = token.driver.user
        if user is None:
            return _error(
                'This driver account cannot sign in directly. Contact support.',
                ERROR_NOT_A_DRIVER,
                status.HTTP_403_FORBIDDEN,
            )

        api_token, _ = Token.objects.get_or_create(user=user)
        AuditEvent.objects.create(
            actor=user,
            action='auth.superapp_handoff_exchanged',
            object_type='Driver',
            object_id=str(token.driver.pk),
            detail={'token_id': token.pk},
        )
        return Response(
            {'token': api_token.key, 'driver': _driver_payload(token.driver)}
        )
