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
import 'fleet_query.dart';
import 'models.dart';
import 'staff_query.dart';
import 'theme.dart';
import 'ui_state.dart';

const _faDigitMap = {
  '0': '۰', '1': '۱', '2': '۲', '3': '۳', '4': '۴',
  '5': '۵', '6': '۶', '7': '۷', '8': '۸', '9': '۹',
};

/// Latin digits → Persian digits for on-screen numbers.
String faNum(num value) => faStr(value.toString());

/// Persian-digit conversion for arbitrary strings (codes, dates, …).
String faStr(String value) => value.replaceAllMapped(
      RegExp('[0-9]'),
      (m) => _faDigitMap[m.group(0)] ?? m.group(0)!,
    );

/// Formats an integer with thousands separators and Persian digits.
String faGroup(int value) => faStr(NumberFormat.decimalPattern().format(value));

/// Formats an amount (string coming from the API) with the right unit:
/// «X ریال» for IRR (default) and «X تومان» for the management
/// dataset's Toman-denominated summaries (IRT/TOMAN).
String? faMoney(String? raw, {String currency = 'IRR'}) {
  if (raw == null) return null;
  final value = double.tryParse(raw);
  if (value == null) return null;
  final grouped = NumberFormat.decimalPattern().format(value.round());
  final unit = switch (currency.toUpperCase()) {
    'IRT' || 'TOMAN' => 'تومان',
    _ => 'ریال',
  };
  return '${faStr(grouped)} $unit';
}

/// Persian-digit calendar date like «۲۰۲۶/۱۲/۰۳».
String faDate(DateTime date) => faStr(
    '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}');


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
    _index = widget.initialTab.clamp(0, 5);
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
      AiInsightScreen(api: api),
      ProfileScreen(api: api),
    ];
    const titles = ['خانه', 'درآمد', 'طرح تشویقی', 'رشد', 'هوش مصنوعی', 'پروفایل'];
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
          NavigationDestination(icon: Icon(Icons.auto_awesome_outlined), selectedIcon: Icon(Icons.auto_awesome), label: 'هوش مصنوعی'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'پروفایل'),
        ],
      )
          : null,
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
        _error = 'توکن انتقال از سوپراپ ارسال نشده است.';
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
              'این پیوند دیگر معتبر نیست. لطفاً از سوپراپ دوباره شروع کنید.';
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
                    Text('در حال ورود از طریق سوپراپ…'),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.link_off_outlined,
                        size: 40, color: Theme.of(context).colorScheme.error),
                    const SizedBox(height: 12),
                    Text(
                      _error ?? 'مشکلی پیش آمد. لطفاً دوباره تلاش کنید.',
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

/// Persian labels for account statuses in the staff picker.
const Map<String, String> _staffAccountFa = {
  'pending': 'در انتظار فعال‌سازی',
  'active': 'فعال',
  'suspended': 'معلق',
  'deactivated': 'غیرفعال‌شده',
};

/// Persian labels for activity statuses in the staff picker.
const Map<String, String> _staffActivityFa = {
  'active': 'فعال',
  'declining': 'در حال افت',
  'inactive': 'غیرفعال',
  'churned': 'رکود',
  'reactivated': 'بازگشته',
};

/// Persian labels for data sources in the staff picker.
const Map<String, String> _staffSourceFa = {
  'dataset': 'داده مدیریت',
  'demo': 'دمو',
};

String _staffSortLabel(StaffSortKey k) => switch (k) {
      StaffSortKey.driverRef => 'کد راننده',
      StaffSortKey.city => 'شهر',
      StaffSortKey.accountStatus => 'وضعیت حساب',
      StaffSortKey.activityStatus => 'وضعیت فعالیت',
    };

/// Semantic color for account/activity statuses (red = problem,
/// yellow = watch, green = healthy).
Color _staffStatusColor(String status) => switch (status) {
      'active' || 'reactivated' => SnappColors.green,
      'declining' || 'pending' => const Color(0xFFB98300),
      'churned' || 'suspended' || 'deactivated' => SnappColors.badge,
      _ => Colors.grey,
    };

/// Small colored status dot used on filter chips and list rows.
Widget _staffDot(String status, {double size = 8}) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: _staffStatusColor(status),
        shape: BoxShape.circle,
      ),
    );

/// Dot + text pair used as a chip label.
Widget _dotLabel(Widget dot, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        dot,
        const SizedBox(width: 5),
        Text(text),
      ],
    );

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

  /// Last non-null result of [_future], so the filter/sort buttons can
  /// open their sheets with the full option set.
  List<StaffDriver>? _futureData;

  StaffFilters _filters = StaffFilters.empty;
  StaffSortKey _sortKey = StaffSortKey.driverRef;
  bool _sortAsc = true;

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

  void _removeFilter(String key) {
    setState(() {
      switch (key) {
        case 'city':
          _filters = _filters.copyWith(city: null);
        case 'accountStatus':
          _filters = _filters.copyWith(accountStatus: null);
        case 'activityStatus':
          _filters = _filters.copyWith(activityStatus: null);
        case 'source':
          _filters = _filters.copyWith(source: null);
        case 'onlyWithLogin':
          _filters = _filters.copyWith(onlyWithLogin: false);
        case 'hasIncentive':
          _filters = _filters.copyWith(hasIncentive: false);
        case 'hasGrowth':
          _filters = _filters.copyWith(hasGrowth: false);
      }
    });
  }

  /// Filter sheet: edits a draft, applies on «اعمال».
  Future<void> _openFilters(List<StaffDriver> all) async {
    var draft = _filters;
    final result = await showModalBottomSheet<StaffFilters>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => _StaffFilterSheet(
          all: all,
          draft: draft,
          onChanged: (f) => setSheetState(() => draft = f),
          onReset: () => setSheetState(() => draft = StaffFilters.empty),
          onApply: () => Navigator.of(sheetContext).pop(draft),
        ),
      ),
    );
    if (result != null) setState(() => _filters = result);
  }

  /// Sort sheet: tapping an option applies it and closes.
  void _openSort() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('ترتیب بر اساس',
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      setState(() => _sortAsc = !_sortAsc);
                    },
                    icon: Icon(
                        _sortAsc ? Icons.arrow_upward : Icons.arrow_downward),
                    label: Text(_sortAsc ? 'صعودی' : 'نزولی'),
                  ),
                ],
              ),
            ),
            for (final key in StaffSortKey.values)
              ListTile(
                title: Text(_staffSortLabel(key)),
                trailing: key == _sortKey
                    ? const Icon(Icons.check, color: SnappColors.green)
                    : null,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  setState(() => _sortKey = key);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('انتخاب راننده برای بازرسی')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v.trim()),
                    decoration: const InputDecoration(
                      labelText: 'جستجو بر اساس کد راننده یا شهر',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'فیلترها',
                  onPressed: () {
                    final all = _futureData;
                    if (all != null) _openFilters(all);
                  },
                  icon: Badge(
                    isLabelVisible: _filters.activeCount > 0,
                    label: Text(faNum(_filters.activeCount)),
                    child: const Icon(Icons.filter_list),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  tooltip: 'ترتیب',
                  onPressed: _openSort,
                  icon: const Icon(Icons.sort),
                ),
              ],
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
                        : LoadState.ready;
                final all = snapshot.data;
                if (all != null) _futureData = all;
                return StateView(
                  state: state,
                  emptyLabel: 'راننده‌ای پیدا نشد.',
                  errorLabel: messageForError(snapshot.error ??
                      const ApiException(ApiErrorKind.unknown, '')),
                  onRetry: _reload,
                  content: all != null
                      ? _directoryBody(context, all)
                      : null,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _directoryBody(BuildContext context, List<StaffDriver> all) {
    final theme = Theme.of(context);
    final filtered = applyStaffFilters(all, _query, _filters);
    sortStaffDrivers(filtered, _sortKey, _sortAsc);
    final chips = _activeChips();
    Widget content;
    if (filtered.isEmpty) {
      content = Center(
        child: Text(
          _query.isEmpty || chips.isNotEmpty
              ? 'نتیجه‌ای پیدا نشد.'
              : 'راننده‌ای پیدا نشد.',
          style: theme.textTheme.bodyMedium,
        ),
      );
    } else {
      content = Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '${faNum(filtered.length)} راننده از ${faNum(all.length)}',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ),
          Expanded(
            child: _DriverList(
              drivers: filtered,
              onSelect: (ref) {
                DriverOsScope.authOf(context).setInspectedDriver(ref);
                context.go(Routes.home);
              },
            ),
          ),
        ],
      );
    }
    if (chips.isEmpty) return content;
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: chips),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  List<Widget> _activeChips() {
    final out = <Widget>[];
    void chip(String key, String label, {String? dotStatus}) {
      out.add(InputChip(
        label: dotStatus == null
            ? Text(label)
            : _dotLabel(_staffDot(dotStatus), label),
        visualDensity: VisualDensity.compact,
        onDeleted: () => _removeFilter(key),
      ));
    }

    if (_filters.city != null) chip('city', 'شهر: ${_filters.city!}');
    if (_filters.accountStatus != null) {
      chip('accountStatus',
          'حساب: ${_staffAccountFa[_filters.accountStatus!] ?? _filters.accountStatus!}',
          dotStatus: _filters.accountStatus);
    }
    if (_filters.activityStatus != null) {
      chip('activityStatus',
          'فعالیت: ${_staffActivityFa[_filters.activityStatus!] ?? _filters.activityStatus!}',
          dotStatus: _filters.activityStatus);
    }
    if (_filters.source != null) {
      chip('source',
          'منبع: ${_staffSourceFa[_filters.source!] ?? _filters.source!}');
    }
    if (_filters.onlyWithLogin) chip('onlyWithLogin', 'فقط دارای ورود');
    if (_filters.hasIncentive) chip('hasIncentive', 'طرح تشویقی');
    if (_filters.hasGrowth) chip('hasGrowth', 'برنامه رشد');
    if (out.isEmpty) return out;
    out.insert(
      0,
      InputChip(
        avatar: Icon(
          _sortAsc ? Icons.arrow_upward : Icons.arrow_downward,
          size: 18,
        ),
        label: Text('ترتیب: ${_staffSortLabel(_sortKey)}'),
        visualDensity: VisualDensity.compact,
        onPressed: _openSort,
      ),
    );
    out.add(InputChip(
      label: const Text('پاک کردن همه'),
      visualDensity: VisualDensity.compact,
      onPressed: () => setState(() => _filters = StaffFilters.empty),
    ));
    return out;
  }
}

