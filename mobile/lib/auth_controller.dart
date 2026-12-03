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
  /// profile. A `staff` response is **rejected client-side** — the
  /// backend requires staff requests to name the inspected driver
  /// (`?driver_ref=...`) and this app has no UI to do that, so a staff
  /// session would be a dead end of 403s.
  Future<void> login(String username, String password) async {
    final result = await api.postObject('/auth/login/', {
      'username': username,
      'password': password,
    });

    final role =
        result['role'] == 'staff' ? AccountRole.staff : AccountRole.driver;
    if (role == AccountRole.staff) {
      // Never establish a dead-end session; the login screen shows
      // [message] instead. Any previously stored token is cleared so a
      // stale session cannot linger.
      await tokenStore.clear();
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      throw const ApiException(
        ApiErrorKind.forbidden,
        'This is a staff account. The DriverOS app is for drivers — '
        'please sign in with your driver account.',
        code: ApiErrorCode.staffAccount,
      );
    }

    await tokenStore.write(result['token'] as String);
    _role = role;
    final driver = result['driver'] as Map<String, dynamic>?;
    _driverRef = driver?['driver_ref'] as String?;
    _status = AuthStatus.authenticated;
    notifyListeners();
  }

  /// Staff only: select the driver to inspect.
  ///
  /// The backend requires a `driver_ref` on every driver-facing request
  /// made by staff, so this must be set before any data can load.
  void setInspectedDriver(String? driverRef) {
    if (_role != AccountRole.staff) return;
    _driverRef = driverRef;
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
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }
}
