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

  /// Whether the driver has a linked login (they can be inspected with
  /// a real signed-in session end-to-end).
  final bool hasLogin;

  /// Where the row came from: 'dataset' (imported management dataset)
  /// or 'demo' (seeded demo data).
  final String? source;

  /// Whether the driver has an incentive plan (طرح تشویقی).
  final bool hasIncentive;

  /// Whether the driver has a growth plan (برنامه رشد).
  final bool hasGrowth;

  /// Driver net earnings over the last 30 days in Toman (from the
  /// dataset snapshot); null when unavailable.
  final int? netEarnings30d;

  /// Management-dataset snapshot id; the key that joins this row to the
  /// ML/LLM audit trail (GET /api/ml/driver-audit/?driver_id=...).
  final int? datasetId;

  /// ML churn-model layer (p, band, chosen offer); null when the driver
  /// is not part of the latest campaign simulation.
  final MlStaffInfo? ml;

  /// LLM agent layer (agent, chosen offer, token cost); null when no
  /// agent decision has been recorded for this driver.
  final LlmStaffInfo? llm;

  const StaffDriver({
    required this.driverRef,
    required this.city,
    required this.accountStatus,
    required this.activityStatus,
    this.hasLogin = false,
    this.source,
    this.hasIncentive = false,
    this.hasGrowth = false,
    this.netEarnings30d,
    this.datasetId,
    this.ml,
    this.llm,
  });

  factory StaffDriver.fromJson(Map<String, dynamic> json) => StaffDriver(
        driverRef: json['driver_ref'] as String? ?? '',
        city: json['city'] as String? ?? '',
        accountStatus: json['account_status'] as String? ?? '',
        activityStatus: json['activity_status'] as String? ?? '',
        hasLogin: json['has_login'] as bool? ?? false,
        source: json['source'] as String?,
        hasIncentive: json['has_incentive'] as bool? ?? false,
        hasGrowth: json['has_growth'] as bool? ?? false,
        netEarnings30d: (json['net_earnings_30d'] as num?)?.toInt(),
        datasetId: (json['dataset_id'] as num?)?.toInt(),
        ml: json['ml'] == null
            ? null
            : MlStaffInfo.fromJson(json['ml'] as Map<String, dynamic>),
        llm: json['llm'] == null
            ? null
            : LlmStaffInfo.fromJson(json['llm'] as Map<String, dynamic>),
      );
}

/// ML churn-model layer for one staff-directory row (from the ML engine's
/// latest campaign simulation, joined by the dataset snapshot id).
class MlStaffInfo {
  final double p;
  final String band;
  final String offerId;
  final String offerName;
  final int cost;
  final int value;
  final String pickedBy;

  const MlStaffInfo({
    required this.p,
    required this.band,
    required this.offerId,
    required this.offerName,
    required this.cost,
    required this.value,
    required this.pickedBy,
  });

  factory MlStaffInfo.fromJson(Map<String, dynamic> json) => MlStaffInfo(
        p: (json['p'] as num?)?.toDouble() ?? 0,
        band: json['band'] as String? ?? '',
        offerId: json['offer_id'] as String? ?? '',
        offerName: json['offer_name'] as String? ?? '',
        cost: (json['cost'] as num?)?.toInt() ?? 0,
        value: (json['value'] as num?)?.toInt() ?? 0,
        pickedBy: json['picked_by'] as String? ?? 'rule',
      );
}

/// LLM agent layer for one staff-directory row (the agent's latest
/// recorded decision for that driver, with its token cost).
class LlmStaffInfo {
  final String agent;
  final String offer;
  final int cost;
  final bool guardOk;
  final bool simulated;
  final int? totalTokens;

  const LlmStaffInfo({
    required this.agent,
    required this.offer,
    required this.cost,
    required this.guardOk,
    required this.simulated,
    this.totalTokens,
  });

