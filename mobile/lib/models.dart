/// Typed API models for the DriverOS driver-facing API (v1).
///
/// Contracts mirror the Django backend serializers. Nullable fields
/// mean "not reported by the source" — never zero.
library;

/// Driver profile from GET /api/v1/drivers/me/.
class DriverProfile {
  final String driverRef;
  final String city;
  final String serviceRegion;
  final String accountStatus;
  final String activityStatus;
  final String preferredLocale;
  final String timeZone;

  const DriverProfile({
    required this.driverRef,
    required this.city,
    required this.serviceRegion,
    required this.accountStatus,
    required this.activityStatus,
    required this.preferredLocale,
    required this.timeZone,
  });

  factory DriverProfile.fromJson(Map<String, dynamic> json) => DriverProfile(
        driverRef: json['driver_ref'] as String? ?? '',
        city: json['city'] as String? ?? '',
        serviceRegion: json['service_region'] as String? ?? '',
        accountStatus: json['account_status'] as String? ?? '',
        activityStatus: json['activity_status'] as String? ?? '',
        preferredLocale: json['preferred_locale'] as String? ?? '',
        timeZone: json['time_zone'] as String? ?? 'UTC',
      );
}

/// Activity summary from GET /api/v1/activity/summary/.
class ActivitySummary {
  final DateTime periodStart;
  final DateTime periodEnd;
  final int completedTrips;
  final int activeDays;
  final DateTime? lastTripDate;
  final int? daysSinceLastTrip;
  final int? onlineMinutes;
  final bool hasMissingComponents;

  const ActivitySummary({
    required this.periodStart,
    required this.periodEnd,
    required this.completedTrips,
    required this.activeDays,
    this.lastTripDate,
    this.daysSinceLastTrip,
    this.onlineMinutes,
    required this.hasMissingComponents,
  });

  factory ActivitySummary.fromJson(Map<String, dynamic> json) =>
      ActivitySummary(
        periodStart: DateTime.parse(json['period_start'] as String),
        periodEnd: DateTime.parse(json['period_end'] as String),
        completedTrips: (json['completed_trips'] as num?)?.toInt() ?? 0,
        activeDays: (json['active_days'] as num?)?.toInt() ?? 0,
        lastTripDate: json['last_trip_date'] != null
            ? DateTime.parse(json['last_trip_date'] as String)
            : null,
        daysSinceLastTrip:
            (json['days_since_last_trip'] as num?)?.toInt(),
        onlineMinutes: (json['online_minutes'] as num?)?.toInt(),
        hasMissingComponents:
            (json['has_missing_components'] as bool?) ?? false,
      );
}

/// Earnings summary from GET /api/v1/earnings/summary/.
///
/// Null monetary components mean "not reported"; the client must
/// display an explicit unavailable state, not zero.
class EarningsSummary {
  final DateTime periodStart;
  final DateTime periodEnd;
  final String currency;
  final String? grossFares;
  final String? commissions;
  final String? otherDeductions;
  final String? bonuses;
  final String? fuelCost;
  final String? maintenanceCost;
  final String? estimatedDriverNet;
  final bool isEstimated;
  final bool hasMissingComponents;

  const EarningsSummary({
    required this.periodStart,
    required this.periodEnd,
    required this.currency,
    this.grossFares,
    this.commissions,
    this.otherDeductions,
    this.bonuses,
    this.fuelCost,
    this.maintenanceCost,
    this.estimatedDriverNet,
    required this.isEstimated,
    required this.hasMissingComponents,
  });

  factory EarningsSummary.fromJson(Map<String, dynamic> json) =>
      EarningsSummary(
        periodStart: DateTime.parse(json['period_start'] as String),
        periodEnd: DateTime.parse(json['period_end'] as String),
        currency: json['currency'] as String? ?? 'IRR',
        grossFares: json['gross_fares'] as String?,
        commissions: json['commissions'] as String?,
        otherDeductions: json['other_deductions'] as String?,
        bonuses: json['bonuses'] as String?,
        fuelCost: json['fuel_cost'] as String?,
        maintenanceCost: json['maintenance_cost'] as String?,
        estimatedDriverNet: json['estimated_driver_net'] as String?,
        isEstimated: (json['is_estimated'] as bool?) ?? false,
        hasMissingComponents:
            (json['has_missing_components'] as bool?) ?? false,
      );
}

/// Incentive catalog entry (driver-facing fields only).
class Incentive {
  final String code;
  final String title;
  final String description;
  final String targetMetric;
  final String targetValue;
  final int measurementWindowDays;
  final DateTime deadlineAt;
  final String currency;
  final String status;

