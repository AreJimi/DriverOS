/// Snapp superapp — mini demo shell.
///
/// Demonstrates the superapp capability: the superapp holds an
/// authenticated session for a driver, requests a single-use handoff
/// token from the DriverOS backend, and deep-links into the DriverOS
/// driver app (``driveros://superapp?token=...``). The DriverOS app
/// exchanges the token for its own session, so the driver never
/// re-enters credentials.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Base URL of the DriverOS backend; override with
/// ``--dart-define=SUPERAPP_API_URL=...``.
const String kDefaultApiUrl = String.fromEnvironment(
  'SUPERAPP_API_URL',
  defaultValue: 'http://localhost:8000/api/v1',
);

void main() {
  runApp(const SuperappApp());
}

class SuperappApp extends StatelessWidget {
  final http.Client? httpClient;

  const SuperappApp({super.key, this.httpClient});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Snapp Superapp',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00A76F)),
        useMaterial3: true,
      ),
      home: SuperappHome(httpClient: httpClient),
    );
  }
}

/// Result of the handoff request.
enum HandoffState { idle, requesting, launching, error }

class SuperappHome extends StatefulWidget {
  final http.Client? httpClient;

  /// Launches the DriverOS deep link; injectable for tests.
  final Future<bool> Function(Uri uri)? launch;

  const SuperappHome({super.key, this.httpClient, this.launch});

  @override
  State<SuperappHome> createState() => _SuperappHomeState();
}

class _SuperappHomeState extends State<SuperappHome> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  late final http.Client _http;
  HandoffState _state = HandoffState.idle;
  String? _error;
  String? _lastDeepLink;

  /// Platform launch used in production builds.
  Future<bool> _defaultLaunch(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  void initState() {
    super.initState();
    _http = widget.httpClient ?? http.Client();
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Full superapp → DriverOS handoff flow:
  ///
  /// 1. Sign in to the backend as the driver (in production the
  ///    superapp already holds this session).
  /// 2. Request a single-use handoff token
  ///    (POST /api/v1/auth/superapp/handoff/).
  /// 3. Launch the DriverOS app with the deep link. The DriverOS app
  ///    exchanges the token for its own session.
  Future<void> _openDriverOs() async {
    setState(() {
      _state = HandoffState.requesting;
      _error = null;
    });

    try {
      // 1. Authenticate (demo shortcut for the superapp session).
      final loginResponse = await _http.post(
        Uri.parse('$kDefaultApiUrl/auth/login/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': _username.text.trim(),
          'password': _password.text,
        }),
      );
      if (loginResponse.statusCode != 200) {
        throw Exception(_errorDetail(loginResponse, 'Sign-in failed.'));
      }
      final token = _jsonBody(loginResponse)['token'] as String;

      // 2. Request the handoff token with the superapp session.
      final handoffResponse = await _http.post(
        Uri.parse('$kDefaultApiUrl/auth/superapp/handoff/'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Token $token',
        },
      );
      if (handoffResponse.statusCode != 201) {
        throw Exception(_errorDetail(handoffResponse, 'Handoff request failed.'));
      }
      final deepLink = _jsonBody(handoffResponse)['deep_link'] as String;

      // 3. Launch the DriverOS app.
      setState(() {
        _state = HandoffState.launching;
        _lastDeepLink = deepLink;
      });
      final launched = await (widget.launch ?? _defaultLaunch)(
        Uri.parse(deepLink),
      );
      if (!mounted) return;
      if (launched) {
        setState(() => _state = HandoffState.idle);
      } else {
        setState(() {
          _state = HandoffState.error;
          _error = 'Could not open the DriverOS app. Is it installed?';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = HandoffState.error;
        _error = e.toString();
      });
    }
  }

  /// Decode a JSON object body, tolerating empty or non-JSON responses.
  Map<String, dynamic> _jsonBody(http.Response response) {
    if (response.body.isEmpty) return const {};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }

  /// The backend's `detail` when it is a usable string, otherwise a
  /// caller-supplied fallback. Never surfaces a raw HTML error page.
  String _errorDetail(http.Response response, String fallback) {
    final detail = _jsonBody(response)['detail'];
    if (detail is String && detail.trim().isNotEmpty) return detail.trim();
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy =
        _state == HandoffState.requesting || _state == HandoffState.launching;

    return Scaffold(
      appBar: AppBar(title: const Text('Snapp Superapp')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.local_shipping_outlined,
                    size: 48, color: theme.colorScheme.primary),
                const SizedBox(height: 12),
                Text(
                  'Open DriverOS',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'Sign in once; the driver app opens without asking for '
                  'credentials again.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _username,
                  decoration: const InputDecoration(
                    labelText: 'Driver username',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const Key('open-driveros'),
                  onPressed: busy ? null : _openDriverOs,
                  icon: busy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.open_in_new),
                  label: Text(
                    _state == HandoffState.launching
                        ? 'Opening DriverOS…'
                        : 'Open DriverOS',
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_lastDeepLink != null) ...[
                  const SizedBox(height: 16),
                  Text('Deep link used:', style: theme.textTheme.labelMedium),
                  SelectableText(
                    _lastDeepLink!,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

