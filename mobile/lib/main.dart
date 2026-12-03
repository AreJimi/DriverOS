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

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient();
  final auth = AuthController(api: api);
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
        title: 'DriverOS',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F4C5C)),
          useMaterial3: true,
        ),
        supportedLocales: const [Locale('en'), Locale('fa')],
        routerConfig: router,
      ),
    );
  }
}