  const Incentive({
    required this.code,
    required this.title,
    required this.description,
    required this.targetMetric,
    required this.targetValue,
    required this.measurementWindowDays,
    required this.deadlineAt,
    required this.currency,
    required this.status,
  });

  factory Incentive.fromJson(Map<String, dynamic> json) => Incentive(
        code: json['code'] as String? ?? '',
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        targetMetric: json['target_metric'] as String? ?? '',
        targetValue: json['target_value']?.toString() ?? '0',
        measurementWindowDays:
            (json['measurement_window_days'] as num?)?.toInt() ?? 0,
        deadlineAt: json['deadline_at'] != null
            ? DateTime.parse(json['deadline_at'] as String)
            : DateTime.fromMillisecondsSinceEpoch(0),
        currency: json['currency'] as String? ?? 'IRR',
        status: json['status'] as String? ?? '',
      );
}

/// Driver offer with lifecycle status.
class DriverOffer {
  final int id;
  final Incentive incentive;
  final String status;
  final DateTime assignedAt;
  final DateTime? viewedAt;
  final DateTime? completedAt;
  final DateTime? closedAt;

  const DriverOffer({
    required this.id,
    required this.incentive,
    required this.status,
    required this.assignedAt,
    this.viewedAt,
    this.completedAt,
    this.closedAt,
  });

  factory DriverOffer.fromJson(Map<String, dynamic> json) => DriverOffer(
        id: (json['id'] as num).toInt(),
        incentive:
            Incentive.fromJson(json['incentive'] as Map<String, dynamic>),
        status: json['status'] as String? ?? '',
        assignedAt: json['assigned_at'] != null
            ? DateTime.parse(json['assigned_at'] as String)
            : DateTime.fromMillisecondsSinceEpoch(0),
        viewedAt: json['viewed_at'] != null
            ? DateTime.parse(json['viewed_at'] as String)
            : null,
        completedAt: json['completed_at'] != null
            ? DateTime.parse(json['completed_at'] as String)
            : null,
        closedAt: json['closed_at'] != null
            ? DateTime.parse(json['closed_at'] as String)
            : null,
      );
}

/// Explainable recommendation (daily action or growth plan).
class Recommendation {
  final int id;
  final String recommendationType;
  final String action;
  final String expectedBenefit;
  final String status;
  final DateTime createdAt;

  const Recommendation({
    required this.id,
    required this.recommendationType,
    required this.action,
    required this.expectedBenefit,
    required this.status,
    required this.createdAt,
  });

  factory Recommendation.fromJson(Map<String, dynamic> json) =>
      Recommendation(
        id: (json['id'] as num).toInt(),
        recommendationType:
            json['recommendation_type'] as String? ?? '',
        action: json['action'] as String? ?? '',
        expectedBenefit: json['expected_benefit'] as String? ?? '',
        status: json['status'] as String? ?? '',
        createdAt: json['created_at'] != null
            ? DateTime.parse(json['created_at'] as String)
            : DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// Driver directory entry for the staff inspection picker
/// (GET /api/v1/staff/drivers/).
class StaffDriver {
  final String driverRef;
  final String city;
  final String accountStatus;
  final String activityStatus;

  const StaffDriver({
    required this.driverRef,
    required this.city,
    required this.accountStatus,
    required this.activityStatus,
  });

  factory StaffDriver.fromJson(Map<String, dynamic> json) => StaffDriver(
        driverRef: json['driver_ref'] as String? ?? '',
        city: json['city'] as String? ?? '',
        accountStatus: json['account_status'] as String? ?? '',
        activityStatus: json['activity_status'] as String? ?? '',
      );
}

/// Churn/lifecycle status from GET /api/v1/segments/churn_status/.
class ChurnStatus {
  final String state;
  final int? daysSinceLastTrip;
  final int thresholdDays;
  final int warningDays;

  const ChurnStatus({
    required this.state,
    this.daysSinceLastTrip,
    required this.thresholdDays,
    required this.warningDays,
  });

  factory ChurnStatus.fromJson(Map<String, dynamic> json) => ChurnStatus(
        state: json['state'] as String? ?? 'healthy',
        daysSinceLastTrip: (json['days_since_last_trip'] as num?)?.toInt(),
        thresholdDays: (json['threshold_days'] as num?)?.toInt() ?? 14,
        warningDays: (json['warning_days'] as num?)?.toInt() ?? 4,
      );
}
