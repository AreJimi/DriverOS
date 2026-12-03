/// DriverOS driver app — main entry.
///
/// Wires the API client, authentication controller, and the go_router
/// configuration (auth guard + deep links) into the widget tree.
library;

import 'package:flutter/material.dart';

import 'api_client.dart';
import 'app_router.dart';
import 'app_scope.dart';
import 'auth_controller.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // ONE shared token store: AuthController writes the login token here
  // and ApiClient reads the Authorization header value from the very
  // same store. Giving each its own store (e.g. ApiClient's default
  // in-memory store) leaves every authenticated request without an
  // Authorization header, and the backend answers 403 "Authentication
  // credentials were not provided." on every screen.
  final tokenStore = SecureTokenStore();
  final api = ApiClient(tokenStore: tokenStore);
  final auth = AuthController(api: api, tokenStore: tokenStore);
  api.onUnauthorized = () => auth.handleUnauthorized();
  auth.restore();

  runApp(DriverOsApp(api: api, auth: auth));
}

class DriverOsApp extends StatelessWidget {
  final ApiClient api;
  final AuthController auth;

  const DriverOsApp({super.key, required this.api, required this.auth});

  @override
  Widget build(BuildContext context) {
    final router = buildRouter(auth);
    return DriverOsScope(
      api: api,
      auth: auth,
      child: MaterialApp.router(
        title: 'Snapp Driver',
        debugShowCheckedModeBanner: false,
        theme: SnappDriverTheme.build(),
        // The real cab.snapp.driver app is a Persian RTL product; the
        // DriverOS screens mirror that layout (right-to-left, Persian
        // labels).
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
        routerConfig: router,
      ),
    );
  }
}
