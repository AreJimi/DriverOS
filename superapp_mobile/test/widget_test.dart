// Widget tests for the Snapp superapp preview.
//
// Covers: the visual shell (tabs, service grid, ride view, profile
// sheet), the inert-link behaviour, and the single live link (the
// superapp → DriverOS handoff). Network calls are mocked and the link
// launcher is faked, so no real backend or driver app is needed.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:superapp_app/driver_os_link.dart';
import 'package:superapp_app/main.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  group('Superapp shell (visual preview)', () {
    testWidgets('renders home, service grid and the bottom navigation', (
      tester,
    ) async {
      await tester.pumpWidget(SuperappApp(link: _failLink()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home-screen')), findsOneWidget);
      // Scroll down: the lower cards (DriverOS, Where-to) are built
      // lazily by the ListView, so bring them into the cache first.
      await tester.drag(find.byKey(const Key('home-screen')), const Offset(0, -320));
      await tester.pumpAndSettle();

      // Below the fold after the redesign — find them with offstage
      // children included (they are laid out, just scrolled away).
      expect(
        find.byKey(const Key('where-to-card'), skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('open-driveros'), skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byKey(const Key('open-driveros')), findsOneWidget);
      for (final id in ['snapp', 'food', 'market', 'box']) {
        expect(find.byKey(Key('service-$id')), findsOneWidget);
      }
      expect(find.byKey(const Key('superapp-nav')), findsOneWidget);
      expect(find.text('خانه'), findsWidgets);
    });

    testWidgets('service tiles never navigate (links do not work)', (
      tester,
    ) async {
      await tester.pumpWidget(SuperappApp(link: _failLink()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('service-food')));
      await tester.pumpAndSettle();

      expect(find.textContaining('به‌زودی'), findsOneWidget);
      // Still on the home screen — no venture route was pushed.
      expect(find.byKey(const Key('home-screen')), findsOneWidget);
    });

    testWidgets('bottom navigation switches between the four tabs', (
      tester,
    ) async {
      await tester.pumpWidget(SuperappApp(link: _failLink()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tab-orders')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('orders-screen')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tab-vouchers')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vouchers-screen')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tab-club')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('club-screen')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tab-home')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-screen')), findsOneWidget);
    });

    testWidgets('profile avatar opens the My Snapp sheet', (tester) async {
      await tester.pumpWidget(SuperappApp(link: _failLink()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('profile-avatar')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('my-snapp-sheet')), findsOneWidget);
      expect(find.text('پشتیبانی'), findsOneWidget);
    });

    testWidgets('ride view opens from the Where-to card and stays inert', (
      tester,
    ) async {
      await tester.pumpWidget(SuperappApp(link: _failLink()));
      await tester.pumpAndSettle();

      // The Where-to card sits below the fold after the redesign.
      await tester.scrollUntilVisible(
        find.byKey(const Key('where-to-card')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('where-to-card')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ride-screen')), findsOneWidget);

      await tester.tap(find.byKey(const Key('request-snapp')));
      await tester.pumpAndSettle();
      expect(find.textContaining('سفر واقعی درخواست نمی‌شود'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ride-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-screen')), findsOneWidget);
    });
  });

  group('DriverOS link (the one live link)', () {
    testWidgets('mints a handoff token and launches the driver app', (
      tester,
    ) async {
      final launched = <Uri>[];
      await tester.pumpWidget(
        SuperappApp(
          link: DriverOsLink(
            httpClient: MockClient((request) async {
              if (request.url.path.endsWith('/auth/login/')) {
                return _json({'token': 'session-token'});
              }
              if (request.url.path.endsWith('/auth/superapp/handoff/')) {
                expect(request.headers['Authorization'], 'Token session-token');
                return _json({
                  'handoff_token': 'synthetic-handoff',
                  'expires_in': 120,
                  'deep_link': 'driveros://superapp?token=synthetic-handoff',
                }, status: 201);
              }
              return _json({});
            }),
            launch: (uri) async {
              launched.add(uri);
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The DriverOS card sits below the fold; scroll to it first.
      await tester.scrollUntilVisible(
        find.byKey(const Key('open-driveros')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open-driveros')));
      // The busy state spins (an endless animation), so settle manually
      // and only pumpAndSettle once the spinner is gone again.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(launched, hasLength(1));
      expect(launched.single.scheme, 'driveros');
      expect(launched.single.host, 'superapp');
      expect(launched.single.queryParameters['token'], 'synthetic-handoff');
      expect(find.textContaining('یک‌بارمصرف'), findsOneWidget);
    });

    testWidgets('still opens the driver app when the backend is unreachable', (
      tester,
    ) async {
      final launched = <Uri>[];
      await tester.pumpWidget(
        SuperappApp(
          link: DriverOsLink(
            httpClient: MockClient((_) async => throw Exception('offline')),
            launch: (uri) async {
              launched.add(uri);
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The DriverOS card sits below the fold; scroll to it first.
      await tester.scrollUntilVisible(
        find.byKey(const Key('open-driveros')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open-driveros')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(launched.single.toString(), 'driveros://superapp');
      expect(find.textContaining('یک بار'), findsOneWidget);
    });

    testWidgets('reports failure when the driver app cannot be opened', (
      tester,
    ) async {
      final launched = <Uri>[];
      await tester.pumpWidget(
        SuperappApp(
          link: DriverOsLink(
            httpClient: MockClient((_) async => throw Exception('offline')),
            launch: (uri) async {
              launched.add(uri);
              return false;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The DriverOS card sits below the fold; scroll to it first.
      await tester.scrollUntilVisible(
        find.byKey(const Key('open-driveros')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open-driveros')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(launched, hasLength(1)); // the bare link, after the backend failed
      expect(find.textContaining('DriverOS باز نشد'), findsOneWidget);
    });

    test('HTML error pages do not break the handoff (falls back)', () async {
      final launched = <Uri>[];
      final link = DriverOsLink(
        httpClient: MockClient(
          (_) async => http.Response('<html>502 Bad Gateway</html>', 502),
        ),
        launch: (uri) async {
          launched.add(uri);
          return true;
        },
      );

      final result = await link.open();

      expect(result, DriverOsLaunch.fallback);
      expect(launched.single.toString(), 'driveros://superapp');
      link.close();
    });
  });
}

/// A link wired to fail everything: neither a backend nor an app. Used
/// by the pure-visual tests to prove they never depend on the live
/// link.
DriverOsLink _failLink() => DriverOsLink(
  httpClient: MockClient((_) async => throw Exception('offline')),
  launch: (_) async => false,
);
