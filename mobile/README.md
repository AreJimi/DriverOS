# DriverOS driver app (Flutter)

Driver-facing mobile application for the DriverOS AI platform.

## Authentication

The app requires a signed-in driver. Routing is handled by `go_router`
with a single auth guard (`lib/app_router.dart`):

- Unauthenticated users can only reach `/login` and `/superapp`
  (the superapp handoff screen).
- The session token is stored in secure storage
  (`flutter_secure_storage`, `lib/auth_controller.dart`) — never in
  plain preferences.
- A 401 from any API call clears the session and redirects to login.

### Direct login

`POST /api/v1/auth/login/` with `username` (or email)/`password`
returns a DRF token. Only users linked to a `Driver` profile may sign
in — **and the account must not be staff** (see below).

> **Demo credentials (local backend):** `dev_driver` / `a` — linked to
> driver `D-DEV-001`. Provision more with
> `python manage.py create_driver_login --username <name> --driver-ref <ref> --create-driver --password <pw>`.
>
> Django **superuser/staff accounts** (e.g. `a`/`a` created with
> `createsuperuser`) are *not* driver accounts: login returns
> `role: 'staff'` with no driver payload, and every driver-facing
> endpoint then demands `?driver_ref=...`, which this app does not
> send. The app therefore rejects a staff sign-in with an actionable
> message instead of establishing a dead-end session — use a driver
> login.

> **Why Django's built-in `LoginView` returns 403 for this app:**
> `django.contrib.auth.views.LoginView` is a *browser* form view — it
> requires a CSRF cookie + token and a session, which a native mobile
> client cannot provide. The API therefore uses DRF `APIView`
> endpoints (CSRF-exempt by design; CSRF stays enforced for browser
> flows such as the Django admin). Do not point the mobile client at
> `/admin/login/` or a wrapped `LoginView`.

### Superapp handoff (deep link)

Another app (e.g. the Snapp superapp, see `../superapp_mobile`) can
open this app without asking the driver to sign in again:

1. The superapp requests a single-use handoff token:
   `POST /api/v1/auth/superapp/handoff/` (authenticated).
2. The superapp opens `driveros://superapp?token=<handoff_token>`
   (or `https://driveros.snapp.site/superapp?token=...` App Link).
3. This app exchanges the token for its own session:
   `POST /api/v1/auth/superapp/exchange/`.

Handoff tokens are single-use and expire after 120 seconds.

## Deep link routes

| Link | Screen |
| --- | --- |
| `driveros://superapp?token=...` | Superapp handoff (sign-in) |
| `driveros://offers` | Incentives |
| `driveros://earnings` | Earnings |
| `driveros://growth` | Growth actions |
| `driveros://profile` | Profile |

Custom-scheme links carry the destination in the URI *host*
(`driveros://offers`); the router normalizes this before the auth
guard runs, so deep links always respect authentication.

## Configuration

- API base URL: `--dart-define=DRIVEROS_API_URL=https://...`
  (default `http://localhost:8000/api/v1`).

## Run

```sh
flutter pub get
flutter run
```

## Test

```sh
flutter test
```
