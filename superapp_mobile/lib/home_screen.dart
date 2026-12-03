/// Superapp home tab — visual clone of the Snapp 308 home screen.
///
/// Everything on this screen is a **visual preview**: service tiles,
/// campaign cards and the club card never leave the app. The only live
/// link is the DriverOS card, which runs the superapp → DriverOS
/// handoff and opens the driver app.
library;

import 'package:flutter/material.dart';

import 'driver_os_link.dart';
import 'map_canvas.dart';
import 'my_snapp_sheet.dart';
import 'ride_screen.dart';
import 'services_catalog.dart';
import 'theme.dart';

/// The Home tab.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.link});

  /// The one live link: superapp → DriverOS handoff.
  final DriverOsLink link;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final PageController _promotions = PageController(viewportFraction: 0.92);
  int _promotionPage = 0;

  static const List<_Promo> _promos = [
    _Promo(
      tag: 'Campaign',
      title: '20% off your next 3 rides',
      caption: 'Use code SNAPP20 at checkout',
      icon: Icons.local_taxi_rounded,
      start: SnappColors.green,
      end: SnappColors.greenDeep,
    ),
    _Promo(
      tag: 'Snapp Food',
      title: 'Free delivery this week',
      caption: 'On your first food order',
      icon: Icons.restaurant_rounded,
      start: SnappColors.coral,
      end: SnappColors.amber,
    ),
    _Promo(
      tag: 'Snapp Doctor',
      title: 'Doctors on demand',
      caption: 'Video visits, around the clock',
      icon: Icons.medical_services_rounded,
      start: SnappColors.sky,
      end: SnappColors.violet,
    ),
  ];

  @override
  void dispose() {
    _promotions.dispose();
    super.dispose();
  }

  /// Inert-link feedback: the preview never navigates to a venture.
  void _preview(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          _Header(
            greeting: _greeting,
            onAvatarTap: () => showMySnappSheet(context),
          ),
          const SizedBox(height: 18),
          _WhereToCard(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const RideScreen(key: Key('ride-screen')),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _DriverOsCard(link: widget.link, onPreview: _preview),
          const SizedBox(height: 24),
          const _SectionHeader(title: 'Snapp services', action: 'All Services'),
          const SizedBox(height: 16),
          _ServicesGrid(
            onServiceTap: (service) =>
                _preview('${service.label} — Coming Soon'),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'For you',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: SnappColors.ink,
                ),
              ),
              _Dots(count: _promos.length, active: _promotionPage),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 128,
            child: PageView.builder(
              controller: _promotions,
              itemCount: _promos.length,
              onPageChanged: (page) => setState(() => _promotionPage = page),
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _PromoCard(promo: _promos[index]),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const _ClubPointsCard(),
          const SizedBox(height: 28),
          const _Footer(),
        ],
      ),
    );
  }
}

/// Greeting, city, wallet balance and the profile entry point.
class _Header extends StatelessWidget {
  const _Header({required this.greeting, required this.onAvatarTap});

  final String greeting;
  final VoidCallback onAvatarTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.location_on_rounded,
                    size: 14,
                    color: SnappColors.green,
                  ),
                  SizedBox(width: 3),
                  Text(
                    'Tehran',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: SnappColors.inkSoft,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '$greeting, Sara',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: SnappColors.ink,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: SnappColors.greenSoft,
            borderRadius: BorderRadius.circular(100),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.account_balance_wallet_rounded,
                size: 15,
                color: SnappColors.green,
              ),
              SizedBox(width: 5),
              Text(
                '245,000 T',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: SnappColors.green,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          key: const Key('profile-avatar'),
          onTap: onAvatarTap,
          child: const CircleAvatar(
            radius: 21,
            backgroundColor: SnappColors.green,
            child: Text(
              'S',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The "Where to?" ride card with the painted map backdrop.
class _WhereToCard extends StatelessWidget {
  const _WhereToCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SnappColors.surface,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: SnappColors.line),
      ),
      child: InkWell(
        key: const Key('where-to-card'),
        onTap: onTap,
        child: SizedBox(
          height: 136,
          child: Stack(
            children: [
              const Positioned(
                right: -16,
                top: -20,
                bottom: -20,
                width: 230,
                child: MapCanvas(),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        SnappColors.surface,
                        SnappColors.surface.withValues(alpha: 0.92),
                        SnappColors.surface.withValues(alpha: 0),
                      ],
                      stops: const [0.38, 0.62, 0.96],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Where to?',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: SnappColors.ink,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Ride with Snapp in a few taps',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: SnappColors.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: SnappColors.green,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.arrow_forward_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Section title with a static trailing action label.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.action});

  final String title;
  final String action;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: SnappColors.ink,
          ),
        ),
        Text(
          action,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: SnappColors.inkSoft,
          ),
        ),
      ],
    );
  }
}