// ---------------------------------------------------------------------------
// AI insight tab: the ML/LLM layer as its own searchable screen.
//
// Staff sessions read the enriched staff directory (GET
// /api/v1/staff/drivers/, which carries the ml/llm layers); driver
// sessions join GET /api/fleet/snapshots/ with GET
// /api/ml/fleet-offers/. Every row is searchable by driver id, city,
// offer name, churn band (English or Persian), the agent name and the
// Persian UI words «پیشنهاد» / «ایجنت» / «توکن».
// ---------------------------------------------------------------------------

/// Churn band in Persian for display and search.
String _aiBandFa(String? band) => switch (band) {
      'High' => 'ریسک بالا',
      'Medium' => 'ریسک متوسط',
      'Low' => 'ریسک کم',
      _ => '',
    };

/// One searchable row of the AI tab, unified across staff and driver
/// data sources.
class _AiRow {
  final int? driverId; // dataset id; null → select-by-ref (staff path)
  final int? datasetId; // set on staff rows, opens the audit page too
  final String ref;
  final String city;
  final String segment;
  final double? p;
  final String? band;
  final String? offerName;
  final int? offerCost;
  final String? agent;
  final int? tokens;
  final bool simulated;

  const _AiRow({
    this.driverId,
    this.datasetId,
    required this.ref,
    required this.city,
    this.segment = '',
    this.p,
    this.band,
    this.offerName,
    this.offerCost,
    this.agent,
    this.tokens,
    this.simulated = false,
  });

  bool matches(String query, String filter,
      {String? cityF, String? offerF, String? agentF}) {
    if (cityF != null && cityF.isNotEmpty && city != cityF) return false;
    if (offerF != null && offerF.isNotEmpty && offerName != offerF) {
      return false;
    }
    if (agentF != null && agentF.isNotEmpty && agent != agentF) return false;
    final q = query.trim().toLowerCase();
    final hay = [
      ref,
      city,
      segment,
      offerName ?? '',
      band ?? '',
      _aiBandFa(band),
      agent ?? '',
      if (offerName != null) 'پیشنهاد',
      if (offerName != null) 'هوش مصنوعی',
      if (agent != null) 'ایجنت',
      if (tokens != null) 'توکن',
    ].whereType<String>().join(' ').toLowerCase();
    if (q.isNotEmpty && !hay.contains(q)) return false;
    return switch (filter) {
      'ml' => offerName != null,
      'llm' => agent != null,
      'high' => band == 'High',
      _ => true,
    };
  }
}

/// The «هوش مصنوعی» tab: searchable ML/LLM offer data for the fleet.
class AiInsightScreen extends StatefulWidget {
  final ApiClient api;
  const AiInsightScreen({super.key, required this.api});

  @override
  State<AiInsightScreen> createState() => _AiInsightScreenState();
}

