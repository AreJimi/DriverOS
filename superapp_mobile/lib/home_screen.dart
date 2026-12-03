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
      tag: 'کمپین',
      title: '۲۰٪ تخفیف ۳ سفر بعدی شما',
      caption: 'با کد SNAPP20 در پرداخت',
      action: 'ثبت‌نام',
      icon: Icons.local_taxi_rounded,
      start: SnappColors.green,
      end: SnappColors.greenDeep,
    ),
    _Promo(
      tag: 'اسنپ فود',
      title: 'ارسال رایگان این هفته',
      caption: 'روی اولین سفارش غذای شما',
      action: 'سفارش بده',
      icon: Icons.restaurant_rounded,
      start: SnappColors.coral,
      end: SnappColors.amber,
    ),
    _Promo(
      tag: 'اسنپ دکتر',
      title: 'پزشک در دسترس، همه‌روزه',
      caption: 'ویزیت آنلاین، شبانه‌روز',
      action: 'دریافت نوبت',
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
            onSearchTap: () => _preview('جست‌وجو — به‌زودی'),
            onAvatarTap: () => showMySnappSheet(context),
          ),
          const SizedBox(height: 16),
          _SnappPlusBanner(onPreview: _preview),
          const SizedBox(height: 20),
          const _SectionHeader(
            title: 'سرویس‌های اسنپ',
            action: 'همه سرویس‌ها',
            bullet: SnappColors.green,
          ),
          const SizedBox(height: 12),
          _ServicesPanel(
            onServiceTap: (service) =>
                _preview(
                  service == null
                      ? 'بیشتر — به‌زودی'
                      : '${service.label} — به‌زودی',
                ),
          ),
          const SizedBox(height: 12),
          const _CategoryRow(),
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
                'مخصوص شما',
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
            height: 220,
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
                  Text(
                    'جست‌وجو در سرویس‌های اسنپ',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: SnappColors.inkSoft,
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: SnappColors.inkSoft,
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
      onTap: () => onPreview('اسنپ پلاس — به‌زودی'),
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
                    'با اسنپ‌پلاس سفرهات را رایگان کن!',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '۲ میلیون تومان جایزه برای ۴۰ نفر',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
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
                'دریافت کنید',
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
                            'به کجا؟',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: SnappColors.ink,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'با اسنپ در چند ضربه سفر کنید',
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

  final ValueChanged<SnappService?> onServiceTap;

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
            // Real app's small row: بیشتر (+) then the venture tiles.
            for (final (index, service) in kSuperappServices
                .skip(3)
                .take(3)
                .indexed) ...[
              if (index == 0)
                Expanded(child: _MoreTile(onTap: () => onServiceTap(null))),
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
      child: Column(
        children: [
          Container(
            height: 86,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: SnappColors.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(service.icon, size: 38, color: service.tint),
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
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: SnappColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(service.icon, size: 28, color: service.tint),
              ),
              if (service.badge != null)
                Positioned(
                  top: -6,
                  left: -4,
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
    required this.action,
    required this.start,
    required this.end,
  });

  final String tag;
  final String title;
  final String caption;
  final IconData icon;
  final String action;
  final Color start;
  final Color end;
}

/// One campaign card (visual only) — tall banner on top, white content
/// strip below with the title on the right and an outlined action
/// button on the left, like the real campaign cards.
class _PromoCard extends StatelessWidget {
  const _PromoCard({required this.promo});

  final _Promo promo;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: SnappColors.surface,
        border: Border.all(color: SnappColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Banner half.
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [promo.start, promo.end],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                    ),
                  ),
                ),
                Positioned(
                  left: -14,
                  bottom: -18,
                  child: Icon(
                    promo.icon,
                    size: 96,
                    color: Colors.white.withValues(alpha: 0.20),
                  ),
                ),
                Positioned(
                  top: 14,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Text(
                      promo.tag,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  right: 16,
                  bottom: 16,
                  left: 16,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      promo.title,
                      textAlign: TextAlign.right,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        height: 1.3,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Content strip: caption (right) + outlined action (left).
          Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: const BoxDecoration(
              color: SnappColors.surface,
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(20),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: SnappColors.green),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    promo.action,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: SnappColors.green,
                    ),
                  ),
                ),
                const Spacer(),
                Expanded(
                  child: Text(
                    promo.caption,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      color: SnappColors.ink,
                    ),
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

/// Snapp Club teaser — dark banner band like the real club promotions.
class _ClubPointsCard extends StatelessWidget {
  const _ClubPointsCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3B1670), Color(0xFF1F0B3E)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.emoji_events_rounded, size: 18, color: SnappColors.amber),
                    SizedBox(width: 6),
                    Text(
                      'اسنپ کلاب',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 6),
                Text(
                  'با هر سفارش امتیاز بگیر و جایزه ببر!',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Column(
              children: [
                Text(
                  '۱٬۲۴۰',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: SnappColors.ink,
                  ),
                ),
                Text(
                  'امتیاز',
                  style: TextStyle(fontSize: 9.5, color: SnappColors.inkSoft),
                ),
              ],
            ),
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
          'همه‌چیز برای همه',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: SnappColors.ink,
          ),
        ),
        SizedBox(height: 6),
        Text(
          'نسخه پیش‌نمایش — سرویس‌ها، کمپین‌ها و تخفیف‌ها نمایشی '
          'هستند. کارت DriverOS بالا تنها لینک فعال است.',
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
        widget.onPreview('DriverOS با لینک دستی یک‌بارمصرف باز شد.');
      case DriverOsLaunch.fallback:
        widget.onPreview(
          'DriverOS باز شد. سرور دستیار در دسترس نبود؛ آنجا یک بار '
          'وارد شوید.',
        );
      case DriverOsLaunch.failed:
        widget.onPreview(
          'DriverOS باز نشد. آیا اپلیکیشن راننده نصب است؟',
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
                            'DriverOS برای رانندگان',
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
                      'بدون ورود دوباره، اپلیکیشن راننده را باز کنید.',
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
            label: Text(_busy ? 'در حال اتصال…' : 'باز کردن DriverOS'),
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
            'فعال',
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

/// The بیشتر ("More") tile — a plus badge like the real app's small
/// row. Tapping it is a preview action; no route is pushed.
class _MoreTile extends StatelessWidget {
  const _MoreTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: SnappColors.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              Icons.add_rounded,
              size: 28,
              color: SnappColors.inkSoft,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'بیشتر',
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

/// One entry of the category circles row.
class _Category {
  const _Category(this.emoji, this.label);

  final String emoji;
  final String label;
}

/// The soft-pink category circles under the services panel
/// (هدیه، پروتئین، میوه، گل و گیاه، شیرینی) like the real home.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow();

  static const List<_Category> _categories = [
    _Category('🎁', 'هدیه'),
    _Category('🥩', 'پروتئین'),
    _Category('🍊', 'میوه'),
    _Category('🪴', 'گل و گیاه'),
    _Category('🧁', 'شیرینی'),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (index, category) in _categories.indexed) ...[
          if (index > 0) const SizedBox(width: 10),
          Expanded(
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFDEFF3),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      category.emoji,
                      style: const TextStyle(fontSize: 26),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  category.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: SnappColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
