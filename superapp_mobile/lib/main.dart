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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          HomeScreen(key: const Key('home-screen'), link: widget.link),
          const OrdersScreen(),
          const VouchersScreen(),
          const ClubScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        key: const Key('superapp-nav'),
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() => _tab = tab),
        destinations: const [
          NavigationDestination(
            key: Key('tab-home'),
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'خانه',
          ),
          NavigationDestination(
            key: Key('tab-orders'),
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'سفارش‌ها',
          ),
          NavigationDestination(
            key: Key('tab-vouchers'),
            icon: Icon(Icons.local_offer_outlined),
            selectedIcon: Icon(Icons.local_offer_rounded),
            label: 'تخفیف‌ها',
          ),
          NavigationDestination(
            key: Key('tab-club'),
            icon: Icon(Icons.emoji_events_outlined),
            selectedIcon: Icon(Icons.emoji_events_rounded),
            label: 'اسنپ کلاب',
          ),
        ],
      ),
    );
  }
}