class _AiInsightScreenState extends State<AiInsightScreen> {
  String _query = '';
  String _filter = 'all';
  String _cityF = '';
  String _offerF = '';
  String _agentF = '';
  List<String> _cities = const [];
  List<String> _offerNames = const [];
  List<String> _agents = const [];
  Future<List<_AiRow>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load().then((rows) {
      if (mounted) {
        setState(() {
          _cities = {for (final r in rows) if (r.city.isNotEmpty) r.city}.toList()..sort();
          _offerNames = {for (final r in rows) if (r.offerName != null) r.offerName!}.toList()..sort();
          _agents = {for (final r in rows) if (r.agent != null) r.agent!}.toList()..sort();
        });
      }
      return rows;
    });
  }

  Future<List<_AiRow>> _load() {
    final auth = DriverOsScope.authOf(context);
    if (auth.isStaff) {
      // Staff: the directory already carries the ml/llm layers.
      return widget.api.fetchStaffDrivers().then((rows) {
        return [
          for (final d in rows)
            if (d.ml != null || d.llm != null)
              _AiRow(
                datasetId: d.datasetId,
                ref: d.driverRef,
                city: d.city,
                p: d.ml?.p,
                band: d.ml?.band,
                offerName: d.ml?.offerName,
                offerCost: d.ml?.cost,
                agent: d.llm?.agent,
                tokens: d.llm?.totalTokens,
                simulated: d.llm?.simulated ?? false,
              ),
        ];
      });
    }
    // Driver sessions: join the fleet catalog with the ML offers.
    return Future.wait<dynamic>([
      widget.api.fetchFleetSnapshots(),
      widget.api.fetchMlFleetOffers(),
    ]).then((results) {
      final snapshots = results[0] as List<FleetSnapshotSummary>;
      final offers = results[1] as List<MlFleetOffer>;
      final byDriver = {for (final o in offers) o.driverId: o};
      return [
        for (final s in snapshots)
          if (byDriver[s.driverId] case final o?)
            _AiRow(
              driverId: s.driverId,
              ref: '${s.driverId}',
              city: s.city,
              segment: s.segment,
              p: o.p,
              band: o.p >= 0.6
                  ? 'High'
                  : o.p >= 0.35
                      ? 'Medium'
                      : 'Low',
              offerName: o.offerName,
              offerCost: o.cost,
            ),
      ];
    });
  }

  int? _auditIdFor(_AiRow row) => row.driverId ?? row.datasetId;

  void _openRow(BuildContext context, _AiRow row) {
    final id = _auditIdFor(row);
    if (id != null) {
      // Full breakdown on its own page: every ML/LLM action recorded
      // for this driver (simulations + agent decisions + scores).
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => AiDriverDetailScreen(
          api: widget.api,
          driverId: id,
          ref: row.ref,
          city: row.city,
        ),
      ));
      return;
    }
    // No dataset id (demo-seeded rows): staff selects for inspection.
    DriverOsScope.authOf(context).setInspectedDriver(row.ref);
    if (context.mounted) context.go(Routes.home);
  }

  void _openAudit(BuildContext context, _AiRow row) {
    final id = _auditIdFor(row);
    if (id == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AiDriverDetailScreen(
        api: widget.api,
        driverId: id,
        ref: row.ref,
        city: row.city,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: const InputDecoration(
                    labelText: 'جستجو: کد راننده، پیشنهاد، ایجنت، ریسک…',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'بارگذاری دوباره',
                onPressed: () => setState(() => _future = _load()),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (key, label) in [
                  ('all', 'همه'),
                  ('ml', 'دارای پیشنهاد ML'),
                  ('llm', 'ایجنت LLM'),
                  ('high', 'ریسک بالا'),
                ])
                  FilterChip(
                    selected: _filter == key,
                    label: Text(label),
                    onSelected: (_) => setState(() => _filter = key),
                  ),
                _aiDropdown('شهر', _cities, _cityF,
                    (v) => setState(() => _cityF = v ?? '')),
                _aiDropdown('پیشنهاد', _offerNames, _offerF,
                    (v) => setState(() => _offerF = v ?? '')),
                _aiDropdown('ایجنت', _agents, _agentF,
                    (v) => setState(() => _agentF = v ?? '')),
                if (_cityF.isNotEmpty || _offerF.isNotEmpty || _agentF.isNotEmpty)
                  ActionChip(
                    avatar: const Icon(Icons.close, size: 16),
                    label: const Text('حذف فیلترها'),
                    onPressed: () => setState(() {
                      _cityF = '';
                      _offerF = '';
                      _agentF = '';
                    }),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<_AiRow>>(
            future: _future,
            builder: (context, snapshot) {
              final state = snapshot.connectionState != ConnectionState.done
                  ? LoadState.loading
                  : snapshot.hasError
                      ? LoadState.error
                      : LoadState.ready;
              final allRows = snapshot.data ?? const <_AiRow>[];
              final rows = allRows
                  .where((r) => r.matches(
                        _query,
                        _filter,
                        cityF: _cityF,
                        offerF: _offerF,
                        agentF: _agentF,
                      ))
                  .toList();
              return StateView(
                state: state,
                emptyLabel:
                    'داده‌ای پیدا نشد — ابتدا از داشبورد یک شبیه‌سازی اجرا کنید.',
                errorLabel: messageForError(snapshot.error ??
                    const ApiException(ApiErrorKind.unknown, '')),
                onRetry: () => setState(() => _future = _load()),
                content: rows.isEmpty
                    ? Center(
                        child: Text('نتیجه‌ای پیدا نشد.',
                            style: theme.textTheme.bodyMedium))
                    : Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                '${faNum(rows.length)} راننده با داده هوش مصنوعی',
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant),
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: rows.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final row = rows[index];
                                final bandFa = _aiBandFa(row.band);
                                return Card(
                                  child: ListTile(
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(16)),
                                    onTap: () => _openRow(context, row),
                                    onLongPress: () => _openAudit(
                                        context, row),
                                    title: Text(
                                        'راننده ${row.ref}${row.city.isNotEmpty ? ' · ${row.city}' : ''}'),
                                    subtitle: Text(
                                      '${row.offerName != null ? 'پیشنهاد ML: ${row.offerName} · ${faNum((row.p! * 100).round())}٪ · ${faNum(row.offerCost ?? 0)} ت' : 'بدون پیشنهاد در آخرین شبیه‌سازی'}'
                                      '${bandFa.isNotEmpty ? ' · $bandFa' : ''}'
                                      '${row.agent != null ? ' · ایجنت: ${row.agent}${row.tokens != null ? ' · ${faNum(row.tokens!)} توکن' : ''}${row.simulated ? ' (شبیه‌سازی‌شده)' : ''}' : ''}',
                                    ),
                                    trailing: row.offerName != null
                                        ? Chip(
                                            label: const Text('پیشنهاد ML',
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.w700)),
                                            backgroundColor: SnappColors
                                                .green
                                                .withAlpha(26),
                                            visualDensity:
                                                VisualDensity.compact,
                                          )
                                        : null,
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Compact dropdown used by the AI tab's database-driven filters.
Widget _aiDropdown(String label, List<String> options, String value,
    ValueChanged<String?> onChanged) {
  final selected = value.isNotEmpty ? value : null;
  return Container(
    decoration: BoxDecoration(
      border: Border.all(
          color: value.isNotEmpty ? SnappColors.green : Colors.grey.shade400),
      borderRadius: BorderRadius.circular(10),
    ),
    child: SizedBox(
      width: 168,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: selected,
          isDense: true,
          isExpanded: true,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
          hint: Text(label,
              style: const TextStyle(fontSize: 12),
              overflow: TextOverflow.ellipsis),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text('همه',
                  style: const TextStyle(fontSize: 12),
                  overflow: TextOverflow.ellipsis),
            ),
            for (final o in options)
              DropdownMenuItem(
                value: o,
                child: Text(o,
                    style: const TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    ),
  );
}

/// Full breakdown page for one driver: every ML/LLM action recorded —
/// the model score, each campaign simulation that targeted them, and
/// each agent decision with its reasoning, guard verdict and tokens.
class AiDriverDetailScreen extends StatefulWidget {
  final ApiClient api;
  final int driverId;
  final String ref;
  final String city;

  const AiDriverDetailScreen({
    super.key,
    required this.api,
    required this.driverId,
    required this.ref,
    this.city = '',
  });

  @override
  State<AiDriverDetailScreen> createState() => _AiDriverDetailScreenState();
}

class _AiDriverDetailScreenState extends State<AiDriverDetailScreen> {
  Future<DriverAudit>? _audit;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _audit ??= widget.api.fetchDriverAudit(widget.driverId);
  }

  String _stamp(dynamic at) {
    final dt = DateTime.tryParse('$at')?.toLocal();
    if (dt == null) return '—';
    return '${faNum(dt.month)}/${faNum(dt.day)} · '
        '${faNum(dt.hour)}:${faNum(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('جزئیات کامل · راننده ${widget.ref}')),
      body: FutureBuilder<DriverAudit>(
        future: _audit,
        builder: (context, snapshot) {
          final state = snapshot.connectionState != ConnectionState.done
              ? LoadState.loading
              : snapshot.hasError
                  ? LoadState.error
                  : LoadState.ready;
          final audit = snapshot.data;
          return StateView(
            state: state,
            errorLabel: messageForError(snapshot.error ??
                const ApiException(ApiErrorKind.unknown, '')),
            onRetry: () =>
                setState(() => _audit =
                    widget.api.fetchDriverAudit(widget.driverId)),
            content: audit == null ? null : _breakdown(context, theme, audit),
          );
        },
      ),
    );
  }

  Widget _breakdown(BuildContext context, ThemeData theme, DriverAudit a) {
    final p = (a.score?['p'] as num?)?.toDouble();
    final band = a.score?['band'] as String?;
    final factors = (a.score?['factors'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('راننده ${widget.ref}',
                    style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  '${a.driver['city'] ?? widget.city} · ${_aiBandFa(band)}'
                  '${p != null ? ' · احتمال ریزش ${faNum((p * 100).round())}٪' : ''}',
                  style: theme.textTheme.bodyMedium,
                ),
                const Divider(height: 20),
                Text(
                  'مدل: ${a.model?['name'] ?? '—'} نسخه ${faNum((a.model?['version'] as num?)?.toInt() ?? 0)}'
                  '${a.model?['auc'] != null ? ' · AUC ${a.model!['auc']}' : ''}'
                  '${a.model?['threshold'] != null ? ' · آستانه ${a.model!['threshold']}' : ''}',
                  style: theme.textTheme.bodySmall,
                ),
                if (a.driver['rides_last_30'] != null)
                  Text(
                    'سفر ۳۰ روز: ${faNum(a.driver['rides_last_30'])} · '
                    'روز بی‌سفر: ${faNum(a.driver['days_idle'])} · '
                    'درآمد: ${_faToman((a.driver['net_30d'] as num?)?.toInt() ?? 0)}',
                    style: theme.textTheme.bodySmall,
                  ),
                if (factors.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('مهم‌ترین عوامل مدل:',
                      style: theme.textTheme.labelLarge),
                  for (final f in factors.take(3))
                    Text(
                      '• ${f['name']} → ${((f['weight'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('تمام اقدامات (${faNum(a.actions.length)})',
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final action in a.actions) _actionCard(theme, action),
      ],
    );
  }

  Widget _actionCard(ThemeData theme, Map<String, dynamic> a) {
    final isAgent = a['type'] == 'agent';
    final cost = (a['cost'] as num?)?.toInt() ?? 0;
    final value = (a['value'] as num?)?.toInt() ?? 0;
    final roi = (value / (cost == 0 ? 1 : cost)).toStringAsFixed(1);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isAgent
                        ? SnappColors.green.withAlpha(30)
                        : Colors.indigo.withAlpha(30),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    isAgent ? 'ایجنت LLM' : 'شبیه‌سازی کمپین',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isAgent ? SnappColors.green : Colors.indigo,
                    ),
                  ),
                ),
                const Spacer(),
                Text(_stamp(a['at']),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 10),
            Text('پیشنهاد: ${a['offer_name']}',
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _fact('هزینه', '${faNum(cost)} ت'),
                _fact('ارزش', '${faNum(value)} ت'),
                _fact('بازگشت', '${faNum(num.tryParse(roi) ?? 0)}×'),
                _fact('انتخاب توسط',
                    '${a['picked_by']}'.replaceAll('llm:', 'ایجنت ')),
                if (a['p'] != null)
                  _fact('ریزش',
                      '${faNum(((a['p'] as num).toDouble() * 100).round())}٪'),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  a['guard_ok'] == true
                      ? Icons.check_circle
                      : Icons.cancel,
                  size: 15,
                  color: a['guard_ok'] == true
                      ? SnappColors.green
                      : Colors.red,
                ),
                const SizedBox(width: 4),
                Text(
                  a['guard_ok'] == true ? 'گارد نگه‌داشت' : 'گارد رد کرد',
                  style: theme.textTheme.bodySmall,
                ),
                if (a['status'] != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 10),
                    child: Text('وضعیت: ${a['status']}',
                        style: theme.textTheme.bodySmall),
                  ),
              ],
            ),
            if (isAgent) ...[
              const Divider(height: 18),
              Text('ایجنت: ${a['agent']}'
                  '${'$a[\'model\']'.isNotEmpty && a['model'] != null ? ' (${a['model']})' : ''}',
                  style: theme.textTheme.bodySmall),
              if ('$a[\'reasoning\']'.isNotEmpty &&
                  (a['reasoning'] as String?)?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('دلیل: ${a['reasoning']}',
                      style: theme.textTheme.bodySmall),
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  if (a['confidence'] != null)
                    _fact('اطمینان',
                        '${faNum(((a['confidence'] as num).toDouble() * 100).round())}٪'),
                  if (a['total_tokens'] != null)
                    _fact('توکن',
                        '${faNum((a['prompt_tokens'] as num?)?.toInt() ?? 0)} + ${faNum((a['completion_tokens'] as num?)?.toInt() ?? 0)} = ${faNum((a['total_tokens'] as num?)?.toInt() ?? 0)}'),
                  if (a['latency_ms'] != null)
                    _fact('زمان',
                        '${faNum(num.tryParse((((a['latency_ms'] as num?)?.toInt() ?? 0) / 1000).toStringAsFixed(1)) ?? 0)} ثانیه'),
                  if (a['simulated'] == true) _fact('حالت', 'شبیه‌سازی‌شده'),
                ],
              ),
            ],
            if (!isAgent && a['label'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('کارزار: ${a['label']}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _fact(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 10, color: Colors.grey)),
        Text(value,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _DriverList extends StatelessWidget {
  final List<StaffDriver> drivers;
  final ValueChanged<String> onSelect;

  const _DriverList({
    required this.drivers,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (drivers.isEmpty) {
      return Center(
        child: Text(
          'راننده‌ای مطابق جست‌وجو پیدا نشد.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final driver in drivers)
          Card(
            child: ListTile(
              leading: _staffDot(driver.activityStatus, size: 12),
              title: Text(driver.driverRef),
              subtitle: Text(
                '${driver.city} · '
                '${_staffAccountFa[driver.accountStatus] ?? driver.accountStatus} · '
                '${_staffActivityFa[driver.activityStatus] ?? driver.activityStatus}'
                '${driver.netEarnings30d != null ? ' · درآمد: ${_faToman(driver.netEarnings30d!)}' : ''}'
                '${driver.ml != null ? ' · پیشنهاد ML: ${driver.ml!.offerName} (${faNum((driver.ml!.p * 100).round())}٪)' : ''}'
                '${driver.llm != null ? ' · ایجنت: ${driver.llm!.agent}${driver.llm!.totalTokens != null ? ' · ${faNum(driver.llm!.totalTokens!)} توکن' : ''}' : ''}',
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
/// Bottom sheet for the staff directory: field filters + login/source
/// advanced filters. Edits a [StaffFilters] draft; nothing is committed
/// until «اعمال».
class _StaffFilterSheet extends StatelessWidget {
  final List<StaffDriver> all;
  final StaffFilters draft;
  final ValueChanged<StaffFilters> onChanged;
  final VoidCallback onReset;
  final VoidCallback onApply;

  const _StaffFilterSheet({
    required this.all,
    required this.draft,
    required this.onChanged,
    required this.onReset,
    required this.onApply,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cities = all.map((d) => d.city).where((c) => c.isNotEmpty).toSet().toList()..sort();
    const accountStatuses = ['active', 'pending', 'suspended', 'deactivated'];
    const activityStatuses = [
      'active', 'declining', 'inactive', 'churned', 'reactivated',
    ];
    const sources = ['dataset', 'demo'];

    Widget section(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              child,
            ],
          ),
        );

    Widget chips(
      List<String> options,
      String? selected,
      ValueChanged<String?> onPick,
      Widget Function(String) label,
    ) =>
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('همه'),
              selected: selected == null,
              onSelected: (_) => onPick(null),
            ),
            for (final o in options)
              ChoiceChip(
                label: label(o),
                selected: selected == o,
                onSelected: (on) => onPick(on ? o : null),
              ),
          ],
        );

    return SizedBox(
      height: MediaQuery.of(context).size.height * .75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text('فیلترها', style: theme.textTheme.titleMedium),
                ),
                TextButton(onPressed: onReset, child: const Text('بازنشانی')),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              children: [
                section('شهر', chips(
                    cities, draft.city, (v) => onChanged(draft.copyWith(city: v)), (v) => Text(v))),
                section('وضعیت حساب', chips(accountStatuses, draft.accountStatus,
                    (v) => onChanged(draft.copyWith(accountStatus: v)),
                    (v) => _dotLabel(_staffDot(v), _staffAccountFa[v] ?? v))),
                section('وضعیت فعالیت', chips(activityStatuses, draft.activityStatus,
                    (v) => onChanged(draft.copyWith(activityStatus: v)),
                    (v) => _dotLabel(_staffDot(v), _staffActivityFa[v] ?? v))),
                section('منبع داده', chips(sources, draft.source,
                    (v) => onChanged(draft.copyWith(source: v)), (v) => Text(_staffSourceFa[v] ?? v))),
                section(
                  'فیلترهای پیشرفته',
                  Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('فقط راننده‌های دارای ورود'),
                        subtitle:
                            const Text('راننده‌هایی که حساب کاربری فعال‌شده دارند'),
                        value: draft.onlyWithLogin,
                        onChanged: (on) =>
                            onChanged(draft.copyWith(onlyWithLogin: on)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('دارای طرح تشویقی'),
                        value: draft.hasIncentive,
                        onChanged: (on) =>
                            onChanged(draft.copyWith(hasIncentive: on)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('دارای برنامه رشد'),
                        value: draft.hasGrowth,
                        onChanged: (on) =>
                            onChanged(draft.copyWith(hasGrowth: on)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('بستن'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: onApply,
                      child: const Text('اعمال'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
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
        Card(
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            leading: CircleAvatar(
              radius: 17,
              backgroundColor: SnappColors.greenSoft,
              child: const Icon(Icons.insights,
                  size: 18, color: SnappColors.green),
            ),
            title: const Text('تحلیل ناوگان'),
            subtitle: const Text(
                'وضعیت ریسک و رکود رانندگان از داده‌های مدیریت'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => context.push(Routes.fleet),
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

    final rows = <(String, String?, bool)>[
      ('کرایه‌ها (ناخالص)', faMoney(summary.grossFares, currency: summary.currency), false),
      ('کمیسیون اسنپ', faMoney(summary.commissions, currency: summary.currency), false),
      ('کسورات متفرقه', faMoney(summary.otherDeductions, currency: summary.currency), false),
      ('پاداش‌ها', faMoney(summary.bonuses, currency: summary.currency), false),
      ('هزینه سوخت (تخمینی)', faMoney(summary.fuelCost, currency: summary.currency), true),
      ('تعمیر و نگهداری (تخمینی)', faMoney(summary.maintenanceCost, currency: summary.currency), true),
    ];

    String? netText() {
      final net = summary.estimatedDriverNet;
      if (net == null) return null;
      if (double.parse(net) < 0) {
        // Never show a fabricated negative "net" as if it were real.
        return null;
      }
      return faMoney(net, currency: summary.currency);
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (summary.hasMissingComponents) ...[
          const StaleDataBanner(
              message: 'برخی اجزای درآمد برای این دوره گزارش نشده است.'),
          const SizedBox(height: 12),
        ],
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [SnappColors.green, SnappColors.greenDeep],
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'درآمد خالص تقریبی',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 6),
              Text(
                netText() ?? 'در دسترس نیست',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${summary.isEstimated ? 'تخمینی' : 'قطعی'} · '
                '${faDate(summary.periodStart)} تا ${faDate(summary.periodEnd)}',
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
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
                    value ?? 'گزارش نشده',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: value == null
                          ? theme.colorScheme.onSurfaceVariant
                          : SnappColors.ink,
                    ),
                  ),
                  subtitle: isEstimate && value != null
                      ? const Text('تخمینی است، هزینه تأییدشده نیست')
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
          emptyLabel: 'در حال حاضر طرح تشویقی فعالی ندارید. طرح‌های جدید اینجا نمایش داده می‌شوند.',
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
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: SnappColors.greenSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.flag_outlined,
                            size: 16, color: SnappColors.green),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'هدف: ${faNum(double.parse(offer.incentive.targetValue).round())} '
                            '${_metricLabel(offer.incentive.targetMetric)} '
                            'طی ${faNum(offer.incentive.measurementWindowDays)} روز · '
                            'مهلت: ${faDate(offer.incentive.deadlineAt)}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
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

  String _metricLabel(String metric) {
    switch (metric) {
      case 'completed_trips':
        return 'سفر تکمیل‌شده';
      case 'online_minutes':
        return 'دقیقه روشن‌بودن';
      case 'acceptance_rate':
        return 'درصد پذیرش سفر';
      default:
        return metric.replaceAll('_', ' ');
    }
  }

  String _lifecycleText(DriverOffer offer) {
    switch (offer.status) {
      case 'created':
      case 'sent':
        return 'منتظر این هستیم که طرح را ببینید.';
      case 'viewed':
        return 'دیده شد — پیشرفت خود را در همین صفحه دنبال کنید.';
      case 'accepted':
        return 'فعال شد — در مسیر رسیدن به هدف هستید.';
      case 'completed':
        return 'هدف تکمیل شد! پرداخت پاداش در حال انجام است.';
      case 'missed':
        return 'مهلت تمام شد و به هدف نرسیدید.';
      case 'expired':
        return 'این طرح منقضی شده است.';
      case 'paid':
        return 'پرداخت انجام شد. ممنون!';
      default:
        return 'وضعیت: ${offer.status}';
    }
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    const labels = {
      'created': 'ایجاد شده',
      'sent': 'ارسال شده',
      'viewed': 'دیده شده',
      'accepted': 'فعال',
      'completed': 'تکمیل شده',
      'missed': 'از دست رفته',
      'expired': 'منقضی شده',
      'paid': 'پرداخت شد',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: status == 'accepted'
            ? SnappColors.greenSoft
            : SnappColors.canvas,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: SnappColors.line),
      ),
      child: Text(
        labels[status] ?? status.replaceAll('_', ' '),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: status == 'accepted'
                  ? SnappColors.green
                  : SnappColors.inkSoft,
              fontWeight: FontWeight.w700,
            ),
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
          emptyLabel: 'همه‌چیز مرتب است! فعلاً پیشنهادی برای رشد نداریم.',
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
                    'چرا: بر اساس فعالیت اخیر شما. پیشنهادها نتیجه تضمینی نیستند.',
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
                          child: const Text('برای من نیست'),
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
                    title: const Text('خروج از حساب'),
                    subtitle: const Text('نشست شما روی این دستگاه پایان می‌یابد.'),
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
      title: const Text('خروج از حساب؟'),
      content:
          const Text('برای دیدن داده‌هایتان باید دوباره وارد شوید.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('لغو'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('خروج'),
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
              title: const Text('نشست بازرسی کارکنان'),
              subtitle: Text(
                'در حال بازرسی راننده ${auth.driverRef ?? '—'}. '
                'داده‌ها فقط خواندنی هستند.',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.swap_horiz_outlined),
              title: const Text('تغییر راننده در حال بازرسی'),
              subtitle: const Text('راننده دیگری برای بازرسی انتخاب کنید.'),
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
                Text('راننده ${profile.driverRef}',
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                _row('شهر', profile.city),
                _row('وضعیت حساب', profile.accountStatus),
                _row('وضعیت فعالیت', profile.activityStatus),
                if (profile.serviceRegion.isNotEmpty)
                  _row('منطقه سرویس', profile.serviceRegion),
                _row('منطقه زمانی', profile.timeZone),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.logout_outlined),
            title: const Text('خروج از حساب'),
            subtitle: const Text('نشست شما روی این دستگاه پایان می‌یابد.'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => _confirmSignOut(context),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.support_agent_outlined),
            title: const Text('پشتیبانی'),
            subtitle: const Text('برای اصلاح اطلاعات حساب با پشتیبانی تماس بگیرید.'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('ارتباط با پشتیبانی اینجا باز می‌شود.')),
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

// ---------------------------------------------------------------------------
// 7. Fleet insight (management dataset served by the backend)
// ---------------------------------------------------------------------------

/// Persian labels for the dataset's risk levels.
const Map<String, String> _fleetRiskFa = {
  'High': 'ریسک زیاد',
  'Medium': 'ریسک متوسط',
  'Low': 'ریسک کم',
};

/// Persian labels for the dataset's churn states.
const Map<String, String> _fleetChurnFa = {
  'Churned': 'رکود (۱۴ روز و بیشتر)',
  'Approaching-14d': 'نزدیک به مرز ۱۴ روز',
  'Active': 'فعال',
};

/// Persian labels for the dataset's journey segments.
const Map<String, String> _fleetSegmentFa = {
  'Full-time': 'تمام‌وقت',
  'Part-time': 'پاره‌وقت',
  'Irregular': 'نامنظم',
  'Low-activity': 'کم‌فعالیت',
  'New': 'تازه‌وارد',
  'Churned/Blocked': 'رکود/مسدود',
};

/// Persian labels for the dataset's activity stages.
const Map<String, String> _fleetStageFa = {
  'Normal': 'عادی',
  'Early_Disengagement': 'کاهش تعامل',
  'Turning_Point': 'نقطه عطف',
  'Churned': 'رکود',
  'Blocked': 'مسدود',
};

/// Persian labels for the dataset's pain-point / churn-reason keys.
const Map<String, String> _fleetNeedFa = {
  'earnings': 'درآمد',
  'earnings_drop': 'افت درآمد',
  'low_fare': 'کرایه کم',
  'per_trip_bonus': 'پاداش هر سفر',
  'incentive_mismatch': 'تشویقی ناسازگار',
  'ineffective_incentives': 'تشویقی بی‌اثر',
  'scheduling': 'ساعت کاری',
  'cash': 'نقدینگی',
  'weekly_target': 'هدف هفتگی',
  'fuel': 'سوخت',
  'fuel_cost': 'هزینه سوخت',
  'fuel_discount': 'تخفیف سوخت',
  'vehicle_wear': 'فرسودگی خودرو',
  'vehicle_issue': 'مشکل خودرو',
  'support_issue': 'پشتیبانی',
  'platform_issue': 'پلتفرم',
  'payout_issue': 'تسویه حساب',
  'app_bug': 'خطای اپلیکیشن',
  'account_block': 'مسدودی حساب',
  'another_job': 'شغل دیگر',
  'moved_city': 'تغییر شهر',
};

/// Persian labels for the days-idle filter buckets.
const Map<String, String> _fleetIdleFa = {
  '0-2': '۰ تا ۲ روز',
  '3-6': '۳ تا ۶ روز',
  '7-13': '۷ تا ۱۳ روز',
  '14+': '۱۴ روز و بیشتر',
};

String _fleetSegmentLabel(String s) => _fleetSegmentFa[s] ?? s;
String _fleetStageLabel(String s) => _fleetStageFa[s] ?? s.replaceFirst('_', ' ');
String _fleetNeedLabel(String key) => _fleetNeedFa[key] ?? key.replaceAll('_', ' ');

String _fleetSortLabel(FleetSortKey k) => switch (k) {
      FleetSortKey.driverId => 'کد راننده',
      FleetSortKey.riskScore => 'امتیاز ریسک',
      FleetSortKey.daysIdle => 'روزهای بی‌سفری',
      FleetSortKey.rides30 => 'سفرهای ۳۰ روز',
      FleetSortKey.commission => 'کمیسیون ماهانه',
    };

/// Compact Persian money label: «۲ میلیون تومان», «۵۰۰ هزار تومان».
String _faToman(int v) {
  if (v >= 1000000) return '${faNum(v ~/ 1000000)} میلیون تومان';
  if (v >= 1000) return '${faNum(v ~/ 1000)} هزار تومان';
  return '${faNum(v)} تومان';
}

Color _fleetRiskColor(String risk) => switch (risk) {
      'High' => SnappColors.badge,
      'Medium' => const Color(0xFFB98300),
      _ => SnappColors.green,
    };

String _fleetRiskLabel(String risk) => _fleetRiskFa[risk] ?? risk;
String _fleetChurnLabel(String state) => _fleetChurnFa[state] ?? state;

/// Fleet-wide view of the imported management dataset.
///
/// Read-only: lists every driver snapshot served by
/// ``GET /api/fleet/snapshots/`` and opens the full dataset document
/// for a selected driver in a bottom sheet.
class FleetInsightScreen extends StatefulWidget {
  const FleetInsightScreen({super.key});

  @override
  State<FleetInsightScreen> createState() => _FleetInsightScreenState();
}

class _FleetInsightScreenState extends State<FleetInsightScreen> {
  ApiClient? _api;
  Future<List<FleetSnapshotSummary>>? _future;

  /// ML-chosen offers (GET /api/ml/fleet-offers/), keyed by driver id.
  /// Loaded next to the fleet snapshots; search matches offer names and
  /// matching drivers show an AI-offer badge.
  Future<List<MlFleetOffer>>? _mlFuture;
  Map<int, MlFleetOffer> _mlByDriver = const {};

  /// Last non-null result of [_future], so the filter/sort buttons can
  /// open their sheets with the full option set even mid-rebuild.
  List<FleetSnapshotSummary>? _futureData;

  String _query = '';
  FleetFilters _filters = FleetFilters.empty;
  FleetSortKey _sortKey = FleetSortKey.driverId;
  bool _sortAsc = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _api ??= DriverOsScope.apiOf(context);
    _future ??= _api!.fetchFleetSnapshots();
    _mlFuture ??= _api!.fetchMlFleetOffers();
    _mlFuture!.then((offers) {
      if (!mounted) return;
      setState(() => _mlByDriver = {
            for (final o in offers) o.driverId: o,
          });
    }).catchError((_) {
      // ML offers are optional: the fleet list works without them.
    });
  }

  void _reload() {
    setState(() => _future = _api!.fetchFleetSnapshots());
  }

  List<FleetSnapshotSummary> _prepare(List<FleetSnapshotSummary> all) {
    final mlNames = {
      for (final entry in _mlByDriver.entries) entry.key: entry.value.offerName,
    };
    final out = applyFleetFilters(all, _query, _filters, mlOffers: mlNames);
    sortFleetSummaries(out, _sortKey, _sortAsc);
    return out;
  }

  void _removeFilter(String key) {
    setState(() {
      switch (key) {
        case 'city':
          _filters = _filters.copyWith(city: null);
        case 'segment':
          _filters = _filters.copyWith(segment: null);
        case 'churnState':
          _filters = _filters.copyWith(churnState: null);
        case 'risk':
          _filters = _filters.copyWith(risk: null);
        case 'activityStage':
          _filters = _filters.copyWith(activityStage: null);
        case 'mainNeed':
          _filters = _filters.copyWith(mainNeed: null);
        case 'score':
          _filters = _filters.copyWith(scoreMin: 0, scoreMax: 100);
        case 'idleBucket':
          _filters = _filters.copyWith(clearIdleBucket: true);
        case 'minRides':
          _filters = _filters.copyWith(minRides: null);
        case 'minCommission':
          _filters = _filters.copyWith(minCommission: null);
        case 'onlyWithTrip':
          _filters = _filters.copyWith(onlyWithTrip: false);
      }
    });
  }

  /// Filter sheet: edits a draft, applies on «اعمال».
  Future<void> _openFilters(List<FleetSnapshotSummary> all) async {
    var draft = _filters;
    final result = await showModalBottomSheet<FleetFilters>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => _FleetFilterSheet(
          all: all,
          draft: draft,
          onChanged: (f) => setSheetState(() => draft = f),
          onReset: () => setSheetState(() => draft = FleetFilters.empty),
          onApply: () => Navigator.of(sheetContext).pop(draft),
        ),
      ),
    );
    if (result != null) setState(() => _filters = result);
  }

  /// Sort sheet: tapping an option applies it and closes.
  void _openSort() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('ترتیب بر اساس',
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      setState(() => _sortAsc = !_sortAsc);
                    },
                    icon: Icon(_sortAsc
                        ? Icons.arrow_upward
                        : Icons.arrow_downward),
                    label: Text(_sortAsc ? 'صعودی' : 'نزولی'),
                  ),
                ],
              ),
            ),
            for (final key in FleetSortKey.values)
              ListTile(
                title: Text(_fleetSortLabel(key)),
                trailing: key == _sortKey
                    ? const Icon(Icons.check, color: SnappColors.green)
                    : null,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  setState(() => _sortKey = key);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تحلیل ناوگان')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: (value) => setState(() => _query = value),
                    decoration: const InputDecoration(
                      labelText: 'جست‌وجو',
                      hintText: 'کد راننده، شهر، نیاز…',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'فیلترها',
                  onPressed: () {
                    final all = _futureData;
                    if (all != null) _openFilters(all);
                  },
                  icon: Badge(
                    isLabelVisible: _filters.activeCount > 0,
                    label: Text(faNum(_filters.activeCount)),
                    child: const Icon(Icons.filter_list),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  tooltip: 'ترتیب',
                  onPressed: _openSort,
                  icon: const Icon(Icons.sort),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<FleetSnapshotSummary>>(
              future: _future,
              builder: (context, snapshot) {
                final state = snapshot.connectionState != ConnectionState.done
                    ? LoadState.loading
                    : snapshot.hasError
                        ? LoadState.error
                        : LoadState.ready;
                final all = snapshot.data;
                if (all != null) _futureData = all;
                return StateView(
                  state: state,
                  loadingLabel: 'در حال بارگذاری ناوگان…',
                  errorLabel: messageForError(snapshot.error ??
                      const ApiException(ApiErrorKind.unknown, '')),
                  onRetry: _reload,
                  content: all != null
                      ? _FleetResult(
                          filtered: _prepare(all),
                          all: all,
                          filters: _filters,
                          sortKey: _sortKey,
                          sortAsc: _sortAsc,
                          mlByDriver: _mlByDriver,
                          onClearFilters: () =>
                              setState(() => _filters = FleetFilters.empty),
                          onRemoveFilter: _removeFilter,
                          onOpenSort: _openSort,
                        )
                      : null,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The filtered fleet view: active-filter chips, result count, list.
class _FleetResult extends StatelessWidget {
  final List<FleetSnapshotSummary> all;
  final List<FleetSnapshotSummary> filtered;
  final FleetFilters filters;
  final FleetSortKey sortKey;
  final bool sortAsc;
  final Map<int, MlFleetOffer> mlByDriver;
  final VoidCallback onClearFilters;
  final ValueChanged<String> onRemoveFilter;
  final VoidCallback onOpenSort;

  const _FleetResult({
    required this.all,
    required this.filtered,
    required this.filters,
    required this.sortKey,
    required this.sortAsc,
    this.mlByDriver = const {},
    required this.onClearFilters,
    required this.onRemoveFilter,
    required this.onOpenSort,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chips = _activeChips();
    if (filtered.isEmpty) {
      return _withChips(
        chips,
        Center(
          child: Text('نتیجه‌ای پیدا نشد.', style: theme.textTheme.bodyMedium),
        ),
      );
    }
    return _withChips(
      chips,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              '${faNum(filtered.length)} راننده از ${faNum(all.length)}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: _FleetList(data: filtered, mlByDriver: mlByDriver)),
        ],
      ),
    );
  }

  Widget _withChips(List<Widget> chips, Widget child) {
    if (chips.isEmpty) return child;
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: chips),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }

  List<Widget> _activeChips() {
    final out = <Widget>[];
    void chip(String key, String label) {
      out.add(InputChip(
        label: Text(label),
        visualDensity: VisualDensity.compact,
        onDeleted: () => onRemoveFilter(key),
      ));
    }

    if (filters.city != null) chip('city', 'شهر: ${filters.city!}');
    if (filters.segment != null) {
      chip('segment', 'سبک: ${_fleetSegmentLabel(filters.segment!)}');
    }
    if (filters.churnState != null) {
      chip('churnState', 'وضعیت: ${_fleetChurnLabel(filters.churnState!)}');
    }
    if (filters.risk != null) {
      chip('risk', 'ریسک: ${_fleetRiskLabel(filters.risk!)}');
    }
    if (filters.activityStage != null) {
      chip('activityStage', 'مرحله: ${_fleetStageLabel(filters.activityStage!)}');
    }
    if (filters.mainNeed != null) {
      chip('mainNeed', 'نیاز: ${_fleetNeedLabel(filters.mainNeed!)}');
    }
    if (filters.scoreMin > 0 || filters.scoreMax < 100) {
      chip('score', 'امتیاز: ${faNum(filters.scoreMin)}–${faNum(filters.scoreMax)}');
    }
    if (filters.idleBucket != null) {
      chip('idleBucket', 'بی‌سفری: ${_fleetIdleFa[filters.idleBucket!] ?? filters.idleBucket!}');
    }
    if (filters.minRides != null) {
      chip('minRides', 'سفر ۳۰روزه: ${faNum(filters.minRides!)}+');
    }
    if (filters.minCommission != null) {
      chip('minCommission', 'کمیسیون: ${_faToman(filters.minCommission!)}+');
    }
    if (filters.onlyWithTrip) chip('onlyWithTrip', 'فقط با سفر ثبت‌شده');

    if (out.isEmpty) return const [];
    return [
      InputChip(
        avatar: Icon(
          sortAsc ? Icons.arrow_upward : Icons.arrow_downward,
          size: 18,
        ),
        label: Text('ترتیب: ${_fleetSortLabel(sortKey)}'),
        visualDensity: VisualDensity.compact,
        onPressed: onOpenSort,
      ),
      ...out,
      InputChip(
        label: const Text('پاک کردن همه'),
        visualDensity: VisualDensity.compact,
        onPressed: onClearFilters,
      ),
    ];
  }
}

class _FleetList extends StatelessWidget {
  final List<FleetSnapshotSummary> data;
  final Map<int, MlFleetOffer> mlByDriver;
  const _FleetList({required this.data, this.mlByDriver = const {}});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: data.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final s = data[index];
        final ml = mlByDriver[s.driverId];
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onTap: () => _showSnapshotSheet(context, s.driverId),
            title: Text(
              'راننده ${faNum(s.driverId)} · ${s.city}',
              style: theme.textTheme.titleSmall,
            ),
            subtitle: Text(
              '${_fleetChurnLabel(s.churnState)} · '
              '${s.daysSinceLastTrip != null ? '${faNum(s.daysSinceLastTrip!)} روز بی‌سفر' : 'بدون سفر ثبت‌شده'}'
              ' · ${faNum(s.score)} امتیاز ریسک'
              '${s.mainNeed != null ? ' · نیاز: ${_fleetNeedLabel(s.mainNeed!)}' : ''}'
              '${ml != null ? ' · پیشنهاد AI: ${ml.offerName} (${faNum(ml.cost)} ت)' : ''}',
            ),
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Chip(
                  label: Text(
                    _fleetRiskLabel(s.risk),
                    style: TextStyle(
                      color: _fleetRiskColor(s.risk),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  backgroundColor: _fleetRiskColor(s.risk).withAlpha(26),
                  visualDensity: VisualDensity.compact,
                ),
                if (ml != null)
                  Chip(
                    label: Text(
                      'پیشنهاد AI · ${(ml.p * 100).round()}٪',
                      style: const TextStyle(
                        color: SnappColors.green,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    backgroundColor: SnappColors.green.withAlpha(26),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Bottom sheet for field filters and advanced filters.
///
/// Edits a [FleetFilters] draft; nothing is committed until «اعمال».
class _FleetFilterSheet extends StatelessWidget {
  final List<FleetSnapshotSummary> all;
  final FleetFilters draft;
  final ValueChanged<FleetFilters> onChanged;
  final VoidCallback onReset;
  final VoidCallback onApply;

  const _FleetFilterSheet({
    required this.all,
    required this.draft,
    required this.onChanged,
    required this.onReset,
    required this.onApply,
  });

  List<String> _distinct(Iterable<String?> source) => source
      .whereType<String>()
      .where((v) => v.isNotEmpty)
      .toSet()
      .toList()
    ..sort();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cities = _distinct(all.map((s) => s.city));
    final segments = _distinct(all.map((s) => s.segment));
    final stages = _distinct(all.map((s) => s.activityStage));
    final needs = _distinct(all.map((s) => s.mainNeed));
    const risks = ['High', 'Medium', 'Low'];
    const churnStates = ['Active', 'Approaching-14d', 'Churned'];

    Widget section(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              child,
            ],
          ),
        );

    Widget chips(
      List<String> options,
      String? selected,
      ValueChanged<String?> onPick,
      String Function(String) label,
    ) =>
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('همه'),
              selected: selected == null,
              onSelected: (_) => onPick(null),
            ),
            for (final o in options)
              ChoiceChip(
                label: Text(label(o)),
                selected: selected == o,
                onSelected: (on) => onPick(on ? o : null),
              ),
          ],
        );

    return SizedBox(
      height: MediaQuery.of(context).size.height * .85,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text('فیلترها', style: theme.textTheme.titleMedium),
                ),
                TextButton(onPressed: onReset, child: const Text('بازنشانی')),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              children: [
                section('شهر', chips(
                    cities, draft.city, (v) => onChanged(draft.copyWith(city: v)), (v) => v)),
                section('سبک سفر', chips(segments, draft.segment,
                    (v) => onChanged(draft.copyWith(segment: v)), _fleetSegmentLabel)),
                section('وضعیت رکود', chips(churnStates, draft.churnState,
                    (v) => onChanged(draft.copyWith(churnState: v)), _fleetChurnLabel)),
                section('ریسک', chips(risks, draft.risk,
                    (v) => onChanged(draft.copyWith(risk: v)), _fleetRiskLabel)),
                section('مرحله فعالیت', chips(stages, draft.activityStage,
                    (v) => onChanged(draft.copyWith(activityStage: v)), _fleetStageLabel)),
                if (needs.isNotEmpty)
                  section('نیاز اصلی', chips(needs, draft.mainNeed,
                      (v) => onChanged(draft.copyWith(mainNeed: v)), _fleetNeedLabel)),
                section('فیلترهای پیشرفته', _advancedSections(theme, section)),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('بستن'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: onApply,
                      child: const Text('اعمال'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Advanced filters: score range, idle buckets, ride/commission floors,
  /// and the has-trip toggle.
  Widget _advancedSections(
    ThemeData theme,
    Widget Function(String, Widget) section,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'امتیاز ریسک: ${faNum(draft.scoreMin)} تا ${faNum(draft.scoreMax)}',
          style: theme.textTheme.bodySmall,
        ),
        RangeSlider(
          values: RangeValues(draft.scoreMin, draft.scoreMax),
          min: 0,
          max: 100,
          divisions: 20,
          labels: RangeLabels(
            faNum(draft.scoreMin),
            faNum(draft.scoreMax),
          ),
          onChanged: (v) =>
              onChanged(draft.copyWith(scoreMin: v.start, scoreMax: v.end)),
        ),
        const SizedBox(height: 8),
        Text('روزهای بی‌سفری', style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final entry in fleetIdleBuckets.keys)
              ChoiceChip(
                label: Text(_fleetIdleFa[entry] ?? entry),
                selected: draft.idleBucket == entry,
                onSelected: (on) => onChanged(draft.copyWith(
                    clearIdleBucket: true, idleBucket: on ? entry : null)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('حداقل سفر در ۳۰ روز اخیر', style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final floor in const [null, 10, 20, 50])
              ChoiceChip(
                label: Text(floor == null ? 'همه' : '${faNum(floor)}+'),
                selected: draft.minRides == floor,
                onSelected: (on) =>
                    onChanged(draft.copyWith(minRides: on ? floor : null)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('حداقل کمیسیون ماهانه', style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final floor in const [null, 500000, 1000000, 2000000])
              ChoiceChip(
                label: Text(floor == null ? 'همه' : '${_faToman(floor)}+'),
                selected: draft.minCommission == floor,
                onSelected: (on) =>
                    onChanged(draft.copyWith(minCommission: on ? floor : null)),
              ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('فقط راننده‌های با سفر ثبت‌شده'),
          value: draft.onlyWithTrip,
          onChanged: (on) => onChanged(draft.copyWith(onlyWithTrip: on)),
        ),
      ],
    );
  }
}

Future<void> _showSnapshotSheet(BuildContext context, int driverId) {
  final api = DriverOsScope.apiOf(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, scrollController) => _SnapshotSheet(
        api: api,
        driverId: driverId,
        scrollController: scrollController,
      ),
    ),
  );
}

class _SnapshotSheet extends StatefulWidget {
  final ApiClient api;
  final int driverId;
  final ScrollController scrollController;
  const _SnapshotSheet({
    required this.api,
    required this.driverId,
    required this.scrollController,
  });

  @override
  State<_SnapshotSheet> createState() => _SnapshotSheetState();
}

class _SnapshotSheetState extends State<_SnapshotSheet> {
  late Future<DriverSnapshot> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchDriverSnapshot(widget.driverId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DriverSnapshot>(
      future: _future,
      builder: (context, snapshot) {
        final state = snapshot.connectionState != ConnectionState.done
            ? LoadState.loading
            : snapshot.hasError
                ? LoadState.error
                : LoadState.ready;
        return StateView(
          state: state,
          loadingLabel: 'در حال بارگذاری پرونده راننده…',
          errorLabel: messageForError(
              snapshot.error ?? const ApiException(ApiErrorKind.unknown, '')),
          onRetry: () => setState(() => _future =
              widget.api.fetchDriverSnapshot(widget.driverId)),
          content: snapshot.hasData
              ? _SnapshotBody(
                  snapshot: snapshot.data!,
                  scrollController: widget.scrollController,
                )
              : null,
        );
      },
    );
  }
}

class _SnapshotBody extends StatelessWidget {
  final DriverSnapshot snapshot;
  final ScrollController scrollController;
  const _SnapshotBody({required this.snapshot, required this.scrollController});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = snapshot;
    final weeks = s.weeklyRides;
    final stages = s.weeklyStages;
    final maxWeek = weeks.isEmpty ? 1 : weeks.reduce((a, b) => a > b ? a : b);
    final stageColors = {
      'Normal': SnappColors.green,
      'Early_Disengagement': const Color(0xFFB98300),
      'Turning_Point': SnappColors.badge,
      'Churned': SnappColors.badge,
    };

    Widget fact(String label, String value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(value,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(label,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        );

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text('راننده ${faNum(s.driverId)} · ${s.city}',
                  style: theme.textTheme.headlineSmall),
            ),
            Chip(
              label: Text(_fleetRiskLabel(s.risk)),
              backgroundColor: _fleetRiskColor(s.risk).withAlpha(26),
              labelStyle: TextStyle(
                  color: _fleetRiskColor(s.risk), fontWeight: FontWeight.w700),
            ),
          ],
        ),
        Text(
          '${_fleetChurnLabel(s.churnState)} · ${s.segment} · کیفیت داده: ${s.dataQuality}',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('وضعیت ۳۰ روز اخیر', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    fact('روز بی‌سفر', faNum(s.daysSinceLastTrip)),
                    fact('تا مرز ۱۴ روز',
                        s.daysTo14dLine > 0 ? faNum(s.daysTo14dLine) : 'گذشته'),
                    fact('سفرها (این ماه ↔ ماه قبل)',
                        '${faNum(s.ridesLast30)} ↔ ${faNum(s.ridesPrev30)}'),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    fact('کمیسیون اسنپ (تومان)', faGroup(s.commission)),
                    fact('درآمد خالص راننده (تومان)', faGroup(s.netIncome)),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (weeks.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('سفرهای هفته‌های اخیر', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 110,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < weeks.length; i++)
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(faNum(weeks[i]),
                                    style: theme.textTheme.bodySmall),
                                const SizedBox(height: 4),
                                Container(
                                  height: maxWeek == 0
                                      ? 4
                                      : 60 * weeks[i] / maxWeek + 4,
                                  decoration: BoxDecoration(
                                    color: stageColors[stages[i]] ??
                                        theme.colorScheme.outline,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text('هفته ${faNum(i + 1)}',
                                    style: theme.textTheme.bodySmall),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('دلایل دردسر و ریزش', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                if (s.painPoints.isEmpty && s.churnReasons.isEmpty)
                  Text('موردی ثبت نشده است.',
                      style: theme.textTheme.bodyMedium),
                ...s.painPoints.map((p) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: const Icon(Icons.report_problem_outlined,
                          size: 20),
                      title: Text(faStr('${p[0]}')),
                      subtitle: Text(p.length > 2
                          ? faStr('شدت: ${p[1]} · منبع: ${p[2]}')
                          : ''),
                    )),
                ...s.churnReasons.map((w) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: const Icon(Icons.logout, size: 20,
                          color: SnappColors.badge),
                      title: Text(faStr('${w[0]}')),
                      subtitle: const Text('دلیل ریزش'),
                    )),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('تیکت‌های پشتیبانی', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                if (s.tickets.isEmpty)
                  Text('تیکتی ثبت نشده است.',
                      style: theme.textTheme.bodyMedium),
                ...s.tickets.map((t) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(
                        t.length > 2 && '${t[2]}' == 'resolved'
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        size: 20,
                        color: t.length > 2 && '${t[2]}' == 'resolved'
                            ? SnappColors.green
                            : SnappColors.badge,
                      ),
                      title: Text(faStr('${t[0]}')),
                      subtitle: Text(t.length > 1
                          ? faStr('${t[1]}'.split(' ')[0])
                          : ''),
                    )),
              ],
            ),
          ),
        ),
        Card(
          color: SnappColors.greenSoft,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Icon(Icons.recommend, color: SnappColors.greenDeep),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'اقدام پیشنهادی: ${s.recommendedAction.isEmpty ? 'نیازی نیست' : s.recommendedAction}',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
