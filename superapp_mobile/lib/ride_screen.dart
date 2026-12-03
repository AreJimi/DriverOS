/// Ride view — visual clone of the Snapp ride screen.
///
/// The map is painted locally (MapCanvas) and every request control is
/// inert: tapping "Request Snapp" or a suggested place only explains
/// that the preview does not book rides. Navigating here is the view;
/// nothing is sent to a backend.
library;

import 'package:flutter/material.dart';

import 'map_canvas.dart';
import 'theme.dart';

/// Full-screen ride request view.
class RideScreen extends StatelessWidget {
  const RideScreen({super.key});

  void _preview(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: MapCanvas()),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                children: [
                  _RoundButton(
                    key: const Key('ride-back'),
                    icon: Icons.arrow_forward_rounded,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: SnappColors.surface,
                      borderRadius: BorderRadius.circular(100),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.location_on_rounded,
                          size: 14,
                          color: SnappColors.green,
                        ),
                        SizedBox(width: 3),
                        Text(
                          'تهران',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: SnappColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              decoration: const BoxDecoration(
                color: SnappColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 24,
                    offset: Offset(0, -6),
                  ),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: SnappColors.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _SheetHeader(),
                    const SizedBox(height: 14),
                    _SearchBox(),
                    const SizedBox(height: 16),
                    const Row(
                      children: [
                        _ServiceChip(
                          label: 'اسنپ',
                          icon: Icons.local_taxi_rounded,
                          selected: true,
                        ),
                        SizedBox(width: 8),
                        _ServiceChip(label: 'اکو', icon: Icons.eco_rounded),
                        SizedBox(width: 8),
                        _ServiceChip(
                          label: 'موتور',
                          icon: Icons.two_wheeler_rounded,
                        ),
                        SizedBox(width: 8),
                        _ServiceChip(
                          label: 'باکس',
                          icon: Icons.inventory_2_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'مکان‌های پیشنهادی',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: SnappColors.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    _PlaceRow(
                      icon: Icons.home_rounded,
                      title: 'خانه',
                      subtitle: 'خیابان ولی‌عصر',
                      onTap: () => _preview(
                        context,
                        'فقط پیش‌نمایش — درخواست سفر در این دمو '
                        'غیرفعال است.',
                      ),
                    ),
                    _PlaceRow(
                      icon: Icons.work_rounded,
                      title: 'محل کار',
                      subtitle: 'برج آزادی',
                      onTap: () => _preview(
                        context,
                        'فقط پیش‌نمایش — درخواست سفر در این دمو '
                        'غیرفعال است.',
                      ),
                    ),
                    _PlaceRow(
                      icon: Icons.fitness_center_rounded,
                      title: 'باشگاه',
                      subtitle: 'تجریش',
                      onTap: () => _preview(
                        context,
                        'فقط پیش‌نمایش — درخواست سفر در این دمو '
                        'غیرفعال است.',
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      key: const Key('request-snapp'),
                      onPressed: () => _preview(
                        context,
                        'فقط پیش‌نمایش — هیچ سفر واقعی درخواست نمی‌شود.',
                      ),
                      child: const Text('درخواست اسنپ'),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'پیش‌نمایش — هیچ داده‌ای به سرورهای اسنپ ارسال نمی‌شود.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: SnappColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Where to?" title with the "Now" schedule chip.
class _SheetHeader extends StatelessWidget {
  const _SheetHeader();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Text(
          'به کجا؟',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: SnappColors.ink,
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: SnappColors.greenSoft,
            borderRadius: BorderRadius.circular(100),
          ),
          child: const Row(
            children: [
              Icon(Icons.schedule_rounded, size: 14, color: SnappColors.green),
              SizedBox(width: 4),
              Text(
                'الان',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: SnappColors.green,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Destination search placeholder (visual only).
class _SearchBox extends StatelessWidget {
  const _SearchBox();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: SnappColors.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SnappColors.line),
      ),
      child: const Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: SnappColors.inkSoft),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'مثلاً «برج آزادی» یا «تجریش»',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: SnappColors.inkSoft),
            ),
          ),
        ],
      ),
    );
  }
}

/// White circular back button floating over the map.
class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SnappColors.surface,
      shape: const CircleBorder(),
      elevation: 2,
      shadowColor: Colors.black26,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, size: 22, color: SnappColors.ink),
        ),
      ),
    );
  }
}

/// Static ride-service selector chip.
class _ServiceChip extends StatelessWidget {
  const _ServiceChip({
    required this.label,
    required this.icon,
    this.selected = false,
  });

  final String label;
  final IconData icon;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : SnappColors.inkSoft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: selected ? SnappColors.green : SnappColors.canvas,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(
          color: selected ? SnappColors.green : SnappColors.line,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// A suggested destination row (inert preview action).
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                color: SnappColors.greenSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 19, color: SnappColors.green),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: SnappColors.ink,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: SnappColors.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_left_rounded,
              size: 20,
              color: SnappColors.line,
            ),
          ],
        ),
      ),
    );
  }
}