  factory LlmStaffInfo.fromJson(Map<String, dynamic> json) => LlmStaffInfo(
        agent: json['agent'] as String? ?? '',
        offer: json['offer'] as String? ?? '',
        cost: (json['cost'] as num?)?.toInt() ?? 0,
        guardOk: json['guard_ok'] as bool? ?? false,
        simulated: json['simulated'] as bool? ?? false,
        totalTokens: (json['total_tokens'] as num?)?.toInt(),
      );
}

/// The complete ML/LLM action trail for one driver
/// (GET /api/ml/driver-audit/?driver_id=...): the active model, this
/// driver's churn score, and every simulation assignment and agent
/// decision recorded for them, newest first.
class DriverAudit {
  final int driverId;
  final Map<String, dynamic> driver;
  final Map<String, dynamic>? model;
  final Map<String, dynamic>? score;
  final List<Map<String, dynamic>> actions;

  const DriverAudit({
    required this.driverId,
    required this.driver,
    this.model,
    this.score,
    required this.actions,
  });

  factory DriverAudit.fromJson(Map<String, dynamic> json) => DriverAudit(
        driverId: (json['driver_id'] as num?)?.toInt() ?? 0,
        driver: json['driver'] as Map<String, dynamic>? ?? const {},
        model: json['model'] as Map<String, dynamic>?,
        score: json['score'] as Map<String, dynamic>?,
        actions: ((json['actions'] as List<dynamic>?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map<String, dynamic>))
            .toList(),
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

/// Fleet snapshot summary from GET /api/fleet/snapshots/.
///
/// One entry per driver in the imported management dataset; the full
/// per-driver document is fetched separately via [ApiClient.fetchDriverSnapshot]
/// (GET /api/fleet/snapshots/`<id>`/).
/// ML-chosen retention offer for one driver, served by the DriverOS
/// ML engine (GET /api/ml/fleet-offers/) from the latest simulation.
class MlFleetOffer {
  final int driverId;
  final double p;
  final String offerId;
  final String offerName;
  final int cost;
  final int value;
  final String pickedBy;
  final int simId;

  const MlFleetOffer({
    required this.driverId,
    required this.p,
    required this.offerId,
    required this.offerName,
    required this.cost,
    required this.value,
    required this.pickedBy,
    required this.simId,
  });

  factory MlFleetOffer.fromJson(Map<String, dynamic> json) => MlFleetOffer(
        driverId: (json['driver_id'] as num?)?.toInt() ?? 0,
        p: (json['p'] as num?)?.toDouble() ?? 0,
        offerId: json['offer_id'] as String? ?? '',
        offerName: json['offer_name'] as String? ?? '',
        cost: (json['cost'] as num?)?.toInt() ?? 0,
        value: (json['value'] as num?)?.toInt() ?? 0,
        pickedBy: json['picked_by'] as String? ?? 'rule',
        simId: (json['sim_id'] as num?)?.toInt() ?? 0,
      );
}

class FleetSnapshotSummary {
  final int driverId;
  final String city;
  final String risk;
  final String churnState;
  final String activityStage;
  final int score;
  final int? daysSinceLastTrip;
  final String segment;
  final String? mainNeed;
  final int? ridesLast30d;
  final int? prevRides30d;
  final int? commissionMonthly;
  final int? daysToChurnLine;
  final String? dataQuality;
  final DateTime? importedAt;

  const FleetSnapshotSummary({
    required this.driverId,
    required this.city,
    required this.risk,
    required this.churnState,
    required this.activityStage,
    required this.score,
    this.daysSinceLastTrip,
    required this.segment,
    this.mainNeed,
    this.ridesLast30d,
    this.prevRides30d,
    this.commissionMonthly,
    this.daysToChurnLine,
    this.dataQuality,
    this.importedAt,
  });

  factory FleetSnapshotSummary.fromJson(Map<String, dynamic> json) =>
      FleetSnapshotSummary(
        driverId: (json['driver_id'] as num?)?.toInt() ?? 0,
        city: json['city'] as String? ?? '',
        risk: json['risk'] as String? ?? '',
        churnState: json['churn_state'] as String? ?? '',
        activityStage: json['activity_stage'] as String? ?? '',
        score: (json['score'] as num?)?.toInt() ?? 0,
        daysSinceLastTrip: (json['days_since_last_trip'] as num?)?.toInt(),
        segment: json['segment'] as String? ?? '',
        mainNeed: json['main_need'] as String?,
        ridesLast30d: (json['rides_last_30d'] as num?)?.toInt(),
        prevRides30d: (json['prev_rides_30d'] as num?)?.toInt(),
        commissionMonthly: (json['commission_monthly'] as num?)?.toInt(),
        daysToChurnLine: (json['days_to_churn_line'] as num?)?.toInt(),
        dataQuality: json['data_quality'] as String?,
        importedAt: json['imported_at'] != null
            ? DateTime.tryParse(json['imported_at'] as String)
            : null,
      );
}

/// Full per-driver dataset document from GET /api/fleet/snapshots/`<id>`/.
///
/// The backend stores the management dataset verbatim (the same compact
/// field names the operations dashboard uses), so this model wraps the
/// raw document and exposes typed getters for the fields the app shows.
class DriverSnapshot {
  final int driverId;
  final Map<String, dynamic> data;

  const DriverSnapshot({required this.driverId, required this.data});

  factory DriverSnapshot.fromJson(Map<String, dynamic> json) => DriverSnapshot(
        driverId: (json['driver_id'] as num?)?.toInt() ?? 0,
        data: (json['data'] as Map<String, dynamic>?) ?? const {},
      );

  // Typed views over the compact dataset field names.

  String get city => data['city'] as String? ?? '';
  String get risk => data['risk'] as String? ?? '';
  String get churnState => data['cs'] as String? ?? '';
  String get activityStage => data['st'] as String? ?? '';
  String get segment => data['seg'] as String? ?? '';
  int get score => (data['score'] as num?)?.toInt() ?? 0;
  int get daysSinceLastTrip => (data['last'] as num?)?.toInt() ?? 0;
  int get daysTo14dLine => (data['to14'] as num?)?.toInt() ?? 0;
  int get ridesLast30 => (data['r30'] as num?)?.toInt() ?? 0;
  int get ridesPrev30 => (data['rp30'] as num?)?.toInt() ?? 0;
  int get commission => (data['comm'] as num?)?.toInt() ?? 0;
  int get netIncome => (data['net'] as num?)?.toInt() ?? 0;
  String get recommendedAction => data['rec'] as String? ?? '';
  String get campaign => data['camp'] as String? ?? '';
  String get funnelStage => data['fun'] as String? ?? '';
  String get dataQuality => data['dq'] as String? ?? '';

  /// Rides per week for the last 8 weeks (dataset order, oldest first).
  List<int> get weeklyRides =>
      ((data['wk'] as List<dynamic>?) ?? const [])
          .map((e) => (e as num?)?.toInt() ?? 0)
          .toList();

  /// Journey stage per week, matching [weeklyRides].
  List<String> get weeklyStages =>
      ((data['wst'] as List<dynamic>?) ?? const [])
          .map((e) => e as String? ?? '')
          .toList();

  /// Pain points: [type, severity, source, date] rows.
  List<List<dynamic>> get painPoints =>
      ((data['pain'] as List<dynamic>?) ?? const [])
          .whereType<List<dynamic>>()
          .toList();

  /// Recorded churn reasons: [reason, evidence] rows.
  List<List<dynamic>> get churnReasons =>
      ((data['why'] as List<dynamic>?) ?? const [])
          .whereType<List<dynamic>>()
          .toList();

  /// Support tickets: [reason, date, outcome, repeatCount] rows.
  List<List<dynamic>> get tickets =>
      ((data['tix'] as List<dynamic>?) ?? const [])
          .whereType<List<dynamic>>()
          .toList();
}
