// Widget tests for the Snapp superapp demo shell.
//
// Covers: the handoff flow UI states (idle, requesting, error) and the
// deep link construction. Network calls are mocked; no real backend is
// needed.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:superapp_app/main.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('SuperappHome', () {
    testWidgets('renders sign-in form and handoff button', (tester) async {
      await tester.pumpWidget(const SuperappApp());
      await tester.pumpAndSettle();

      expect(find.text('Open DriverOS'), findsNWidgets(2)); // title + button
      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.byKey(const Key('open-driveros')), findsOneWidget);
    });

    testWidgets('shows error when credentials are rejected', (tester) async {
      await tester.pumpWidget(SuperappApp(
        httpClient:
            MockClient((_) async => _json({'detail': 'Invalid credentials.'}, status: 400)),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(TextField, 'Driver username'), 'driver1');
      await tester.enterText(
          find.widgetWithText(TextField, 'Password'), 'wrong');
      await tester.tap(find.byKey(const Key('open-driveros')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Invalid credentials.'), findsOneWidget);
    });

    testWidgets('requests handoff and launches the deep link on success',
        (tester) async {
      Uri? launchedUri;
      await tester.pumpWidget(SuperappApp(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({'token': 'superapp-session-token'});
          }
          if (request.url.path.endsWith('/auth/superapp/handoff/')) {
            return _json(
              {
                'handoff_token': 'synthetic-handoff',
                'expires_in': 120,
                'deep_link': 'driveros://superapp?token=synthetic-handoff',
              },
              status: 201,
            );
          }
          return _json({});
        }),
      ));
      // Inject a fake launcher (url_launcher cannot run in tests).
      final home = tester.widget<SuperappHome>(find.byType(SuperappHome));
      // Rebuild with the fake launcher via a wrapper widget.
      await tester.pumpWidget(SuperappTestHarness(
        httpClient: (home.httpClient),
        launch: (uri) async {
          launchedUri = uri;
          return true;
        },
      ));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(TextField, 'Driver username'), 'driver1');
      await tester.enterText(
          find.widgetWithText(TextField, 'Password'), 'secret');
      await tester.tap(find.byKey(const Key('open-driveros')));
      await tester.pumpAndSettle();

      expect(launchedUri, isNotNull);
      expect(launchedUri!.scheme, 'driveros');
      expect(launchedUri!.host, 'superapp');
      expect(launchedUri!.queryParameters['token'], 'synthetic-handoff');
      expect(find.textContaining('driveros://superapp?token='), findsOneWidget);
    });
  });
}

/// Test harness that wires the mocked http client and launcher into
/// [SuperappHome].
class SuperappTestHarness extends StatelessWidget {
  final http.Client? httpClient;
  final Future<bool> Function(Uri uri) launch;

  const SuperappTestHarness({
    super.key,
    this.httpClient,
    required this.launch,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: SuperappHome(httpClient: httpClient, launch: launch),
    );
  }
}
