/// Client-side filtering and sorting for the staff inspection picker.
///
/// The directory is fetched in one call, so filtering and sorting run
/// locally — instant updates, no network round-trip. Pure functions so
/// they can be unit-tested without widgets.
library;

import 'package:flutter/foundation.dart';

import 'models.dart';

/// Sort keys offered in the picker UI.
enum StaffSortKey { driverRef, city, accountStatus, activityStatus }

/// Active filters for the staff directory. `null` = no constraint.
@immutable
class StaffFilters {
  final String? city;
  final String? accountStatus;
  final String? activityStatus;

  /// Where the row came from: 'dataset' or 'demo'; null = all.
  final String? source;

  /// When true, drivers without a linked login are dropped (they cannot
  /// be inspected with a real signed-in session).
  final bool onlyWithLogin;

  /// When true, only drivers with an incentive plan (طرح تشویقی).
  final bool hasIncentive;

  /// When true, only drivers with a growth plan (برنامه رشد).
  final bool hasGrowth;

  const StaffFilters({
    this.city,
    this.accountStatus,
    this.activityStatus,
    this.source,
    this.onlyWithLogin = false,
    this.hasIncentive = false,
    this.hasGrowth = false,
  });

  static const StaffFilters empty = StaffFilters();

  /// Neutral state: nothing constrained.
  bool get isActive => activeCount > 0;

  /// How many individual constraints are set (for the filter badge).
  int get activeCount {
    var n = 0;
    if (city != null) n++;
    if (accountStatus != null) n++;
    if (activityStatus != null) n++;
    if (source != null) n++;
    if (onlyWithLogin) n++;
    if (hasIncentive) n++;
    if (hasGrowth) n++;
    return n;
  }

  /// Returns a copy; passing null clears a categorical field.
  StaffFilters copyWith({
    String? city,
    String? accountStatus,
    String? activityStatus,
    String? source,
    bool? onlyWithLogin,
    bool? hasIncentive,
    bool? hasGrowth,
  }) {
    return StaffFilters(
      city: city,
      accountStatus: accountStatus,
      activityStatus: activityStatus,
      source: source,
      onlyWithLogin: onlyWithLogin ?? this.onlyWithLogin,
      hasIncentive: hasIncentive ?? this.hasIncentive,
      hasGrowth: hasGrowth ?? this.hasGrowth,
    );
  }
}

/// Free-text search: matches driver ref, city, and the ML/LLM layer —
/// churn band, ML-chosen offer name, LLM agent name and its offer,
/// plus the Persian UI words «پیشنهاد» and «ایجنت» so the visible
/// labels are searchable too (all case-insensitive).
bool staffMatchesQuery(StaffDriver d, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final hay = [
    d.driverRef,
    d.city,
    d.ml?.offerName,
    d.ml?.band,
    d.llm?.agent,
    d.llm?.offer,
    if (d.ml != null) 'پیشنهاد',
    if (d.ml != null) 'هوش مصنوعی',
    if (d.llm != null) 'ایجنت',
    if (d.llm != null) 'توکن',
  ].whereType<String>().join(' ').toLowerCase();
  return hay.contains(q);
}

bool _matchesFilters(StaffDriver d, StaffFilters f) {
  if (f.city != null && d.city != f.city) return false;
  if (f.accountStatus != null && d.accountStatus != f.accountStatus) {
    return false;
  }
  if (f.activityStatus != null && d.activityStatus != f.activityStatus) {
    return false;
  }
  if (f.source != null && d.source != f.source) return false;
  if (f.onlyWithLogin && !d.hasLogin) return false;
  if (f.hasIncentive && !d.hasIncentive) return false;
  if (f.hasGrowth && !d.hasGrowth) return false;
  return true;
}

/// Filter [source] by [query] and [filters]; the input list is untouched.
List<StaffDriver> applyStaffFilters(
  List<StaffDriver> source,
  String query,
  StaffFilters filters,
) {
  return source
      .where((d) => staffMatchesQuery(d, query) && _matchesFilters(d, filters))
      .toList();
}

Object? _sortValue(StaffDriver d, StaffSortKey key) => switch (key) {
      StaffSortKey.driverRef => d.driverRef,
      StaffSortKey.city => d.city,
      StaffSortKey.accountStatus => d.accountStatus,
      StaffSortKey.activityStatus => d.activityStatus,
    };

/// Sort [list] in place; ties fall back to the driver ref for stability.
void sortStaffDrivers(
  List<StaffDriver> list,
  StaffSortKey key,
  bool ascending,
) {
  list.sort((a, b) {
    final va = _sortValue(a, key) as String;
    final vb = _sortValue(b, key) as String;
    final result = ascending ? va.compareTo(vb) : vb.compareTo(va);
    return result != 0 ? result : a.driverRef.compareTo(b.driverRef);
  });
}
