// Widget tests for the DriverOS driver app (SKILL.md section 11).
//
// Covers: model parsing, primary screens in loading/ready/empty/error
// states, and the shared StateView. All fixtures are synthetic.

import 'dart:convert';

import 'package:driveros_app/api_client.dart';
import 'package:driveros_app/app_router.dart';
import 'package:driveros_app/app_scope.dart';
import 'package:driveros_app/auth_controller.dart';
import 'package:driveros_app/fleet_query.dart';
import 'package:driveros_app/models.dart';
import 'package:driveros_app/screens.dart';
import 'package:driveros_app/staff_query.dart';
import 'package:driveros_app/ui_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

// --- Model parsing tests -----------------------------------------------------

void main() {
  group('Model parsing', () {
    test('ActivitySummary parses nulls as missing, not zero', () {
      final summary = ActivitySummary.fromJson({
        'period_start': '2026-11-01',
        'period_end': '2026-11-28',
        'completed_trips': 12,
        'active_days': 8,
        'last_trip_date': null,
        'days_since_last_trip': null,
        'online_minutes': null,
        'has_missing_components': true,
      });
      expect(summary.completedTrips, 12);
      expect(summary.lastTripDate, isNull);
      expect(summary.daysSinceLastTrip, isNull);
      expect(summary.hasMissingComponents, isTrue);
    });

    test('EarningsSummary keeps unavailable components distinct from zero', () {
      final summary = EarningsSummary.fromJson({
        'period_start': '2026-11-01',
        'period_end': '2026-11-28',
        'currency': 'IRR',
        'gross_fares': '1000.00',
        'commissions': null,
        'estimated_driver_net': null,
        'is_estimated': true,
        'has_missing_components': true,
      });
      expect(summary.grossFares, '1000.00');
      expect(summary.commissions, isNull);
      expect(summary.estimatedDriverNet, isNull);
      expect(summary.isEstimated, isTrue);
    });

    test('DriverOffer parses nested incentive', () {
      final offer = DriverOffer.fromJson({
        'id': 7,
        'status': 'viewed',
        'assigned_at': '2026-11-20T10:00:00Z',
        'incentive': {
          'code': 'WEEKLY-10',
          'title': 'Synthetic weekly offer',
          'description': 'Test fixture',
          'target_metric': 'completed_trips',
          'target_value': '10',
          'measurement_window_days': 7,
          'deadline_at': '2026-12-01T00:00:00Z',
          'currency': 'IRR',
          'status': 'live',
        },
      });
      expect(offer.id, 7);
      expect(offer.incentive.code, 'WEEKLY-10');
      expect(offer.status, 'viewed');
    });
  });

  group('ApiClient error mapping', () {
    test('maps 401 to unauthorized', () async {
      final client = ApiClient(
        httpClient: MockClient((_) async => _json({'detail': 'no'}, status: 401)),
      );
      await expectLater(
        client.fetchProfile(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.unauthorized)),
      );
    });

    test('maps 5xx to server', () async {
      final client = ApiClient(
        httpClient: MockClient((_) async => _json({}, status: 503)),
      );
      await expectLater(
        client.fetchProfile(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.server)),
      );
    });

    test('maps 429 to rateLimited', () async {
      final client = ApiClient(
        httpClient: MockClient((_) async => _json({}, status: 429)),
      );
      await expectLater(
        client.fetchProfile(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.rateLimited)),
      );
    });

    test('surfaces the backend detail for a 403 instead of a generic message',
        () async {
      // The reported symptom was a bare "Forbidden" from the login
      // endpoint; the app must show the actionable reason.
      final client = ApiClient(
        httpClient: MockClient((_) async => _json({
          'detail': 'This account is not linked to a driver profile. '
              'Contact support to link your driver account.',
          'code': 'not_a_driver',
        }, status: 403)),
      );
      await expectLater(
        client.fetchProfile(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.forbidden)
            .having((e) => e.code, 'code', 'not_a_driver')
            .having((e) => e.message, 'message',
                contains('not linked to a driver profile'))),
      );
    });

    test('falls back to a generic message when the body is not JSON', () async {
      final client = ApiClient(
        httpClient: MockClient((_) async => http.Response(
              '<html><body>Bad Gateway</body></html>',
              502,
            )),
      );
      await expectLater(
        client.fetchProfile(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.server)
            .having((e) => e.message, 'message', isNot(contains('<html>')))),
      );
    });
  });

  group('AuthController', () {
    test('login stores token and marks session authenticated', () async {
      final store = InMemoryTokenStore();
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({
              'token': 'synthetic-token',
              'driver': {'driver_ref': 'DRV-1', 'city': 'Tehran'},
            });
          }
          return _json({});
        }),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);

      await auth.login('driver1', 'password');

      expect(auth.status, AuthStatus.authenticated);
      expect(auth.driverRef, 'DRV-1');
      expect(await store.read(), 'synthetic-token');
    });

    test('sends the signed-in token on subsequent API calls', () async {
      // Regression: main() used to give ApiClient and AuthController
      // separate token stores, so no Authorization header was ever sent
      // and every screen failed with 403 "Authentication credentials
      // were not provided." Both must share one store.
      final store = InMemoryTokenStore();
      String? authorizationHeader;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({
              'token': 'synthetic-token',
              'driver': {'driver_ref': 'DRV-1', 'city': 'Tehran'},
            });
          }
          authorizationHeader = request.headers['Authorization'];
          return _json({
            'driver_ref': 'DRV-1',
            'city': 'Tehran',
            'account_status': 'active',
          });
        }),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);

      await auth.login('driver1', 'password');
      await client.fetchProfile();

      expect(authorizationHeader, 'Token synthetic-token');
    });

    test('staff sign-in awaits a driver selection', () async {
      final store = InMemoryTokenStore();
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({
              'token': 'staff-token',
              'role': 'staff',
              'user': {'username': 'ops'},
            });
          }
          return _json({});
        }),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);

      await auth.login('ops', 'password');

      expect(auth.status, AuthStatus.authenticated);
      expect(auth.isStaff, isTrue);
      expect(auth.driverRef, isNull);
      // No driver_ref is sent until the staff member picks a driver.
      expect(client.inspectedDriverRef, isNull);
      expect(await store.read(), 'staff-token');
    });

    test('selecting a driver syncs the inspected ref into the API client',
        () async {
      final store = InMemoryTokenStore();
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({'token': 'staff-token', 'role': 'staff'});
          }
          return _json({});
        }),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);
      await auth.login('ops', 'password');

      auth.setInspectedDriver('D-DEV-001');

      expect(auth.driverRef, 'D-DEV-001');
      expect(client.inspectedDriverRef, 'D-DEV-001');

      auth.setInspectedDriver(null);
      expect(auth.driverRef, isNull);
      expect(client.inspectedDriverRef, isNull);
    });

    test('superapp handoff exchange stores token', () async {
      final store = InMemoryTokenStore();
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/superapp/exchange/')) {
            return _json({
              'token': 'handoff-token',
              'driver': {'driver_ref': 'DRV-2'},
            });
          }
          return _json({}, status: 400);
        }),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);

      final ok = await auth.exchangeHandoffToken('synthetic-handoff');

      expect(ok, isTrue);
      expect(auth.status, AuthStatus.authenticated);
      expect(await store.read(), 'handoff-token');
    });

    test('invalid handoff token leaves session unauthenticated', () async {
      final store = InMemoryTokenStore();
      final client = ApiClient(
        httpClient: MockClient((_) async => _json({'detail': 'invalid'}, status: 400)),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);

      final ok = await auth.exchangeHandoffToken('expired');

      expect(ok, isFalse);
      expect(auth.status, AuthStatus.unknown);
      expect(await store.read(), isNull);
    });

    test('logout clears stored token', () async {
      final store = InMemoryTokenStore();
      await store.write('token');
      // restore() now verifies the token against the backend; inject a
      // mock so no real network is touched.
      final client = ApiClient(
        httpClient: MockClient(
            (request) async => _json({'driver_ref': 'DRV-1'})),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);
      await auth.restore();
      expect(auth.status, AuthStatus.authenticated);

      await auth.logout();

      expect(auth.status, AuthStatus.unauthenticated);
      expect(await store.read(), isNull);
    });

    test('restore clears a persisted token the backend rejects', () async {
      // Regression: a token saved by an older build (e.g. a staff
      // account this app cannot use) used to strand the driver on 403
      // error screens with no way back to login.
      final store = InMemoryTokenStore();
      await store.write('staff-token');
      final client = ApiClient(
        httpClient: MockClient((_) async => _json(
            {'detail': 'Staff requests must name the driver.'},
            status: 403)),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);

      await auth.restore();

      expect(auth.status, AuthStatus.unauthenticated);
      expect(await store.read(), isNull);
    });

    test('restore keeps the session when the backend is unreachable',
        () async {
      final store = InMemoryTokenStore();
      await store.write('driver-token');
      final client = ApiClient(
        httpClient:
            MockClient((_) async => throw const SocketExceptionStub()),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);

      await auth.restore();

      // Offline at startup must not log the driver out.
      expect(auth.status, AuthStatus.authenticated);
      expect(await store.read(), 'driver-token');
    });

    test('401 callback clears session', () async {
      final store = InMemoryTokenStore();
      await store.write('stale-token');
      final client = ApiClient(
        httpClient: MockClient((_) async => _json({'detail': 'no'}, status: 401)),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);
      client.onUnauthorized = () => auth.handleUnauthorized();
      await auth.restore();

      await expectLater(client.fetchProfile(), throwsA(isA<ApiException>()));
      await Future<void>.delayed(Duration.zero);

      expect(auth.status, AuthStatus.unauthenticated);
      expect(await store.read(), isNull);
    });
  });

  group('LoginScreen', () {
    testWidgets('shows the backend reason when the account is not a driver',
        (tester) async {
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({
              'detail': 'This account is not linked to a driver profile. '
                  'Contact support to link your driver account.',
              'code': 'not_a_driver',
            }, status: 403);
          }
          return _json({});
        }),
      );
      final auth = AuthController(api: client, tokenStore: InMemoryTokenStore());
      await tester.pumpWidget(DriverOsScope(
        api: client,
        auth: auth,
        child: const MaterialApp(home: LoginScreen()),
      ));

      await tester.enterText(
          find.widgetWithText(TextFormField, 'نام کاربری'), 'someone');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'رمز عبور'), 'secret');
      await tester.tap(find.text('ورود'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('not linked to a driver profile'),
        findsOneWidget,
      );
      expect(auth.status, AuthStatus.unknown); // no session was established
    });

    testWidgets('shows invalid credentials for a rejected sign-in',
        (tester) async {
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({
              'detail': 'Invalid credentials.',
              'code': 'invalid_credentials',
            }, status: 400);
          }
          return _json({});
        }),
      );
      final auth = AuthController(api: client, tokenStore: InMemoryTokenStore());
      await tester.pumpWidget(DriverOsScope(
        api: client,
        auth: auth,
        child: const MaterialApp(home: LoginScreen()),
      ));

      await tester.enterText(
          find.widgetWithText(TextFormField, 'نام کاربری'), 'someone');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'رمز عبور'), 'wrong');
      await tester.tap(find.text('ورود'));
      await tester.pumpAndSettle();

      expect(find.text('Invalid credentials.'), findsOneWidget);
    });
  });

  group('StateView', () {
    testWidgets('shows loading, empty, and error states', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: StateView(state: LoadState.loading)),
      ));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: StateView(state: LoadState.empty, emptyLabel: 'Empty here'))),
      );
      expect(find.text('Empty here'), findsOneWidget);

      var retried = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StateView(
            state: LoadState.error,
            errorLabel: 'Failed',
            onRetry: () => retried = true,
          ),
        ),
      ));
      expect(find.text('Failed'), findsOneWidget);
      await tester.tap(find.text('تلاش دوباره'));
      expect(retried, isTrue);
    });
  });

  group('EarningsScreen', () {
    testWidgets('renders summary with unavailable components', (tester) async {
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/earnings/summary/')) {
            return _json({
              'period_start': '2026-11-01',
              'period_end': '2026-11-28',
              'currency': 'IRR',
              'gross_fares': '5000.00',
              'commissions': '500.00',
              'other_deductions': '0.00',
              'bonuses': '100.00',
              'fuel_cost': null,
              'maintenance_cost': null,
              'estimated_driver_net': null,
              'is_estimated': true,
              'has_missing_components': true,
            });
          }
          return _json({});
        }),
      );
      await tester.pumpWidget(MaterialApp(home: EarningsScreen(api: client)));
      await tester.pumpAndSettle();

      expect(find.text('درآمد خالص تقریبی'), findsOneWidget);
      expect(find.text('در دسترس نیست'), findsWidgets);
      expect(find.text('گزارش نشده'), findsWidgets);
      expect(find.byType(StaleDataBanner), findsOneWidget);
    });

    testWidgets('shows error state with retry on failure', (tester) async {
      final client = ApiClient(
        httpClient: MockClient((_) async => throw const SocketExceptionStub()),
      );
      await tester.pumpWidget(MaterialApp(home: EarningsScreen(api: client)));
      await tester.pumpAndSettle();

      expect(find.text('تلاش دوباره'), findsOneWidget);
    });
  });

  group('IncentivesScreen', () {
    testWidgets('shows empty state when no offers', (tester) async {
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/incentives/offers/')) {
            return _json([]);
          }
          return _json({});
        }),
      );
      await tester.pumpWidget(MaterialApp(home: IncentivesScreen(api: client)));
      await tester.pumpAndSettle();

      expect(find.text('در حال حاضر طرح تشویقی فعالی ندارید. طرح‌های جدید اینجا نمایش داده می‌شوند.'),
          findsOneWidget);
    });

    testWidgets('renders offer cards with lifecycle text', (tester) async {
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/incentives/offers/')) {
            return _json([
              {
                'id': 1,
                'status': 'completed',
                'assigned_at': '2026-11-20T10:00:00Z',
                'incentive': {
                  'code': 'WEEKLY-10',
                  'title': 'Synthetic weekly offer',
                  'description': 'Complete 10 trips',
                  'target_metric': 'completed_trips',
                  'target_value': '10',
                  'measurement_window_days': 7,
                  'deadline_at': '2026-12-01T00:00:00Z',
                  'currency': 'IRR',
                  'status': 'live',
                },
              }
            ]);
          }
          return _json({});
        }),
      );
      await tester.pumpWidget(MaterialApp(home: IncentivesScreen(api: client)));
      await tester.pumpAndSettle();

      expect(find.text('Synthetic weekly offer'), findsOneWidget);
      expect(find.text('هدف تکمیل شد! پرداخت پاداش در حال انجام است.'),
          findsOneWidget);
      expect(find.text('تکمیل شده'), findsOneWidget); // status chip
    });
  });

  group('GrowthScreen', () {
    testWidgets('renders recommendations with dismiss control', (tester) async {
      var feedbackCalls = 0;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/recommendations/')) {
            return _json([
              {
                'id': 3,
                'recommendation_type': 'daily_action',
                'action': 'Synthetic suggested action',
                'expected_benefit': 'May help you plan the day',
                'status': 'delivered',
                'created_at': '2026-11-27T09:00:00Z',
              }
            ]);
          }
          if (request.url.path.contains('/feedback/')) {
            feedbackCalls++;
            return _json({'detail': 'ok'});
          }
          return _json({});
        }),
      );
      await tester.pumpWidget(MaterialApp(home: GrowthScreen(api: client)));
      await tester.pumpAndSettle();

      expect(find.text('Synthetic suggested action'), findsOneWidget);
      expect(find.text('برای من نیست'), findsOneWidget);

      await tester.tap(find.text('برای من نیست'));
      await tester.pumpAndSettle();
      expect(feedbackCalls, 1);
    });
  });

  group('Router auth guard and deep links', () {
    Future<AuthController> pumpApp(WidgetTester tester,
        {required MockClient httpClient, TokenStore? tokenStore}) async {
      // Tests must never touch real secure storage: an unset store falls
      // back to the shared in-memory store for BOTH client and controller
      // (the same contract main() wires up in production).
      tokenStore ??= InMemoryTokenStore();
      final client = ApiClient(httpClient: httpClient, tokenStore: tokenStore);
      final auth = AuthController(api: client, tokenStore: tokenStore);
      await auth.restore();
      await tester.pumpWidget(DriverOsScope(
        api: client,
        auth: auth,
        child: MaterialApp.router(routerConfig: buildRouter(auth)),
      ));
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('unauthenticated driver is redirected to login',
        (tester) async {
      await pumpApp(tester, httpClient: MockClient((_) async => _json({})));
      expect(find.text('ورود به حساب راننده'), findsOneWidget);
    });

    testWidgets('authenticated driver reaches the home shell',
        (tester) async {
      final store = InMemoryTokenStore();
      await store.write('synthetic-token');
      await pumpApp(
        tester,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/drivers/me/')) {
            return _json({
              'driver_ref': 'DRV-1',
              'city': 'Tehran',
              'account_status': 'active',
              'activity_status': 'active',
              'preferred_locale': 'en',
              'time_zone': 'UTC',
            });
          }
          if (request.url.path.endsWith('/activity/summary/')) {
            return _json({
              'period_start': '2026-11-01',
              'period_end': '2026-11-28',
              'completed_trips': 5,
              'active_days': 4,
              'has_missing_components': false,
            });
          }
          if (request.url.path.endsWith('/segments/churn_status/')) {
            return _json({'state': 'healthy', 'threshold_days': 14});
          }
          if (request.url.path.endsWith('/recommendations/')) {
            return _json([]);
          }
          return _json({});
        }),
        tokenStore: store,
      );
      expect(find.text('اسنپ راننده'), findsOneWidget);
    });

    testWidgets('staff without a selected driver is routed to the picker',
        (tester) async {
      final store = InMemoryTokenStore();
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({'token': 'staff-token', 'role': 'staff'});
          }
          if (request.url.path.endsWith('/staff/drivers/')) {
            return _json([
              {
                'driver_ref': 'D-1',
                'city': 'Tehran',
                'account_status': 'active',
                'activity_status': 'active',
              },
            ]);
          }
          return _json({});
        }),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);
      await auth.login('ops', 'pw');
      await tester.pumpWidget(DriverOsScope(
        api: client,
        auth: auth,
        child: MaterialApp.router(routerConfig: buildRouter(auth)),
      ));
      await tester.pumpAndSettle();

      expect(find.text('انتخاب راننده برای بازرسی'), findsOneWidget);
    });

    testWidgets('driveros://superapp deep link opens the handoff screen',
        (tester) async {
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/superapp/exchange/')) {
            // Small fake delay so the transient "Signing you in…"
            // state is observable — with an instant response the app
            // navigates home within the same pump cycle.
            await Future<void>.delayed(const Duration(milliseconds: 50));
            return _json({
              'token': 'exchanged-token',
              'driver': {'driver_ref': 'DRV-9'},
            });
          }
          return _json({});
        }),
      );
      final store = InMemoryTokenStore();
      final auth = AuthController(api: client, tokenStore: store);
      await auth.restore();
      // Build ONE router and use it for both the widget tree and the
      // simulated deep link — go() on a detached second instance would
      // never move the on-screen router.
      final router = buildRouter(auth);
      await tester.pumpWidget(DriverOsScope(
        api: client,
        auth: auth,
        child: MaterialApp.router(routerConfig: router),
      ));
      // Simulate the platform delivering the superapp deep link.
      final location = deepLinkLocation(
          Uri.parse('driveros://superapp?token=synthetic-handoff'));
      expect(location, '/superapp?token=synthetic-handoff');
      router.go(location!);

      // Drive the exchange with explicit pumps: the handoff screen shows
      // an indeterminate spinner while it exchanges, so pumpAndSettle
      // (which waits for all animations to end) would time out. The
      // navigation itself needs one pump to flush and one to build the
      // handoff screen's frame.
      await tester.pump(); // flush the router navigation microtask
      await tester.pump(); // handoff screen mounts and starts exchanging
      expect(find.text('در حال ورود از طریق سوپراپ…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 50)); // exchange completes
      await tester.pump(); // rebuild after the redirect into the app

      expect(auth.status, AuthStatus.authenticated);
      expect(await store.read(), 'exchanged-token');
      expect(find.text('اسنپ راننده'), findsOneWidget);
    });

    test('deepLinkLocation maps known hosts and preserves the query', () {
      expect(
        deepLinkLocation(Uri.parse('driveros://superapp?token=abc')),
        '/superapp?token=abc',
      );
      expect(deepLinkLocation(Uri.parse('driveros://offers')), '/offers');
      expect(deepLinkLocation(Uri.parse('driveros://unknown')), isNull);
      // Path-based links are left untouched.
      expect(
        deepLinkLocation(Uri.parse('https://driveros.snapp.site/offers')),
        isNull,
      );
    });
  });

  group('StaffDriverPickerScreen', () {
    testWidgets('lists drivers and selects one for inspection',
        (tester) async {
      final store = InMemoryTokenStore();
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({'token': 'staff-token', 'role': 'staff'});
          }
          if (request.url.path.endsWith('/staff/drivers/')) {
            return _json([
              {
                'driver_ref': 'D-1',
                'city': 'Tehran',
                'account_status': 'active',
                'activity_status': 'active',
              },
              {
                'driver_ref': 'D-2',
                'city': 'Isfahan',
                'account_status': 'active',
                'activity_status': 'active',
              },
            ]);
          }
          return _json({});
        }),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);
      await auth.login('ops', 'pw');
      final router = buildRouter(auth);
      await tester.pumpWidget(DriverOsScope(
        api: client,
        auth: auth,
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();

      expect(find.text('D-1'), findsOneWidget);
      expect(find.text('D-2'), findsOneWidget);

      await tester.tap(find.text('D-2'));
      await tester.pumpAndSettle();

      expect(auth.driverRef, 'D-2');
      expect(client.inspectedDriverRef, 'D-2');
      // The router moved into the app after the selection.
      expect(find.text('اسنپ راننده'), findsOneWidget);
    });

    testWidgets('search filters the directory by reference and city',
        (tester) async {
      final store = InMemoryTokenStore();
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/login/')) {
            return _json({'token': 'staff-token', 'role': 'staff'});
          }
          if (request.url.path.endsWith('/staff/drivers/')) {
            return _json([
              {
                'driver_ref': 'D-1',
                'city': 'Tehran',
                'account_status': 'active',
                'activity_status': 'active',
              },
              {
                'driver_ref': 'D-2',
                'city': 'Isfahan',
                'account_status': 'active',
                'activity_status': 'active',
              },
            ]);
          }
          return _json({});
        }),
        tokenStore: store,
      );
      final auth = AuthController(api: client, tokenStore: store);
      await auth.login('ops', 'pw');
      final router = buildRouter(auth);
      await tester.pumpWidget(DriverOsScope(
        api: client,
        auth: auth,
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.byType(TextField), 'Isfahan');
      await tester.pumpAndSettle();

      expect(find.text('D-1'), findsNothing);
      expect(find.text('D-2'), findsOneWidget);
    });
  });

  group('Fleet query (filters and sorting)', () {
    FleetSnapshotSummary s(
      int id, {
      String city = 'THR',
      String risk = 'Low',
      String cs = 'Active',
      String stage = 'Normal',
      String seg = 'Full-time',
      String? need,
      int score = 10,
      int? last = 1,
      int? r30 = 10,
      int? comm = 1000000,
    }) =>
        FleetSnapshotSummary(
          driverId: id,
          city: city,
          risk: risk,
          churnState: cs,
          activityStage: stage,
          score: score,
          daysSinceLastTrip: last,
          segment: seg,
          mainNeed: need,
          ridesLast30d: r30,
          prevRides30d: r30,
          commissionMonthly: comm,
        );

    final fleet = [
      s(1, city: 'THR', risk: 'High', cs: 'Churned', score: 90, last: 20, r30: 0, comm: 0),
      s(2, city: 'TAB', risk: 'Medium', cs: 'Approaching-14d', score: 60, last: 10, r30: 25, comm: 1500000, need: 'fuel_cost'),
      s(3, city: 'THR', risk: 'Low', score: 20, last: 2, r30: 60, comm: 3000000),
      s(4, city: 'QOM', risk: 'Low', score: 30, last: null, r30: null, comm: null),
    ];

    test('categorical field filters narrow the list', () {
      expect(
        applyFleetFilters(fleet, '', FleetFilters(city: 'THR')).map((s) => s.driverId),
        [1, 3],
      );
      expect(
        applyFleetFilters(fleet, '', FleetFilters(risk: 'Low')).map((s) => s.driverId),
        [3, 4],
      );
      expect(
        applyFleetFilters(fleet, '', FleetFilters(mainNeed: 'fuel_cost')).map((s) => s.driverId),
        [2],
      );
    });

    test('advanced filters: score window, idle bucket, floors, has-trip', () {
      final scored = applyFleetFilters(
        fleet, '', const FleetFilters(scoreMin: 50, scoreMax: 90),
      );
      expect(scored.map((s) => s.driverId), [1, 2]);

      final cooling = applyFleetFilters(
        fleet, '', const FleetFilters(idleBucket: '7-13'),
      );
      expect(cooling.map((s) => s.driverId), [2]);

      final busy = applyFleetFilters(fleet, '', const FleetFilters(minRides: 20));
      expect(busy.map((s) => s.driverId), [2, 3]);

      final paid = applyFleetFilters(
        fleet, '', const FleetFilters(minCommission: 1000000),
      );
      expect(paid.map((s) => s.driverId), [2, 3]);

      final withTrip = applyFleetFilters(fleet, '', const FleetFilters(onlyWithTrip: true));
      expect(withTrip.map((s) => s.driverId), [1, 2, 3]);
    });

    test('free-text query still matches id, city and need', () {
      expect(applyFleetFilters(fleet, 'tab', FleetFilters.empty).map((s) => s.driverId), [2]);
      expect(applyFleetFilters(fleet, 'fuel', FleetFilters.empty).map((s) => s.driverId), [2]);
      expect(applyFleetFilters(fleet, '9', FleetFilters.empty).map((s) => s.driverId), isEmpty);
    });

    test('sorting respects direction and sinks missing values last', () {
      final byScore = [...fleet];
      sortFleetSummaries(byScore, FleetSortKey.riskScore, false);
      expect(byScore.map((s) => s.driverId), [1, 2, 4, 3]);

      final byIdle = [...fleet];
      sortFleetSummaries(byIdle, FleetSortKey.daysIdle, false);
      // Driver 4 has no recorded trip — always last, even descending.
      expect(byIdle.map((s) => s.driverId), [1, 2, 3, 4]);

      final byCommission = [...fleet];
      sortFleetSummaries(byCommission, FleetSortKey.commission, true);
      // 0 is a real value (sorts first); missing (4) sinks last.
      expect(byCommission.map((s) => s.driverId), [1, 2, 3, 4]);
    });

    test('activeCount counts constraints; empty filters are neutral', () {
      expect(FleetFilters.empty.activeCount, 0);
      expect(FleetFilters.empty.isActive, isFalse);
      const f = FleetFilters(city: 'THR', minRides: 10, onlyWithTrip: true);
      expect(f.activeCount, 3);
    });
  });

  group('Staff query (picker filters and sorting)', () {
    StaffDriver d(
      String ref, {
      String city = 'THR',
      String account = 'active',
      String activity = 'active',
      bool hasLogin = false,
      String? source = 'dataset',
      bool hasIncentive = false,
      bool hasGrowth = false,
    }) =>
        StaffDriver(
          driverRef: ref,
          city: city,
          accountStatus: account,
          activityStatus: activity,
          hasLogin: hasLogin,
          source: source,
          hasIncentive: hasIncentive,
          hasGrowth: hasGrowth,
        );

    final directory = [
      d('9000001', city: 'QOM', account: 'suspended', activity: 'churned'),
      d('9000002', city: 'TAB', activity: 'active', hasLogin: true),
      d('D-DEV-001', city: 'Tehran', source: 'demo', hasLogin: true),
      d('9000003', city: 'TAB', account: 'pending', activity: 'declining'),
    ];

    test('categorical field filters narrow the directory', () {
      expect(
        applyStaffFilters(directory, '', StaffFilters(city: 'TAB')).map((d) => d.driverRef),
        ['9000002', '9000003'],
      );
      expect(
        applyStaffFilters(directory, '', StaffFilters(accountStatus: 'active'))
            .map((d) => d.driverRef),
        ['9000002', 'D-DEV-001'],
      );
      expect(
        applyStaffFilters(directory, '', StaffFilters(activityStatus: 'churned'))
            .map((d) => d.driverRef),
        ['9000001'],
      );
      expect(
        applyStaffFilters(directory, '', StaffFilters(source: 'demo'))
            .map((d) => d.driverRef),
        ['D-DEV-001'],
      );
    });

    test('advanced filter keeps only drivers with a linked login', () {
      final withLogin =
          applyStaffFilters(directory, '', const StaffFilters(onlyWithLogin: true));
      expect(withLogin.map((d) => d.driverRef), ['9000002', 'D-DEV-001']);
    });

    test('incentive and growth filters narrow the directory', () {
      final flagged = [
        d('9000002', hasIncentive: true, hasGrowth: false),
        d('9000003', hasIncentive: false, hasGrowth: true),
        d('D-DEV-001', hasIncentive: true, hasGrowth: true),
      ];
      expect(
        applyStaffFilters(flagged, '', const StaffFilters(hasIncentive: true))
            .map((d) => d.driverRef),
        ['9000002', 'D-DEV-001'],
      );
      expect(
        applyStaffFilters(flagged, '', const StaffFilters(hasGrowth: true))
            .map((d) => d.driverRef),
        ['9000003', 'D-DEV-001'],
      );
      // Combined: both plans.
      expect(
        applyStaffFilters(flagged, '',
                const StaffFilters(hasIncentive: true, hasGrowth: true))
            .map((d) => d.driverRef),
        ['D-DEV-001'],
      );
    });

    test('free-text query matches ref and city', () {
      expect(applyStaffFilters(directory, 'tab', StaffFilters.empty).map((d) => d.driverRef),
          ['9000002', '9000003']);
      expect(applyStaffFilters(directory, 'dev', StaffFilters.empty).map((d) => d.driverRef),
          ['D-DEV-001']);
    });

    test('sorting respects direction with stable tie-breaks', () {
      final byRef = [...directory];
      sortStaffDrivers(byRef, StaffSortKey.driverRef, false);
      expect(byRef.map((d) => d.driverRef).first, 'D-DEV-001');

      final byCity = [...directory];
      sortStaffDrivers(byCity, StaffSortKey.city, true);
      // QOM, TAB, TAB, Tehran — ties fall back to the ref.
      expect(byCity.map((d) => d.driverRef), ['9000001', '9000002', '9000003', 'D-DEV-001']);
    });

    test('activeCount counts constraints; empty filters are neutral', () {
      expect(StaffFilters.empty.activeCount, 0);
      const f = StaffFilters(city: 'TAB', onlyWithLogin: true);
      expect(f.activeCount, 2);
    });
  });
}

/// A stub exception that mimics a network failure for MockClient.
class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
}
