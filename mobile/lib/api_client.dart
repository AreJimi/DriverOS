/// Centralized API client for the DriverOS driver-facing API.
///
/// All requests go through [ApiClient] so authentication, error
/// mapping, and base-URL handling stay in one place. The client never
/// computes business rules — eligibility, churn state, and payouts are
/// authoritative on the backend.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

/// Base URL override for tests; defaults to the deployed backend.
const String kDefaultBaseUrl = String.fromEnvironment(
  'DRIVEROS_API_URL',
  defaultValue: 'http://localhost:8000/api/v1',
);

/// Token store abstraction; inject a secure implementation in the app
/// shell (e.g. flutter_secure_storage). Never persist tokens in
/// plain preferences.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

/// In-memory token store used for tests.
class InMemoryTokenStore implements TokenStore {
  String? _token;
  @override
  Future<void> clear() async => _token = null;
  @override
  Future<String?> read() async => _token;
  @override
  Future<void> write(String token) async => _token = token;
}

/// Typed API failures with stable kinds for UI state handling.
enum ApiErrorKind {
  network,
  unauthorized,
  forbidden,
  notFound,
  rateLimited,
  server,
  unknown,
}

/// Machine-readable error codes returned by the backend alongside the
/// human-readable `detail` (see `backend/driveros/auth_views.py`).
///
/// The client maps these to specific, actionable copy instead of
/// showing a generic "you do not have access" message.
class ApiErrorCode {
  static const notADriver = 'not_a_driver';
  static const staffAccount = 'staff_account';
  static const accountNotActive = 'account_not_active';
  static const invalidCredentials = 'invalid_credentials';
  static const missingFields = 'missing_fields';
  static const invalidHandoffToken = 'invalid_handoff_token';
}

class ApiException implements Exception {
  final ApiErrorKind kind;

  /// Message to show the driver. Prefers the backend's `detail` when it
  /// is actionable, otherwise falls back to a kind-specific default.
  final String message;

  /// The backend's machine-readable error code, when present.
  final String? code;

  const ApiException(this.kind, this.message, {this.code});

  @override
  String toString() => message;
}

class ApiClient {
  final http.Client _http;
  final TokenStore tokenStore;
  final String baseUrl;

  /// The driver a **staff** session is inspecting.
  ///
  /// The backend requires staff requests to name the driver they are
  /// reading (`?driver_ref=...`); driver sessions never send it and
  /// always resolve to their own profile.
  String? inspectedDriverRef;

  /// Optional callback invoked when the backend returns 401 so the app
  /// shell can clear the session and route back to login.
  void Function()? onUnauthorized;

  ApiClient({
    http.Client? httpClient,
    TokenStore? tokenStore,
    this.baseUrl = kDefaultBaseUrl,
  })  : _http = httpClient ?? http.Client(),
        tokenStore = tokenStore ?? InMemoryTokenStore();

  /// Append the staff driver selector to [path] when one is set.
  String _withDriverRef(String path) {
    final ref = inspectedDriverRef;
    if (ref == null || ref.isEmpty) return path;
    final separator = path.contains('?') ? '&' : '?';
    return '$path${separator}driver_ref=${Uri.encodeComponent(ref)}';
  }

  Future<Map<String, String>> _headers() async {
    final token = await tokenStore.read();
    return {
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Token $token',
    };
  }

