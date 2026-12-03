/// Snapp Driver (DriverOS) — primary screens.
///
/// Screens: Home (daily overview), Earnings, Incentives, Growth
/// (personalized actions), Profile, plus Login and the superapp
/// handoff screen. All data comes from the backend; the client never
/// computes authoritative business rules.
///
/// The UI mirrors the real ``cab.snapp.driver`` app: Persian,
/// right-to-left, white surfaces with the Snapp green/indigo palette.
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'app_router.dart';
import 'app_scope.dart';
import 'models.dart';
import 'theme.dart';
import 'ui_state.dart';

const _faDigitMap = {
  '0': '۰', '1': '۱', '2': '۲', '3': '۳', '4': '۴',
  '5': '۵', '6': '۶', '7': '۷', '8': '۸', '9': '۹',
};

/// Latin digits → Persian digits for on-screen numbers.
String faNum(num value) => value.toString().replaceAllMapped(
      RegExp('[0-9]'),
      (m) => _faDigitMap[m.group(0)] ?? m.group(0)!,
    );

/// Formats an integer with thousands separators and Persian digits.
String faGroup(int value) => faNum(NumberFormat.decimalPattern().format(value));

/// Formats an IRR amount (string coming from the API) as «X ریال».
String? faMoney(String? raw, {int? decimalDigits}) {
  if (raw == null) return null;
  final value = double.tryParse(raw);
  if (value == null) return null;
  final grouped = NumberFormat.decimalPattern()
      .format(value.round());
  return '${faNum(grouped)} ریال';
}

/// Persian date like «۱۴۰۴/۰۹/۱۲»-style grouping of the Gregorian date
/// (digit-localized; no Jalali conversion dependency).
String faDate(DateTime date) =>
    faNum('${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}');


/// App shell with bottom navigation across the five primary screens.
///
/// [initialTab] and [showChrome] support superapp deep links that
/// target a specific section (e.g. driveros://offers).
class DriverOsHomeShell extends StatefulWidget {
  final int initialTab;
  final bool showChrome;

  const DriverOsHomeShell({
    super.key,
    this.initialTab = 0,
    this.showChrome = true,
  });

  @override
  State<DriverOsHomeShell> createState() => _DriverOsHomeShellState();
}

class _DriverOsHomeShellState extends State<DriverOsHomeShell> {
  late int _index;
  ApiClient? _api;

  @override
  void initState() {
    super.initState();
    _index = widget.initialTab.clamp(0, 4);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The scope must be resolved here, not in initState:
    // dependOnInheritedWidgetOfExactType is not allowed before
    // didChangeDependencies runs, and doing so threw on every entry to
    // the home shell (i.e. right after a successful sign-in).
    _api = DriverOsScope.apiOf(context);
  }

