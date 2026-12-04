/// Client-side filtering and sorting for the fleet insight driver list.
///
/// The whole management sample (1,000 rows) is fetched in one call, so
/// filtering and sorting run locally — every filter change updates the
/// list instantly without a network round-trip. This file holds that
/// logic as pure functions so it can be unit-tested without widgets.
library;

import 'package:flutter/foundation.dart';

import 'models.dart';

/// Sort keys offered in the fleet list UI.
enum FleetSortKey { driverId, riskScore, daysIdle, rides30, commission }

/// Days-idle bucket definitions, mirroring the dataset's inactivity bands.
final Map<String, bool Function(int days)> fleetIdleBuckets = {
  '0-2': (d) => d <= 2,
  '3-6': (d) => d >= 3 && d <= 6,
  '7-13': (d) => d >= 7 && d <= 13,
  '14+': (d) => d >= 14,
};

/// Active filters for the fleet list. `null` (or the neutral default)
/// means "no constraint" for that field.
@immutable
class FleetFilters {
  /// Exact matches on dataset fields; null = all.
  final String? city;
  final String? segment;
  final String? churnState;
  final String? risk;
  final String? activityStage;
  final String? mainNeed;

  /// Inclusive risk-score window (0..100); defaults cover everything.
  final double scoreMin;
  final double scoreMax;

  /// Days-idle bucket key: '0-2', '3-6', '7-13' or '14+'; null = all.
  final String? idleBucket;

  /// Minimum rides in the last 30 days (inclusive); null = no floor.
  final int? minRides;

  /// Minimum monthly commission in Toman (inclusive); null = no floor.
  final int? minCommission;

  /// When true, drivers without any recorded trip are dropped.
  final bool onlyWithTrip;

  const FleetFilters({
    this.city,
    this.segment,
    this.churnState,
    this.risk,
    this.activityStage,
    this.mainNeed,
    this.scoreMin = 0,
    this.scoreMax = 100,
    this.idleBucket,
    this.minRides,
    this.minCommission,
    this.onlyWithTrip = false,
  });

  static const FleetFilters empty = FleetFilters();

  /// Neutral state: nothing constrained.
  bool get isActive => activeCount > 0;

  /// How many individual constraints are set (for the filter badge).
  int get activeCount {
    var n = 0;
    if (city != null) n++;
    if (segment != null) n++;
    if (churnState != null) n++;
    if (risk != null) n++;
    if (activityStage != null) n++;
    if (mainNeed != null) n++;
    if (scoreMin > 0 || scoreMax < 100) n++;
    if (idleBucket != null) n++;
    if (minRides != null) n++;
    if (minCommission != null) n++;
    if (onlyWithTrip) n++;
    return n;
  }

  /// Returns a copy; passing null clears a categorical field (they have
  /// no "unset" sentinel). [clearIdleBucket] explicitly resets the bucket.
  FleetFilters copyWith({
    String? city,
    String? segment,
    String? churnState,
    String? risk,
    String? activityStage,
    String? mainNeed,
    double? scoreMin,
    double? scoreMax,
    String? idleBucket,
    int? minRides,
    int? minCommission,
    bool? onlyWithTrip,
    bool clearIdleBucket = false,
  }) {
    return FleetFilters(
      city: city,
      segment: segment,
      churnState: churnState,
      risk: risk,
      activityStage: activityStage,
      mainNeed: mainNeed,
      scoreMin: scoreMin ?? this.scoreMin,
      scoreMax: scoreMax ?? this.scoreMax,
      idleBucket: clearIdleBucket ? null : (idleBucket ?? this.idleBucket),
      minRides: minRides ?? this.minRides,
      minCommission: minCommission ?? this.minCommission,
      onlyWithTrip: onlyWithTrip ?? this.onlyWithTrip,
    );
  }
}

/// Free-text search: matches driver id, city, risk, churn state, segment,
/// main need and the driver's ML-chosen offer name (all case-insensitive).
bool fleetMatchesQuery(FleetSnapshotSummary s, String query,
    {String? mlOfferName}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return s.driverId.toString().contains(q) ||
      s.city.toLowerCase().contains(q) ||
      s.risk.toLowerCase().contains(q) ||
      s.churnState.toLowerCase().contains(q) ||
      s.segment.toLowerCase().contains(q) ||
      (s.mainNeed ?? '').toLowerCase().contains(q) ||
      (mlOfferName ?? '').toLowerCase().contains(q);
}

bool _matchesFilters(FleetSnapshotSummary s, FleetFilters f) {
  if (f.city != null && s.city != f.city) return false;
  if (f.segment != null && s.segment != f.segment) return false;
  if (f.churnState != null && s.churnState != f.churnState) return false;
  if (f.risk != null && s.risk != f.risk) return false;
  if (f.activityStage != null && s.activityStage != f.activityStage) {
    return false;
  }
  if (f.mainNeed != null && s.mainNeed != f.mainNeed) return false;
  final score = s.score.toDouble();
  if (score < f.scoreMin || score > f.scoreMax) return false;
  final days = s.daysSinceLastTrip;
  if (f.onlyWithTrip && days == null) return false;
  if (f.idleBucket != null) {
    if (days == null) return false;
    if (!fleetIdleBuckets[f.idleBucket]!(days)) return false;
  }
  if (f.minRides != null && (s.ridesLast30d ?? 0) < f.minRides!) return false;
  if (f.minCommission != null &&
      (s.commissionMonthly ?? 0) < f.minCommission!) {
    return false;
  }
  return true;
}

/// Filter [source] by [query] and [filters]; the input list is untouched.
///
/// [mlOffers] maps driverId → the ML-chosen offer name for that driver
/// (from GET /api/ml/fleet-offers/); when given, the free-text search
/// also matches offer names.
List<FleetSnapshotSummary> applyFleetFilters(
  List<FleetSnapshotSummary> source,
  String query,
  FleetFilters filters, {
  Map<int, String>? mlOffers,
}) {
  return source
      .where((s) => fleetMatchesQuery(
            s,
            query,
            mlOfferName: mlOffers?[s.driverId],
          ) &&
          _matchesFilters(s, filters))
      .toList();
}

int? _sortValue(FleetSnapshotSummary s, FleetSortKey key) => switch (key) {
      FleetSortKey.driverId => s.driverId,
      FleetSortKey.riskScore => s.score,
      FleetSortKey.daysIdle => s.daysSinceLastTrip,
      FleetSortKey.rides30 => s.ridesLast30d,
      FleetSortKey.commission => s.commissionMonthly,
    };

/// Sort [list] in place. Rows without a value for the key (e.g. no
/// recorded trip) always sink to the end regardless of direction, and
/// ties fall back to the driver id so the order is stable.
void sortFleetSummaries(
  List<FleetSnapshotSummary> list,
  FleetSortKey key,
  bool ascending,
) {
  list.sort((a, b) {
    final va = _sortValue(a, key);
    final vb = _sortValue(b, key);
    int result;
    if (va == null && vb == null) {
      result = 0;
    } else if (va == null) {
      return 1; // missing values always last
    } else if (vb == null) {
      return -1;
    } else {
      result = ascending ? va.compareTo(vb) : vb.compareTo(va);
    }
    return result != 0 ? result : a.driverId.compareTo(b.driverId);
  });
}
