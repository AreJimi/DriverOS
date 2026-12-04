/// Application routing with authentication guard and deep links.
///
/// Uses [go_router] so that:
///
/// - every navigation passes through a single redirect guard that
///   consults [AuthController] (unauthenticated users can only reach
///   the login and superapp-handoff routes);
/// - deep links from the superapp (``driveros://`` scheme and
///   https App Links) resolve to the same named routes as in-app
///   navigation, with authorization validated before any driver data
///   is shown (SKILL.md section 8: deep links must validate
///   authorization).
library;

import 'package:go_router/go_router.dart';

import 'auth_controller.dart';
import 'screens.dart';

/// Route names used by the superapp and in-app navigation.
abstract final class Routes {
  static const login = '/login';
  static const home = '/';
  static const superappHandoff = '/superapp';
  static const inspect = '/inspect';
  static const earnings = '/earnings';
  static const offers = '/offers';
  static const growth = '/growth';
  static const profile = '/profile';
  static const fleet = '/fleet';
}

/// Translates a custom-scheme deep link into an in-app location.
///
/// A URI such as ``driveros://superapp?token=abc`` parses with the
/// *host* set to ``superapp`` and an empty path. go_router rewrites an
/// empty path to ``/``, so without this translation the link would
/// silently open the home screen instead of the handoff screen.
///
/// Returns ``null`` when [uri] is already path-based (``https`` links
/// and in-app navigation) or when the host is not a known destination.
String? deepLinkLocation(Uri uri) {
  if (uri.host.isEmpty) return null;
  // Only custom-scheme links carry the destination in the host; keep
  // path-based links (https App Links) untouched.
  if (uri.path.isNotEmpty && uri.path != '/') return null;

  final path = switch (uri.host.toLowerCase()) {
    'superapp' => Routes.superappHandoff,
    'earnings' => Routes.earnings,
    'offers' => Routes.offers,
    'growth' => Routes.growth,
    'profile' => Routes.profile,
    _ => null,
  };
  if (path == null) return null;

  // Preserve the query string: the handoff token arrives as ?token=...
  return uri.hasQuery ? '$path?${uri.query}' : path;
}

/// Builds the application router.
///
/// [auth] drives the redirect guard. The controller is a
/// [Listenable], so every session change re-runs the guard and moves
/// the driver between the login screen and the app.
GoRouter buildRouter(AuthController auth) {
  return GoRouter(
    initialLocation: Routes.home,
    debugLogDiagnostics: false,
    refreshListenable: auth,
    redirect: (context, state) {
      // 1. Normalize custom-scheme deep links (driveros://...) before
      //    the auth guard runs.
      final deepLink = deepLinkLocation(state.uri);
      if (deepLink != null && deepLink != state.uri.toString()) {
        return deepLink;
      }

      // 2. Authentication guard.
      final status = auth.status;

      // While restoring a persisted session, do not flash the login
      // screen; hold the current location and let the guard re-run
      // once restoration completes.
      if (auth.restoring) {
        return status == AuthStatus.authenticated ? null : Routes.login;
      }

      final loggingIn = state.matchedLocation == Routes.login;
      final handoff = state.matchedLocation == Routes.superappHandoff;
      final inspecting = state.matchedLocation == Routes.inspect;

      switch (status) {
        case AuthStatus.unknown:
          return Routes.login;
        case AuthStatus.unauthenticated:
          // The handoff screen may be reached without a session: it
          // exchanges the superapp token to establish one.
          return loggingIn || handoff ? null : Routes.login;
        case AuthStatus.authenticated:
          // A staff session must select the driver to inspect before
          // any data screen: the backend requires `?driver_ref=...` on
          // every staff read.
          if (auth.isStaff && auth.driverRef == null) {
            return inspecting ? null : Routes.inspect;
          }
          if (loggingIn || handoff) return Routes.home;
          return null;
      }
    },
    routes: [
      GoRoute(
        path: Routes.login,
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: Routes.superappHandoff,
        name: 'superapp-handoff',
        builder: (context, state) => SuperappHandoffScreen(
          handoffToken: state.uri.queryParameters['token'] ?? '',
        ),
      ),
      GoRoute(
        path: Routes.inspect,
        name: 'staff-driver-picker',
        builder: (context, state) => const StaffDriverPickerScreen(),
      ),
      GoRoute(
        path: Routes.home,
        name: 'home',
        builder: (context, state) => DriverOsHomeShell(
          initialTab: int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: Routes.earnings,
        name: 'earnings',
        builder: (context, state) =>
            const DriverOsHomeShell(initialTab: 1, showChrome: false),
      ),
      GoRoute(
        path: Routes.offers,
        name: 'offers',
        builder: (context, state) =>
            const DriverOsHomeShell(initialTab: 2, showChrome: false),
      ),
      GoRoute(
        path: Routes.growth,
        name: 'growth',
        builder: (context, state) =>
            const DriverOsHomeShell(initialTab: 3, showChrome: false),
      ),
      GoRoute(
        path: Routes.profile,
        name: 'profile',
        builder: (context, state) =>
            const DriverOsHomeShell(initialTab: 4, showChrome: false),
      ),
      GoRoute(
        path: Routes.fleet,
        name: 'fleet',
        builder: (context, state) => const FleetInsightScreen(),
      ),
    ],
  );
}
