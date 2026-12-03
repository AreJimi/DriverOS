/// Catalogue of Snapp ventures shown in the superapp preview home grid.
///
/// Names mirror the ventures described in the Snapp 308 app
/// (``super_app_onboarding_description_2``: rides, deliveries, food,
/// supermarket orders, medical consulting, flight tickets and hotel
/// reservations) plus the rewards / subscription entries from the
/// bottom navigation and profile resources
/// (``super_app_bottom_nav_title_club``, ``my_snapp_static_fallback_pro_title``).
///
/// Every entry is a **preview only**: tapping a tile never leaves the
/// app and never calls a venture's backend.
library;

import 'package:flutter/material.dart';

import 'theme.dart';

/// One tile in the superapp service grid.
@immutable
class SnappService {
  /// Stable identifier used as a widget key in tests.
  final String id;

  /// Display label (the real app keeps these short — one or two words).
  final String label;

  /// Material icon standing in for the venture's launcher icon, which
  /// the real app downloads from the backend (not bundled in the APK).
  final IconData icon;

  /// Accent colour for the icon badge.
  final Color tint;

  /// Small promo chip on the tile (the real app shows e.g. a "جایزه"
  /// reward chip on Snapp Box). Null when the tile has none.
  final String? badge;

  const SnappService({
    required this.id,
    required this.label,
    required this.icon,
    required this.tint,
    this.badge,
  });
}

/// The services shown on the home grid, ordered like the real app:
/// the first three fill the large tiles (ride platform, food, market),
/// the next four the smaller row. ``pro`` is kept for completeness —
/// in the real app it lives in the bottom navigation, not the grid.
const List<SnappService> kSuperappServices = [
  SnappService(
    id: 'snapp',
    label: 'اسنپ',
    icon: Icons.local_taxi_rounded,
    tint: SnappColors.green,
  ),
  SnappService(
    id: 'food',
    label: 'اسنپ فود',
    icon: Icons.restaurant_rounded,
    tint: SnappColors.coral,
  ),
  SnappService(
    id: 'market',
    label: 'سوپرمارکت',
    icon: Icons.shopping_basket_rounded,
    tint: SnappColors.violet,
  ),
  SnappService(
    id: 'box',
    label: 'اسنپ باکس',
    icon: Icons.local_shipping_rounded,
    tint: SnappColors.sky,
    badge: 'جایزه',
  ),
  SnappService(
    id: 'doctor',
    label: 'اسنپ دکتر',
    icon: Icons.medical_services_rounded,
    tint: SnappColors.teal,
  ),
  SnappService(
    id: 'trip',
    label: 'اسنپ سفر',
    icon: Icons.flight_takeoff_rounded,
    tint: SnappColors.amber,
  ),
  SnappService(
    id: 'club',
    label: 'اسنپ کلاب',
    icon: Icons.card_giftcard_rounded,
    tint: SnappColors.plum,
  ),
  SnappService(
    id: 'pro',
    label: 'اسنپ پرو',
    icon: Icons.workspace_premium_rounded,
    tint: SnappColors.greenDeep,
  ),
];