  @override
  Widget build(BuildContext context) {
    final api = _api;
    if (api == null) return const SizedBox.shrink();
    final screens = [
      DailyOverviewScreen(api: api),
      EarningsScreen(api: api),
      IncentivesScreen(api: api),
      GrowthScreen(api: api),
      ProfileScreen(api: api),
    ];
    const titles = ['خانه', 'درآمد', 'طرح تشویقی', 'رشد', 'پروفایل'];
    return Scaffold(
      appBar: widget.showChrome
          ? AppBar(
              title: Text(titles[_index.clamp(0, titles.length - 1)]),
              actions: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      'اسنپ راننده',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: SnappColors.green,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ),
              ],
            )
          : null,
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: widget.showChrome
          ? NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'خانه'),
          NavigationDestination(icon: Icon(Icons.payments_outlined), selectedIcon: Icon(Icons.payments), label: 'درآمد'),
          NavigationDestination(icon: Icon(Icons.card_giftcard_outlined), selectedIcon: Icon(Icons.card_giftcard), label: 'طرح تشویقی'),
          NavigationDestination(icon: Icon(Icons.trending_up_outlined), selectedIcon: Icon(Icons.trending_up), label: 'رشد'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'پروفایل'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Login
// ---------------------------------------------------------------------------

/// Username/password sign-in. On success the router guard redirects to
/// the home shell automatically via [AuthController] notifications.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await DriverOsScope.authOf(context)
          .login(_username.text.trim(), _password.text);
      // Navigation happens through the router redirect.
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          // Prefer the backend's actionable detail (e.g. "Invalid
          // credentials.", "This account is not linked to a driver
          // profile.") over a generic message.
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = 'ارتباط برقرار نشد. اتصال اینترنت را بررسی و دوباره تلاش کنید.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('ورود راننده')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.local_taxi,
                      size: 56, color: SnappColors.green),
                  const SizedBox(height: 12),
                  Text(
                    'ورود به حساب راننده',
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _username,
                    autofillHints: const [AutofillHints.username],
                    decoration: const InputDecoration(
                      labelText: 'نام کاربری',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'نام کاربری را وارد کنید.' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(
                      labelText: 'رمز عبور',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) =>
                        (v == null || v.isEmpty) ? 'رمز عبور را وارد کنید.' : null,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('ورود'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Superapp handoff
// ---------------------------------------------------------------------------

/// Exchanges a superapp handoff token for a driver session.
///
/// Opened via driveros://superapp?token=... (or an https App Link).
/// The token is single-use and short-lived; on success the router
/// guard redirects into the app, on failure the driver is told to
/// start again from the superapp.
class SuperappHandoffScreen extends StatefulWidget {
  final String handoffToken;
  const SuperappHandoffScreen({super.key, required this.handoffToken});

  @override
  State<SuperappHandoffScreen> createState() => _SuperappHandoffScreenState();
}

class _SuperappHandoffScreenState extends State<SuperappHandoffScreen> {
  bool _working = true;
  String? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // dependOnInheritedWidgetOfExactType is not allowed before initState
    // completes — calling DriverOsScope.authOf(context) from initState
    // throws and crashes the whole handoff flow. Resolve the scope here
    // instead (same pattern as _DriverOsHomeShellState), exactly once.
    if (!_started) {
      _started = true;
      _exchange();
    }
  }

  Future<void> _exchange() async {
    if (widget.handoffToken.isEmpty) {
      setState(() {
        _working = false;
        _error = 'No handoff token was provided by the superapp.';
      });
      return;
    }
    final ok = await DriverOsScope.authOf(context)
        .exchangeHandoffToken(widget.handoffToken);
    if (mounted) {
      setState(() {
        _working = false;
        if (!ok) {
          _error =
              'This link is no longer valid. Please start again from the superapp.';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _working
              ? const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('Signing you in from the superapp…'),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.link_off_outlined,
                        size: 40, color: Theme.of(context).colorScheme.error),
                    const SizedBox(height: 12),
                    Text(
                      _error ?? 'Something went wrong. Please try again.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Staff: driver inspection picker
// ---------------------------------------------------------------------------

/// Staff-only screen: pick the driver to inspect.
///
/// Staff sessions cannot load driver-facing data until a driver is
/// named (`?driver_ref=...` on every request — enforced by the
/// backend). Selecting a driver notifies [AuthController]; the router
/// guard then lets the staff member into the app.
class StaffDriverPickerScreen extends StatefulWidget {
  const StaffDriverPickerScreen({super.key});

  @override
  State<StaffDriverPickerScreen> createState() =>
      _StaffDriverPickerScreenState();
}

class _StaffDriverPickerScreenState extends State<StaffDriverPickerScreen> {
  String _query = '';
  Future<List<StaffDriver>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The scope can only be resolved after initState completes; fetch
    // exactly once here (same pattern as _DriverOsHomeShellState).
    _future ??= DriverOsScope.apiOf(context).fetchStaffDrivers();
  }

  void _reload() {
    setState(() {
      _future = DriverOsScope.apiOf(context).fetchStaffDrivers();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Select a driver to inspect')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: const InputDecoration(
                labelText: 'Search by reference or city',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<StaffDriver>>(
              future: _future,
              builder: (context, snapshot) {
                final state = snapshot.connectionState != ConnectionState.done
                    ? LoadState.loading
                    : snapshot.hasError
                        ? LoadState.error
                        : (snapshot.data?.isEmpty ?? true)
                            ? LoadState.empty
                            : LoadState.ready;
                return StateView(
                  state: state,
                  emptyLabel: 'No drivers found.',
                  errorLabel: messageForError(snapshot.error ??
                      const ApiException(ApiErrorKind.unknown, '')),
                  onRetry: _reload,
                  content: _DriverList(
                    drivers: snapshot.data ?? const [],
                    query: _query,
                    onSelect: (ref) {
                      DriverOsScope.authOf(context).setInspectedDriver(ref);
                      context.go(Routes.home);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverList extends StatelessWidget {
  final List<StaffDriver> drivers;
  final String query;
  final ValueChanged<String> onSelect;

  const _DriverList({
    required this.drivers,
    required this.query,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final q = query.toLowerCase();
    final filtered = drivers
        .where((d) =>
            q.isEmpty ||
            d.driverRef.toLowerCase().contains(q) ||
            d.city.toLowerCase().contains(q))
        .toList();
    if (filtered.isEmpty) {
      return Center(
        child: Text(
          'No driver matches "$query".',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final driver in filtered)
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_search_outlined),
              title: Text(driver.driverRef),
              subtitle: Text(
                '${driver.city} · ${driver.accountStatus} · '
                '${driver.activityStatus}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onSelect(driver.driverRef),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Home / daily overview
// ---------------------------------------------------------------------------

class DailyOverviewScreen extends StatefulWidget {
  final ApiClient api;
  const DailyOverviewScreen({super.key, required this.api});

  @override
  State<DailyOverviewScreen> createState() => _DailyOverviewScreenState();
}

class _DailyOverviewScreenState extends State<DailyOverviewScreen> {
  late Future<_HomeData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_HomeData> _load() async {
    final results = await Future.wait([
      widget.api.fetchProfile(),
      widget.api.fetchActivitySummary(),
      widget.api.fetchChurnStatus(),
      widget.api.fetchRecommendations(),
    ]);
    return _HomeData(
      profile: results[0] as DriverProfile,
      activity: results[1] as ActivitySummary,
      churn: results[2] as ChurnStatus,
      recommendations: results[3] as List<Recommendation>,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_HomeData>(
      future: _future,
      builder: (context, snapshot) {
        final state = snapshot.connectionState != ConnectionState.done
            ? LoadState.loading
            : snapshot.hasError
                ? LoadState.error
                : LoadState.ready;
        return StateView(
          state: state,
          errorLabel: messageForError(
              snapshot.error ?? const ApiException(ApiErrorKind.unknown, '')),
          onRetry: () => setState(() => _future = _load()),
          content: snapshot.hasData ? _HomeBody(data: snapshot.data!) : null,
        );
      },
    );
  }
}

class _HomeData {
  final DriverProfile profile;
  final ActivitySummary activity;
  final ChurnStatus churn;
  final List<Recommendation> recommendations;
  const _HomeData({
    required this.profile,
    required this.activity,
    required this.churn,
    required this.recommendations,
  });
}

class _HomeBody extends StatelessWidget {
  final _HomeData data;
  const _HomeBody({required this.data});

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'صبح بخیر';
    if (hour < 18) return 'وقت بخیر';
    return 'شب بخیر';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dailyActions = data.recommendations
        .where((r) => r.recommendationType == 'daily_action')
        .take(3)
        .toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('$_greeting، راننده', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text(
          'کد راننده: ${data.profile.driverRef} · ${data.profile.city}',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        if (data.activity.hasMissingComponents) ...[
          const StaleDataBanner(),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('فعالیت ۳۰ روز اخیر', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      faNum(data.activity.completedTrips),
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(color: SnappColors.green),
                    ),
                    const SizedBox(width: 6),
                    Text('سفر تکمیل‌شده', style: theme.textTheme.bodyMedium),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${faNum(data.activity.activeDays)} روز فعال · '
                  '${faNum((data.activity.onlineMinutes ?? 0) ~/ 60)} ساعت روشن‌بودن',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  data.activity.daysSinceLastTrip != null
                      ? 'آخرین سفر: ${faNum(data.activity.daysSinceLastTrip!)} روز پیش'
                      : 'هنوز سفری ثبت نشده است',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('اقدامات امروز', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (dailyActions.isEmpty)
          Text(
            'در حال حاضر پیشنهادی نداریم. فردا دوباره سر بزنید.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          )
        else
          ...dailyActions.map(
            (r) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                leading: CircleAvatar(
                  radius: 17,
                  backgroundColor: SnappColors.greenSoft,
                  child: const Icon(Icons.task_alt,
                      size: 18, color: SnappColors.green),
                ),
                title: Text(r.action),
                subtitle: r.expectedBenefit.isEmpty
                    ? null
                    : Text(r.expectedBenefit),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Activity and earnings
// ---------------------------------------------------------------------------

class EarningsScreen extends StatefulWidget {
  final ApiClient api;
  const EarningsScreen({super.key, required this.api});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  late Future<EarningsSummary> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchEarningsSummary();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<EarningsSummary>(
      future: _future,
      builder: (context, snapshot) {
        final state = snapshot.connectionState != ConnectionState.done
            ? LoadState.loading
            : snapshot.hasError
                ? LoadState.error
                : LoadState.ready;
        return StateView(
          state: state,
          errorLabel: messageForError(
              snapshot.error ?? const ApiException(ApiErrorKind.unknown, '')),
          onRetry: () => setState(() => _future = widget.api.fetchEarningsSummary()),
          content:
              snapshot.hasData ? _EarningsBody(summary: snapshot.data!) : null,
        );
      },
    );
  }
}

class _EarningsBody extends StatelessWidget {
  final EarningsSummary summary;
  const _EarningsBody({required this.summary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency =
        NumberFormat.simpleCurrency(name: summary.currency, decimalDigits: 0);

    String? fmt(String? v) => v == null ? null : currency.format(double.parse(v));

    final rows = <(String, String?, bool)>[
      ('Gross fares', fmt(summary.grossFares), false),
      ('Commissions', fmt(summary.commissions), false),
      ('Other deductions', fmt(summary.otherDeductions), false),
      ('Bonuses', fmt(summary.bonuses), false),
      ('Fuel cost (estimated)', fmt(summary.fuelCost), true),
      ('Maintenance (estimated)', fmt(summary.maintenanceCost), true),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (summary.hasMissingComponents) ...[
          const StaleDataBanner(
              message: 'Some earnings components were not reported for this period.'),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Estimated net earnings', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  summary.estimatedDriverNet != null
                      ? currency.format(double.parse(summary.estimatedDriverNet!))
                      : 'Not available',
                  style: theme.textTheme.headlineMedium,
                ),
                Text(
                  '${summary.isEstimated ? 'Estimated' : 'Actual'} · '
                  '${DateFormat.yMd().format(summary.periodStart)} – ${DateFormat.yMd().format(summary.periodEnd)} · ${summary.currency}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              for (final (label, value, isEstimate) in rows)
                ListTile(
                  title: Text(label),
                  trailing: Text(
                    value ?? 'Not reported',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: value == null ? theme.colorScheme.onSurfaceVariant : null,
                    ),
                  ),
                  subtitle: isEstimate && value != null
                      ? const Text('Estimated, not a verified expense')
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Incentives
// ---------------------------------------------------------------------------

class IncentivesScreen extends StatefulWidget {
  final ApiClient api;
  const IncentivesScreen({super.key, required this.api});

  @override
  State<IncentivesScreen> createState() => _IncentivesScreenState();
}

class _IncentivesScreenState extends State<IncentivesScreen> {
  late Future<List<DriverOffer>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchOffers();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<DriverOffer>>(
      future: _future,
      builder: (context, snapshot) {
        final state = snapshot.connectionState != ConnectionState.done
            ? LoadState.loading
            : snapshot.hasError
                ? LoadState.error
                : snapshot.data?.isEmpty ?? true
                    ? LoadState.empty
                    : LoadState.ready;
        return StateView(
          state: state,
          emptyLabel: 'No offers right now. New offers will appear here.',
          errorLabel: messageForError(
              snapshot.error ?? const ApiException(ApiErrorKind.unknown, '')),
          onRetry: () => setState(() => _future = widget.api.fetchOffers()),
          content: snapshot.hasData
              ? _OffersBody(
                  offers: snapshot.data!,
                  api: widget.api,
                  // Staff sessions are read-only: the backend rejects
                  // offer-view events reported by anyone but the driver.
                  reportViews: !DriverOsScope.isStaffOf(context),
                )
              : null,
        );
      },
    );
  }
}

class _OffersBody extends StatefulWidget {
  final List<DriverOffer> offers;
  final ApiClient api;

  /// Whether offer-view events should be reported. Staff sessions are
  /// read-only: only the driver can report viewing an offer.
  final bool reportViews;
  const _OffersBody({
    required this.offers,
    required this.api,
    this.reportViews = true,
  });

  @override
  State<_OffersBody> createState() => _OffersBodyState();
}

class _OffersBodyState extends State<_OffersBody> {
  @override
  void initState() {
    super.initState();
    // Report the offers as viewed (dedup keys prevent duplicates).
    if (!widget.reportViews) return;
    for (final offer in widget.offers) {
      if (offer.status == 'created' || offer.status == 'sent') {
        widget.api
            .reportOfferViewed(offer.id, 'view-${offer.id}')
            .catchError((_) {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final offer in widget.offers)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(offer.incentive.title,
                            style: theme.textTheme.titleMedium),
                      ),
                      _StatusChip(status: offer.status),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(offer.incentive.description),
                  const SizedBox(height: 8),
                  Text(
                    'Target: ${offer.incentive.targetValue} ${offer.incentive.targetMetric.replaceAll('_', ' ')} '
                    'within ${offer.incentive.measurementWindowDays} days · '
                    'Deadline: ${DateFormat.yMd().format(offer.incentive.deadlineAt)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _lifecycleText(offer),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _lifecycleText(DriverOffer offer) {
    switch (offer.status) {
      case 'created':
      case 'sent':
        return 'Waiting for you to take a look.';
      case 'viewed':
        return 'Offer viewed — see the app for progress.';
      case 'accepted':
        return 'Accepted — working toward the target.';
      case 'completed':
        return 'Target completed! Payout is being processed.';
      case 'missed':
        return 'The deadline passed before the target was reached.';
      case 'expired':
        return 'This offer has expired.';
      case 'paid':
        return 'Paid. Thank you!';
      default:
        return 'Status: ${offer.status}';
    }
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.replaceAll('_', ' '),
        style: theme.textTheme.labelSmall,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 5. Personalized growth actions
// ---------------------------------------------------------------------------

class GrowthScreen extends StatefulWidget {
  final ApiClient api;
  const GrowthScreen({super.key, required this.api});

  @override
  State<GrowthScreen> createState() => _GrowthScreenState();
}

class _GrowthScreenState extends State<GrowthScreen> {
  late Future<List<Recommendation>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchRecommendations();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Recommendation>>(
      future: _future,
      builder: (context, snapshot) {
        final state = snapshot.connectionState != ConnectionState.done
            ? LoadState.loading
            : snapshot.hasError
                ? LoadState.error
                : snapshot.data?.isEmpty ?? true
                    ? LoadState.empty
                    : LoadState.ready;
        return StateView(
          state: state,
          emptyLabel: 'No suggestions right now. You are all set.',
          errorLabel: messageForError(
              snapshot.error ?? const ApiException(ApiErrorKind.unknown, '')),
          onRetry: () => setState(() => _future = widget.api.fetchRecommendations()),
          content: snapshot.hasData
              ? _GrowthBody(
                  recommendations: snapshot.data!,
                  api: widget.api,
                  // Staff sessions are read-only: only the driver can
                  // submit recommendation feedback.
                  readOnly: DriverOsScope.isStaffOf(context),
                  onChanged: () {
                    setState(() {
                      _future = widget.api.fetchRecommendations();
                    });
                  },
                )
              : null,
        );
      },
    );
  }
}

class _GrowthBody extends StatelessWidget {
  final List<Recommendation> recommendations;
  final ApiClient api;
  final VoidCallback onChanged;

  /// Staff sessions are read-only: only the driver can submit feedback.
  final bool readOnly;

  const _GrowthBody({
    required this.recommendations,
    required this.api,
    required this.onChanged,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final rec in recommendations)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rec.action, style: Theme.of(context).textTheme.titleMedium),
                  if (rec.expectedBenefit.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(rec.expectedBenefit,
                        style: Theme.of(context).textTheme.bodyMedium),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Why: based on your recent activity. Suggestions are not guaranteed outcomes.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  if (!readOnly)
                    Row(
                      children: [
                        TextButton(
                          onPressed: () async {
                            try {
                              await api.submitFeedback(rec.id, false);
                              onChanged();
                            } on ApiException {
                              // Keep the card; a retry can happen later.
                            }
                          },
                          child: const Text('Not for me'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Driver profile
// ---------------------------------------------------------------------------

class ProfileScreen extends StatefulWidget {
  final ApiClient api;
  const ProfileScreen({super.key, required this.api});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late Future<DriverProfile> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchProfile();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DriverProfile>(
      future: _future,
      builder: (context, snapshot) {
        final state = snapshot.connectionState != ConnectionState.done
            ? LoadState.loading
            : snapshot.hasError
                ? LoadState.error
                : LoadState.ready;
        if (state == LoadState.error) {
          // Escape hatch: the sign-out control normally lives on the
          // profile card, which only renders on success. If the session
          // cannot load anything (e.g. a staff token persisted by an
          // older build), the driver still needs a way to sign out.
          return Column(
            children: [
              Expanded(
                child: StateView(
                  state: state,
                  errorLabel: messageForError(snapshot.error ??
                      const ApiException(ApiErrorKind.unknown, '')),
                  onRetry: () =>
                      setState(() => _future = widget.api.fetchProfile()),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Card(
                  child: ListTile(
                    leading: const Icon(Icons.logout_outlined),
                    title: const Text('Sign out'),
                    subtitle: const Text('Ends your session on this device.'),
                    onTap: () => _confirmSignOut(context),
                  ),
                ),
              ),
            ],
          );
        }
        return StateView(
          state: state,
          errorLabel: messageForError(
              snapshot.error ?? const ApiException(ApiErrorKind.unknown, '')),
          onRetry: () => setState(() => _future = widget.api.fetchProfile()),
          content: snapshot.hasData ? _ProfileBody(profile: snapshot.data!) : null,
        );
      },
    );
  }
}

/// Confirms, then performs sign-out. Shared by the profile card and the
/// profile screen's error state.
Future<void> _confirmSignOut(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Sign out?'),
      content:
          const Text('You will need to sign in again to see your data.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Sign out'),
        ),
      ],
    ),
  );
  if (confirmed == true && context.mounted) {
    await DriverOsScope.authOf(context).logout();
  }
}

class _ProfileBody extends StatelessWidget {
  final DriverProfile profile;
  const _ProfileBody({required this.profile});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = DriverOsScope.authOf(context);
    final isStaff = auth.isStaff;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (isStaff) ...[
          Card(
            child: ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text('Staff inspection session'),
              subtitle: Text(
                'Inspecting driver ${auth.driverRef ?? '—'}. '
                'Data is read-only.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.swap_horiz_outlined),
              title: const Text('Switch inspected driver'),
              subtitle: const Text('Pick a different driver to inspect.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go(Routes.inspect),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Driver ${profile.driverRef}',
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                _row('City', profile.city),
                _row('Account status', profile.accountStatus),
                _row('Activity status', profile.activityStatus),
                if (profile.serviceRegion.isNotEmpty)
                  _row('Service region', profile.serviceRegion),
                _row('Time zone', profile.timeZone),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.logout_outlined),
            title: const Text('Sign out'),
            subtitle: const Text('Ends your session on this device.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _confirmSignOut(context),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Something wrong? Correct your information'),
            subtitle:
                const Text('Contact support to update your profile details.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Support contact will open here.')),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
