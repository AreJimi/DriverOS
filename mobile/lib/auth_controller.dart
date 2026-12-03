/// Authentication state and controller for the DriverOS driver app.
///
/// Owns the session token lifecycle: secure storage, login, superapp
/// handoff exchange, and logout. The [go_router] redirect guard reads
/// [AuthStatus] from this controller to decide which routes are
/// reachable (SKILL.md section 8: secure authentication and token
/// handling; never persist tokens in plain preferences).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';

/// Authentication phases exposed to the router and UI.
enum AuthStatus { unknown, unauthenticated, authenticated }

/// The kind of account that signed in.
///
/// A **driver** sees their own data. A **staff** member (operations,
/// support, analytics) inspects a specific driver, named by
/// [AuthController.driverRef].
enum AccountRole { driver, staff }

/// Secure token store backed by flutter_secure_storage.
///
/// The [TokenStore] abstraction lives in [ApiClient]; this is the app
/// shell implementation used in production builds. Tests inject
/// [InMemoryTokenStore] instead.
class SecureTokenStore implements TokenStore {
  static const _key = 'driveros_api_token';
  final FlutterSecureStorage _storage;

  SecureTokenStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// Change notifier holding the authentication state.
///
/// The router listens via [Listenable] so navigation redirects re-run
/// whenever the session changes (login, logout, 401 handling).
class AuthController extends ChangeNotifier {
  final ApiClient api;
  final TokenStore tokenStore;

  AuthStatus _status = AuthStatus.unknown;
  String? _driverRef;
  AccountRole _role = AccountRole.driver;

  AuthController({required this.api, TokenStore? tokenStore})
      : tokenStore = tokenStore ?? SecureTokenStore();

  AuthStatus get status => _status;
  String? get driverRef => _driverRef;

  /// Whether the session belongs to a driver or to staff.
  AccountRole get role => _role;
  bool get isStaff => _role == AccountRole.staff;

  /// Whether a token exists on disk but has not been verified yet.
  /// Used by the router to show a loading state instead of flashing
  /// the login screen.
  bool _restoring = true;
  bool get restoring => _restoring;

  /// Restore any persisted session at app start.
  ///
  /// The persisted token is **verified against the backend**, not
  /// blindly trusted: a token saved by an older build (e.g. a staff
  /// account that this app cannot use, or one the backend no longer
  /// knows) would otherwise strand the driver on 403/401 error screens
  /// with no way back to login. When the backend rejects the token the
  /// session is cleared and the router lands on the login screen.
  ///
  /// A network/server failure keeps the restored session — the token may
  /// still be perfectly valid and the driver may simply be offline; the
  /// screens show their own retry states in that case.
  Future<void> restore() async {
    final token = await tokenStore.read();
    if (token == null || token.isEmpty) {
      _status = AuthStatus.unauthenticated;
      _restoring = false;
      notifyListeners();
      return;
    }
    // Optimistically show the app while the token is verified; if the
    // backend rejects it below, the state flips back to login.
    _status = AuthStatus.authenticated;
    _restoring = false;
    notifyListeners();
    try {
      await api.fetchProfile();
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.unauthorized ||
          e.kind == ApiErrorKind.forbidden) {
        await tokenStore.clear();
        _driverRef = null;
        _status = AuthStatus.unauthenticated;
        notifyListeners();
      }
      // 429/5xx: the token itself is fine; screens retry on their own.
    } catch (_) {
      // Network failure (socket/parse errors): keep the session.
    }
  }

  /// Username/password login against POST /api/v1/auth/login/.
  ///
  /// The response carries the role: `driver` accounts get their own
  /// profile; a `staff` session awaits a driver selection (the router
  /// sends it to the inspection picker) because the backend requires
  /// staff requests to name the driver with `?driver_ref=...`.
  Future<void> login(String username, String password) async {
    final result = await api.postObject('/auth/login/', {
      'username': username,
      'password': password,
    });

    await tokenStore.write(result['token'] as String);
    _role = result['role'] == 'staff' ? AccountRole.staff : AccountRole.driver;
    final driver = result['driver'] as Map<String, dynamic>?;
    _driverRef = driver?['driver_ref'] as String?;
    // A staff session starts with no inspected driver; a driver session
    // never sends driver_ref (the backend resolves their own profile).
    api.inspectedDriverRef = _driverRef;
    // A fresh login establishes a session — the router guard must run
    // its full logic now (e.g. send staff to the inspection picker),
    // not the "still restoring" early-exit.
    _restoring = false;
    _status = AuthStatus.authenticated;
    notifyListeners();
  }

  /// Staff only: select (or clear) the driver being inspected.
  ///
  /// The backend requires a `driver_ref` on every driver-facing request
  /// made by staff, so the inspected ref is kept in sync with the API
  /// client here — the single place the two stay consistent.
  void setInspectedDriver(String? driverRef) {
    if (_role != AccountRole.staff) return;
    _driverRef = driverRef;
    api.inspectedDriverRef = driverRef;
    notifyListeners();
  }

  /// Exchange a superapp handoff token for a driver session.
  ///
  /// Called when the app is opened via a superapp deep link
  /// (driveros://superapp?token=...). Returns true on success.
  Future<bool> exchangeHandoffToken(String handoffToken) async {
    try {
      final result = await api.postObject('/auth/superapp/exchange/', {
        'handoff_token': handoffToken,
      });
      await tokenStore.write(result['token'] as String);
      final driver = result['driver'] as Map<String, dynamic>?;
      _driverRef = driver?['driver_ref'] as String?;
      _role = AccountRole.driver; // handoff sessions are always drivers
      api.inspectedDriverRef = null;
      _restoring = false;
      _status = AuthStatus.authenticated;
      notifyListeners();
      return true;
    } on ApiException {
      return false;
    }
  }

  /// A 401 arrived from the API: the session is no longer valid.
  /// Clears the stored token and forces the router back to login.
  Future<void> handleUnauthorized() async {
    await tokenStore.clear();
    if (_status != AuthStatus.unauthenticated) {
      _status = AuthStatus.unauthenticated;
      notifyListeners();
    }
  }

  /// Explicit logout: clear the token and any cached session state.
  Future<void> logout() async {
    await tokenStore.clear();
    _driverRef = null;
    api.inspectedDriverRef = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }
}