/// The 4 × 2 service grid; every tile is a visual preview.
class _ServicesGrid extends StatelessWidget {
  const _ServicesGrid({required this.onServiceTap});

  final ValueChanged<SnappService> onServiceTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const columns = 4;
        const gap = 14.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 18,
          children: [
            for (final service in kSuperappServices)
              SizedBox(
                width: width,
                child: InkWell(
                  key: Key('service-${service.id}'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onServiceTap(service),
                  child: Column(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: service.tint.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Icon(
                          service.icon,
                          size: 26,
                          color: service.tint,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        service.label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.8,
                          height: 1.15,
                          fontWeight: FontWeight.w600,
                          color: SnappColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Page indicator for the campaign carousel.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.active});

  final int count;
  final int active;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.only(left: 4),
            width: i == active ? 16 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == active ? SnappColors.green : SnappColors.line,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}

/// Static campaign data shown in the "For you" carousel.
class _Promo {
  const _Promo({
    required this.tag,
    required this.title,
    required this.caption,
    required this.icon,
    required this.start,
    required this.end,
  });

  final String tag;
  final String title;
  final String caption;
  final IconData icon;
  final Color start;
  final Color end;
}

/// One campaign card (visual only).
class _PromoCard extends StatelessWidget {
  const _PromoCard({required this.promo});

  final _Promo promo;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          colors: [promo.start, promo.end],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            bottom: -22,
            child: Icon(
              promo.icon,
              size: 110,
              color: Colors.white.withValues(alpha: 0.16),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    promo.tag.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                      color: Colors.white,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  promo.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  promo.caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Snapp Club points teaser (from ``super_app_home_points_unit``).
class _ClubPointsCard extends StatelessWidget {
  const _ClubPointsCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: SnappColors.greenSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.stars_rounded,
              size: 24,
              color: SnappColors.amber,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Snapp Club',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: SnappColors.ink,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  '210 Pts to the Gold tier',
                  style: TextStyle(fontSize: 11.5, color: SnappColors.inkSoft),
                ),
              ],
            ),
          ),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '1,240',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: SnappColors.green,
                ),
              ),
              Text(
                'Pts',
                style: TextStyle(fontSize: 10, color: SnappColors.inkSoft),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Scroll-end footer: "Everything for Everyone" from the real app.
class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Text(
          'Everything for Everyone',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: SnappColors.ink,
          ),
        ),
        SizedBox(height: 6),
        Text(
          'Preview build — services, campaigns and vouchers are visual '
          'placeholders. The DriverOS card above is the only live link.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            height: 1.45,
            color: SnappColors.inkSoft,
          ),
        ),
      ],
    );
  }
}

/// The one live link: superapp → DriverOS handoff.
///
/// Tapping "Open DriverOS" signs in the demo driver, mints a
/// single-use handoff token and launches ``driveros://superapp?token=…``.
/// If the handoff backend is unreachable the card still opens the
/// driver app with the bare link, so the demo never dead-ends.
class _DriverOsCard extends StatefulWidget {
  const _DriverOsCard({required this.link, required this.onPreview});

  final DriverOsLink link;
  final ValueChanged<String> onPreview;

  @override
  State<_DriverOsCard> createState() => _DriverOsCardState();
}

class _DriverOsCardState extends State<_DriverOsCard> {
  bool _busy = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    final result = await widget.link.open();
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case DriverOsLaunch.handoff:
        widget.onPreview('DriverOS opened with a single-use handoff link.');
      case DriverOsLaunch.fallback:
        widget.onPreview(
          'DriverOS opened. The handoff server was unavailable, so sign in '
          'once there.',
        );
      case DriverOsLaunch.failed:
        widget.onPreview(
          'Could not open DriverOS. Is the driver app installed?',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: SnappColors.greenDarkest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.route_rounded,
                  size: 22,
                  color: SnappColors.greenStatus,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Flexible(
                          child: Text(
                            'DriverOS for drivers',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const _LiveChip(),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Open the driver app without signing in again.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('open-driveros'),
            onPressed: _busy ? null : _open,
            style: FilledButton.styleFrom(
              backgroundColor: SnappColors.green,
              foregroundColor: Colors.white,
              disabledBackgroundColor: SnappColors.green.withValues(
                alpha: 0.45,
              ),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.7),
              minimumSize: const Size.fromHeight(46),
            ),
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.open_in_new_rounded, size: 18),
            label: Text(_busy ? 'Connecting…' : 'Open DriverOS'),
          ),
        ],
      ),
    );
  }
}

/// Small "LIVE" pill marking the single working link.
class _LiveChip extends StatelessWidget {
  const _LiveChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: SnappColors.green.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(100),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Dot(),
          SizedBox(width: 4),
          Text(
            'LIVE',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: SnappColors.greenStatus,
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 5,
      height: 5,
      decoration: const BoxDecoration(
        color: SnappColors.greenStatus,
        shape: BoxShape.circle,
      ),
    );
  }
}
