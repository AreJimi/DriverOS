/// The single live link of the superapp preview.
///
/// Everything else in this app is a visual preview; this class performs
/// the real superapp → DriverOS handoff:
///
/// 1. Sign in to the DriverOS backend as the demo driver (the real
///    Snapp superapp already holds this session — here we take the
///    documented demo credentials).
/// 2. Request a single-use handoff token
///    (``POST /api/v1/auth/superapp/handoff/``).
/// 3. Launch the DriverOS driver app with ``driveros://superapp?token=…``.
///
/// If the handoff backend is unreachable, the link still opens the
/// driver app through the bare ``driveros://superapp`` deep link, so
/// the demo never dead-ends: the driver simply signs in once there.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart' as launcher;

/// Base URL of the DriverOS backend; override with
/// ``--dart-define=SUPERAPP_API_URL=...``.
const String kSuperappApiUrl = String.fromEnvironment(
  'SUPERAPP_API_URL',
  defaultValue: 'http://localhost:8000/api/v1',
);

/// Demo driver used when the preview superapp has no stored session.
/// Override with ``--dart-define=SUPERAPP_DEMO_USERNAME=...`` and
/// ``--dart-define=SUPERAPP_DEMO_PASSWORD=...``.
const String kSuperappDemoUsername = String.fromEnvironment(
  'SUPERAPP_DEMO_USERNAME',
  defaultValue: 'dev_driver',
);
const String kSuperappDemoPassword = String.fromEnvironment(
  'SUPERAPP_DEMO_PASSWORD',
  defaultValue: 'a',
);

/// Custom-scheme deep link the DriverOS app registers.
const String kDriverOsDeepLink = 'driveros://superapp';

/// Launches an external URI; injectable so widget tests can observe
/// the link without a platform plugin.
typedef LaunchUrl = Future<bool> Function(Uri uri);

/// How the DriverOS link resolved.
enum DriverOsLaunch {
  /// The single-use handoff link was minted and the app was launched.
  handoff,

  /// The backend was unavailable; the app was opened with the bare
  /// ``driveros://superapp`` link instead.
  fallback,

  /// The driver app could not be launched at all.
  failed,
}

/// Requests the handoff link and opens the DriverOS app.
class DriverOsLink {
  DriverOsLink({http.Client? httpClient, LaunchUrl? launch})
    : _http = httpClient ?? http.Client(),
      _ownsClient = httpClient == null,
      _launch = launch ?? _launchExternally;

  final http.Client _http;
  final bool _ownsClient;
  final LaunchUrl _launch;

  static const Duration _requestTimeout = Duration(seconds: 4);

  /// Platform launcher used in production builds.
  static Future<bool> _launchExternally(Uri uri) =>
      launcher.launchUrl(uri, mode: launcher.LaunchMode.externalApplication);

  /// Runs the handoff and opens the driver app.
  Future<DriverOsLaunch> open() async {
    try {
      final sessionToken = await _signIn();
      final deepLink = await _requestHandoff(sessionToken);
      final uri = Uri.tryParse(deepLink);
      if (uri != null && uri.scheme == 'driveros' && await _tryLaunch(uri)) {
        return DriverOsLaunch.handoff;
      }
    } on Object {
      // Any handoff failure — rejected sign-in, timeout, no network,
      // a malformed link — falls through to the bare link: the app
      // still opens, and the driver signs in there.
    }
    if (await _tryLaunch(Uri.parse(kDriverOsDeepLink))) {
      return DriverOsLaunch.fallback;
    }
    return DriverOsLaunch.failed;
  }

  /// Releases the HTTP client when this instance created it.
  void close() {
    if (_ownsClient) _http.close();
  }

  Future<String> _signIn() async {
    final response = await _http
        .post(
          Uri.parse('$kSuperappApiUrl/auth/login/'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'username': kSuperappDemoUsername,
            'password': kSuperappDemoPassword,
          }),
        )
        .timeout(_requestTimeout);
    if (response.statusCode != 200) {
      throw const _HandoffUnavailable('The handoff server rejected sign-in.');
    }
    final token = _jsonBody(response)['token'];
    if (token is! String || token.isEmpty) {
      throw const _HandoffUnavailable('No session token in the response.');
    }
    return token;
  }

  Future<String> _requestHandoff(String sessionToken) async {
    final response = await _http
        .post(
          Uri.parse('$kSuperappApiUrl/auth/superapp/handoff/'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Token $sessionToken',
          },
        )
        .timeout(_requestTimeout);
    if (response.statusCode != 201) {
      throw const _HandoffUnavailable('The handoff request failed.');
    }
    final deepLink = _jsonBody(response)['deep_link'];
    if (deepLink is! String || deepLink.isEmpty) {
      throw const _HandoffUnavailable('No deep link in the response.');
    }
    return deepLink;
  }

  Future<bool> _tryLaunch(Uri uri) async {
    try {
      return await _launch(uri);
    } on Object {
      return false;
    }
  }

  /// Decodes a JSON object body, tolerating empty or non-JSON
  /// responses (an HTML error page must not crash the link).
  Map<String, dynamic> _jsonBody(http.Response response) {
    if (response.body.isEmpty) return const {};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }
}

/// Raised when the handoff backend cannot mint a token.
class _HandoffUnavailable implements Exception {
  final String message;
  const _HandoffUnavailable(this.message);
}