  /// GET a JSON list endpoint.
  ///
  /// The backend paginates list endpoints and returns
  /// ``{"count": ..., "results": [...]}``; a bare JSON array is also
  /// accepted so the client works with both shapes.
  Future<List<dynamic>> getList(String path) async {
    final response = await _http.get(
      Uri.parse('$baseUrl${_withDriverRef(path)}'),
      headers: await _headers(),
    );
    _throwForStatus(response);
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is List<dynamic>) return decoded;
    if (decoded is Map<String, dynamic>) {
      final results = decoded['results'];
      if (results is List<dynamic>) return results;
    }
    return const [];
  }

  /// GET a JSON object endpoint.
  Future<Map<String, dynamic>> getObject(String path) async {
    final response = await _http.get(
      Uri.parse('$baseUrl${_withDriverRef(path)}'),
      headers: await _headers(),
    );
    _throwForStatus(response);
    return jsonDecode(utf8.decode(response.bodyBytes))
        as Map<String, dynamic>;
  }

  /// POST a JSON body.
  Future<Map<String, dynamic>> postObject(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await _http.post(
      Uri.parse('$baseUrl${_withDriverRef(path)}'),
      headers: {...await _headers(), 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    _throwForStatus(response);
    if (response.body.isEmpty) return const {};
    return jsonDecode(utf8.decode(response.bodyBytes))
        as Map<String, dynamic>;
  }

  /// Decode a JSON error body into a map, tolerating non-JSON bodies
  /// (e.g. an HTML error page from a proxy or a non-Django server).
  Map<String, dynamic> _errorBody(http.Response response) {
    if (response.body.isEmpty) return const {};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }

  /// The backend's `detail` is written for drivers and is actionable
  /// (e.g. "This account is not linked to a driver profile. Contact
  /// support to link your driver account."). Prefer it over a generic
  /// message, but never leak a raw server error or HTML body.
  String _messageFor(http.Response response, Map<String, dynamic> body,
      ApiErrorKind fallbackKind) {
    final detail = body['detail'];
    // DRF field-validation errors arrive as a field -> message map, not
    // as a string, so only a string `detail` is safe to show verbatim.
    if (detail is String && detail.trim().isNotEmpty) {
      return detail.trim();
    }
    switch (fallbackKind) {
      case ApiErrorKind.rateLimited:
        return 'Too many sign-in attempts. Please wait a minute and try again.';
      case ApiErrorKind.forbidden:
        return 'You do not have access to this.';
      case ApiErrorKind.unauthorized:
        return 'Please sign in again to continue.';
      case ApiErrorKind.notFound:
        return 'This information is not available.';
      case ApiErrorKind.server:
        return 'The service is temporarily unavailable. Please try again.';
      case ApiErrorKind.network:
        return 'You appear to be offline. Check your connection and try again.';
      case ApiErrorKind.unknown:
        return 'Something went wrong. Please try again.';
    }
  }

  void _throwForStatus(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    final body = _errorBody(response);
    final code = body['code'] is String ? body['code'] as String : null;

    switch (response.statusCode) {
      case 400:
        throw ApiException(
          ApiErrorKind.unknown,
          _messageFor(response, body, ApiErrorKind.unknown),
          code: code,
        );
      case 401:
        onUnauthorized?.call();
        throw ApiException(
          ApiErrorKind.unauthorized,
          _messageFor(response, body, ApiErrorKind.unauthorized),
          code: code,
        );
      case 403:
        throw ApiException(
          ApiErrorKind.forbidden,
          _messageFor(response, body, ApiErrorKind.forbidden),
          code: code,
        );
      case 404:
        throw ApiException(
          ApiErrorKind.notFound,
          _messageFor(response, body, ApiErrorKind.notFound),
          code: code,
        );
      case 429:
        throw ApiException(
          ApiErrorKind.rateLimited,
          _messageFor(response, body, ApiErrorKind.rateLimited),
          code: code,
        );
      default:
        if (response.statusCode >= 500) {
          throw ApiException(
            ApiErrorKind.server,
            _messageFor(response, body, ApiErrorKind.server),
            code: code,
          );
        }
        throw ApiException(
          ApiErrorKind.unknown,
          _messageFor(response, body, ApiErrorKind.unknown),
          code: code,
        );
    }
  }

  // --- Driver-facing endpoints -------------------------------------------

  /// Staff-only: the driver directory for the inspection picker
  /// (GET /api/v1/staff/drivers/).
  Future<List<StaffDriver>> fetchStaffDrivers() async =>
      (await getList('/staff/drivers/'))
          .map((e) => StaffDriver.fromJson(e as Map<String, dynamic>))
          .toList();

  Future<DriverProfile> fetchProfile() async =>
      DriverProfile.fromJson(await getObject('/drivers/me/'));

  Future<ActivitySummary> fetchActivitySummary() async =>
      ActivitySummary.fromJson(await getObject('/activity/summary/'));

  Future<EarningsSummary> fetchEarningsSummary() async =>
      EarningsSummary.fromJson(await getObject('/earnings/summary/'));

  Future<ChurnStatus> fetchChurnStatus() async =>
      ChurnStatus.fromJson(await getObject('/segments/churn_status/'));

  Future<List<DriverOffer>> fetchOffers() async => (await getList('/incentives/offers/'))
      .map((e) => DriverOffer.fromJson(e as Map<String, dynamic>))
      .toList();

  Future<List<Recommendation>> fetchRecommendations() async =>
      (await getList('/recommendations/'))
          .map((e) => Recommendation.fromJson(e as Map<String, dynamic>))
          .toList();

  /// Report an offer as viewed; duplicate events are ignored by the
  /// backend via dedup keys.
  Future<void> reportOfferViewed(int offerId, String dedupKey) async {
    await postObject('/incentives/$offerId/events/', {
      'event_type': 'viewed',
      'dedup_key': dedupKey,
    });
  }

  /// Submit feedback on a recommendation; not-useful dismisses it.
  Future<void> submitFeedback(int recommendationId, bool isUseful,
      {String comment = ''}) async {
    await postObject('/recommendations/$recommendationId/feedback/', {
      'is_useful': isUseful,
      'comment': comment,
    });
  }

  // --- Fleet dataset endpoints (/api/fleet) --------------------------------

  /// The fleet dataset API lives next to /api/v1, not under it.
  String get fleetBaseUrl => baseUrl.replaceAll(RegExp(r'/api/v1/?$'), '');

  /// The fleet catalog: one summary per driver in the imported
  /// management dataset (GET /api/fleet/snapshots/).
  Future<List<FleetSnapshotSummary>> fetchFleetSnapshots({int limit = 1000}) async {
    final response = await _http.get(
      Uri.parse('$fleetBaseUrl/api/fleet/snapshots/?limit=$limit'),
      headers: await _headers(),
    );
    _throwForStatus(response);
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final results = decoded is Map<String, dynamic>
        ? decoded['results']
        : decoded;
    return ((results as List<dynamic>?) ?? const [])
        .map((e) => FleetSnapshotSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// The full dataset document for one driver
  /// (GET /api/fleet/snapshots/`<driver_id>`/).
  Future<DriverSnapshot> fetchDriverSnapshot(int driverId) async {
    final response = await _http.get(
      Uri.parse('$fleetBaseUrl/api/fleet/snapshots/$driverId/'),
      headers: await _headers(),
    );
    _throwForStatus(response);
    return DriverSnapshot.fromJson(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  /// ML-chosen offers for the whole fleet from the DriverOS ML engine
  /// (GET /api/ml/fleet-offers/). Empty when no simulation exists yet.
  Future<List<MlFleetOffer>> fetchMlFleetOffers() async {
    final response = await _http.get(
      Uri.parse('$fleetBaseUrl/api/ml/fleet-offers/'),
      headers: await _headers(),
    );
    _throwForStatus(response);
    final decoded = jsonDecode(utf8.decode(response.bodyBytes))
        as Map<String, dynamic>;
    return ((decoded['offers'] as List<dynamic>?) ?? const [])
        .map((e) => MlFleetOffer.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// The complete ML/LLM action trail for one driver
  /// (GET /api/ml/driver-audit/?driver_id=...).
  Future<DriverAudit> fetchDriverAudit(int driverId) async {
    final response = await _http.get(
      Uri.parse('$fleetBaseUrl/api/ml/driver-audit/?driver_id=$driverId'),
      headers: await _headers(),
    );
    _throwForStatus(response);
    return DriverAudit.fromJson(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  void close() => _http.close();
}
