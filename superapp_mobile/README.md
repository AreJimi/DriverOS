# Snapp superapp (Flutter) — DriverOS handoff demo

Mini superapp shell demonstrating the superapp capability: routing
from another app into the DriverOS driver app without the driver
signing in twice.

## How the handoff works

1. The superapp holds an authenticated session for the driver
   (in this demo it signs in via `POST /api/v1/auth/login/`).
2. It requests a **single-use handoff token**:
   `POST /api/v1/auth/superapp/handoff/` with the session token.
   The backend returns a deep link:
   `driveros://superapp?token=<handoff_token>`.
3. The superapp launches the DriverOS app with that deep link
   (`url_launcher`, external application mode).
4. DriverOS exchanges the handoff token for its own session
   (`POST /api/v1/auth/superapp/exchange/`) and opens the home screen.

Handoff tokens are single-use and expire after 120 seconds, so a
leaked link has minimal value. Every issuance and exchange is
audit-logged on the backend.

## Configuration

- Backend URL: `--dart-define=SUPERAPP_API_URL=https://...`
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

## Notes for production integration

- The real Snapp superapp already holds the driver session; only step
  2 and 3 are needed.
- The DriverOS app must be installed for the deep link to resolve;
  the demo shows an error state otherwise.
- For verified https links, register the App Link domain
  (`driveros.snapp.site`) in both apps' platform manifests.
