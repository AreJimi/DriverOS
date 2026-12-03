# Snapp superapp (Flutter) — visual preview + DriverOS link

A visual clone of the Snapp superapp (`cab.snapp.passenger`, analysed
from `Snapp-308-1.apk`): Home, Orders, Vouchers and Snapp Club tabs,
the ride view behind the "Where to?" card, and the "My Snapp" profile
sheet — built to demo the superapp capability at the hackathon.

## What works and what does not

- **Every tile, link and button is inert.** Service tiles, campaign
  banners, vouchers, club rewards and profile rows only show a
  "preview / coming soon" snackbar; nothing leaves the app and no
  venture backend is contacted. The map on the ride view is painted
  locally (no Mapbox, no tiles, no network).
- **One link works**: the dark **DriverOS for drivers** card on Home.
  It runs the superapp → DriverOS handoff:

  1. Signs in the demo driver to the DriverOS backend
     (`POST /api/v1/auth/login/` — in production the real superapp
     already holds this session).
  2. Requests a single-use handoff token
     (`POST /api/v1/auth/superapp/handoff/`), which returns
     `driveros://superapp?token=<handoff_token>`.
  3. Launches the DriverOS driver app (`../mobile`) with that deep
     link; DriverOS exchanges the token for its own session, so the
     driver never signs in twice. Tokens are single-use and expire
     after 120 seconds.

  If the handoff backend is unreachable, the card still opens the
  driver app via the bare `driveros://superapp` link — the demo never
  dead-ends; the driver simply signs in once there. If the driver app
  is not installed, the card says so.

  Demo credentials (local backend): `dev_driver` / `a` — override with
  `--dart-define=SUPERAPP_DEMO_USERNAME=...` and
  `--dart-define=SUPERAPP_DEMO_PASSWORD=...`.

## Source of the design (Snapp-308-1.apk)

Decoded with `apktool d -s Snapp-308-1.apk`; the preview mirrors the
real resources:

| Real resource | Used in the preview |
| --- | --- |
| `super_app_bottom_nav_title_home/ordercenter/vouchers/club` | Bottom navigation labels (Home, Orders, Vouchers, Snapp Club) |
| `main_footer_destination_selection_hint` ("Where to?") | Ride card and ride view headline |
| `super_app_home_all_services`, `super_app_home_footer_description` ("Everything for Everyone") | Services section header and scroll-end footer |
| `super_app_home_points_unit` ("%d Pts") | Snapp Club points cards |
| `my_snapp_static_fallback_*` | "My Snapp" profile sheet rows (Orders, Snapp Club, Snapp Pro, Golden Return, Support, Invite friends, Messages, Settings, Terms) |
| `colors.xml` greens (`#22A958` primary, `#00B661`, `#00DD7F`, `#2AC37C`, `#E9F6EE`, `#122B1C`) | `lib/theme.dart` palette |
| `snapp://ride|box|bike|…` deep links | the driver app is opened with its own `driveros://` scheme instead |
| Home screenshots in `design_reference/small/` | Home layout: top search pill, green "Snapp Plus" campaign banner, 3 large venture tiles (Snapp / Food / Market) with a 4-tile second row (Box carries a reward chip), colored square section bullets and full-width campaign cards |

All names, amounts, vouchers and orders in the preview are static demo
content — no real driver or customer data is used.

## Configuration

- Backend URL: `--dart-define=SUPERAPP_API_URL=https://...`
  (default `http://localhost:8000/api/v1`).
- Demo driver: `--dart-define=SUPERAPP_DEMO_USERNAME=...` /
  `--dart-define=SUPERAPP_DEMO_PASSWORD=...` (default `dev_driver` / `a`).

The `driveros://` scheme is declared in
`android/app/src/main/AndroidManifest.xml` (`<queries>`) and
`ios/Runner/Info.plist` (`LSApplicationQueriesSchemes`) so the launch
resolves on modern OS versions.

## Language / زبان

The preview is fully **Persian (Farsi) and right-to-left**, like the real
app: `MaterialApp` is configured with `locale: Locale('fa)`,
`flutter_localizations` delegates, and a root `Directionality.rtl`
wrapper. All visible strings — navigation, home, orders, vouchers, club,
ride view, profile sheet, snackbars — are Persian with Persian digits
(e.g. «۲٬۰۰۰٬۰۰۰ تومان»); brand names like DriverOS stay in Latin.

## Run

```sh
flutter pub get
flutter run
```

## Test

```sh
flutter test
```

The widget tests cover the visual shell (tabs, service grid, ride
view, profile sheet), prove the inert links never navigate, and drive
the single live link end-to-end with a mocked backend and launcher.
