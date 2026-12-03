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

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          _SearchBar(
            onSearchTap: () => _preview('Search — Coming Soon'),
            onAvatarTap: () => showMySnappSheet(context),
          ),
          const SizedBox(height: 16),
          _SnappPlusBanner(onPreview: _preview),
          const SizedBox(height: 20),
          const _SectionHeader(
            title: 'Snapp services',
            action: 'All Services',
            bullet: SnappColors.green,
          ),
          const SizedBox(height: 12),
          _ServicesPanel(
            onServiceTap: (service) =>
                _preview('${service.label} — Coming Soon'),
          ),
          const SizedBox(height: 20),
          _DriverOsCard(link: widget.link, onPreview: _preview),
          const SizedBox(height: 20),
          _WhereToCard(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const RideScreen(key: Key('ride-screen')),
              ),
            ),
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

/// Top search pill with the profile entry point, like the real app's
/// «جست‌وجو در سرویس‌های اسنپ» bar.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.onSearchTap, required this.onAvatarTap});

  final VoidCallback onSearchTap;
  final VoidCallback onAvatarTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: onSearchTap,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: SnappColors.surface,
                borderRadius: BorderRadius.circular(100),
                border: Border.all(color: SnappColors.line),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: SnappColors.inkSoft,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Search Snapp services',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: SnappColors.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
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

/// Green "Snapp Plus" campaign banner like the real app's top promo
/// («با اسنپ‌پلاس سفرهای خود را رایگان شو!»). Tapping it is inert.
class _SnappPlusBanner extends StatelessWidget {
  const _SnappPlusBanner({required this.onPreview});

  final ValueChanged<String> onPreview;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => onPreview('Snapp Plus — Coming Soon'),
      child: Container(
        height: 92,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [SnappColors.green, SnappColors.greenDeep],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.rocket_launch_rounded,
                size: 24,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Snapp Plus',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Ride free — 2,000,000 T in prizes for 40 winners',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(100),
              ),
              child: const Text(
                'Get it',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: SnappColors.green,
                ),
              ),
            ),
          ],
        ),
      ),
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

/// Section title with a colored square bullet (as in the real app) and
/// a static trailing action label.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.action,
    this.bullet,
  });

  final String title;
  final String action;
  final Color? bullet;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (bullet != null) ...[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: bullet,
              borderRadius: BorderRadius.circular(2.5),
            ),
          ),
          const SizedBox(width: 6),
        ],
        Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: SnappColors.ink,
          ),
        ),
        const Spacer(),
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

/// The services panel like the real app: three large tiles on top,
/// then a row of four smaller ones. Every tile is a visual preview.
class _ServicesPanel extends StatelessWidget {
  const _ServicesPanel({required this.onServiceTap});

  final ValueChanged<SnappService> onServiceTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            for (final (index, service)
                in kSuperappServices.take(3).indexed) ...[
              if (index > 0) const SizedBox(width: 10),
              Expanded(
                child: _LargeTile(
                  service: service,
                  onTap: () => onServiceTap(service),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (index, service) in kSuperappServices
                .skip(3)
                .take(4)
                .indexed) ...[
              if (index > 0) const SizedBox(width: 10),
              Expanded(
                child: _SmallTile(
                  service: service,
                  onTap: () => onServiceTap(service),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// One of the three big venture tiles (Snapp, Food, Market).
class _LargeTile extends StatelessWidget {
  const _LargeTile({required this.service, required this.onTap});

  final SnappService service;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: Key('service-${service.id}'),
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        height: 92,
        decoration: BoxDecoration(
          color: SnappColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: SnappColors.line),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: service.tint.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(service.icon, size: 24, color: service.tint),
            ),
            const SizedBox(height: 8),
            Text(
              service.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: SnappColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the four smaller tiles under the big row, optionally with a
/// promo chip (e.g. "Reward" on Snapp Box).
class _SmallTile extends StatelessWidget {
  const _SmallTile({required this.service, required this.onTap});

  final SnappService service;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: Key('service-${service.id}'),
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: service.tint.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(service.icon, size: 24, color: service.tint),
              ),
              if (service.badge != null)
                Positioned(
                  top: -5,
                  right: -8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: SnappColors.coral,
                      borderRadius: BorderRadius.circular(100),
                      border: Border.all(
                        color: SnappColors.canvas,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      service.badge!,
                      style: const TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            service.label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: SnappColors.ink,
            ),
          ),
        ],
      ),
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
