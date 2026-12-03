/// Snapp superapp preview — main entry.
///
/// A visual clone of the Snapp 308 superapp (``cab.snapp.passenger``):
/// Home, Orders, Vouchers and Snapp Club tabs, the ride view behind the
/// "Where to?" card, and the "My Snapp" profile sheet. Every link and
/// tile is inert. The single live link is the DriverOS card, which
/// runs the superapp → DriverOS handoff and opens the driver app
/// (see ``driver_os_link.dart``).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'club_screen.dart';
import 'driver_os_link.dart';
import 'home_screen.dart';
import 'orders_screen.dart';
import 'theme.dart';
import 'vouchers_screen.dart';

void main() {
  runApp(SuperappApp());
}

/// Root widget. [link] and [initialTab] are injectable for tests.
class SuperappApp extends StatelessWidget {
  SuperappApp({super.key, DriverOsLink? link, this.initialTab = 0})
    : link = link ?? DriverOsLink();

  /// The one live link handled by the DriverOS card.
  final DriverOsLink link;

  /// Tab selected on startup (0 home … 3 club); used by tests.
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'اسنپ',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // The whole preview is mirrored like the real RTL superapp.
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: SnappTheme.build(),
      home: SuperappShell(link: link, initialTab: initialTab),
    );
  }
}

/// Home scaffold with the superapp bottom navigation. The labels match
/// the real app's resources (``super_app_bottom_nav_title_*``).
class SuperappShell extends StatefulWidget {
  const SuperappShell({super.key, required this.link, this.initialTab = 0});

  final DriverOsLink link;
  final int initialTab;

  @override
  State<SuperappShell> createState() => _SuperappShellState();
}

class _SuperappShellState extends State<SuperappShell> {
  late int _tab = widget.initialTab;

  void _select(int tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: switch (_tab) {
          3 => 2, // تخفیف‌ها
          4 => 3, // کلاب
          _ => _tab, // خانه، سفارش‌ها
        },
        children: [
          HomeScreen(key: const Key('home-screen'), link: widget.link),
          const OrdersScreen(),
          const VouchersScreen(),
          const ClubScreen(),
        ],
      ),
      bottomNavigationBar: Container(
        key: const Key('superapp-nav'),
        decoration: BoxDecoration(
          color: SnappColors.surface,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: Row(
              children: [
                const SizedBox(width: 8),
                _NavItem(
                  key: const Key('tab-home'),
                  icon: Icons.home_outlined,
                  activeIcon: Icons.home_rounded,
                  label: 'خانه',
                  selected: _tab == 0,
                  onTap: () => _select(0),
                ),
                _NavItem(
                  key: const Key('tab-orders'),
                  icon: Icons.receipt_long_outlined,
                  activeIcon: Icons.receipt_long_rounded,
                  label: 'سفارش‌ها',
                  selected: _tab == 1,
                  onTap: () => _select(1),
                ),
                // Central green "Services" button, like the real app.
                _ServicesButton(onTap: () => _select(2)),
                _NavItem(
                  key: const Key('tab-vouchers'),
                  icon: Icons.local_offer_outlined,
                  activeIcon: Icons.local_offer_rounded,
                  label: 'تخفیف‌ها',
                  selected: _tab == 3,
                  onTap: () => _select(3),
                ),
                _NavItem(
                  key: const Key('tab-club'),
                  icon: Icons.emoji_events_outlined,
                  activeIcon: Icons.emoji_events_rounded,
                  label: 'کلاب',
                  selected: _tab == 4,
                  onTap: () => _select(4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One bottom-nav item: icon + label, teal when selected.
class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? SnappColors.ink : SnappColors.inkSoft;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: selected ? SnappColors.canvas : Colors.transparent,
                borderRadius: BorderRadius.circular(100),
              ),
              child: Icon(selected ? activeIcon : icon, size: 24, color: color),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The raised central green button (سرویس‌ها) in the nav bar.
class _ServicesButton extends StatelessWidget {
  const _ServicesButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Align(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: SnappColors.green,
              shape: BoxShape.circle,
              border: Border.all(color: SnappColors.surface, width: 3),
            ),
            child: const Icon(
              Icons.apps_rounded,
              size: 26,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
