import 'package:decimal/decimal.dart';

import '../../../core/utils/date_json.dart';

/// What the vehicle burns: the unit of an expense's `quantity`.
enum FuelUnit {
  liter,
  kwh;

  static FuelUnit? fromJson(String? value) => switch (value) {
    null => null,
    'liter' => liter,
    'kwh' => kwh,
    _ => throw FormatException('Unknown fuel unit: $value'),
  };
}

/// Whether the server could measure the fuel cost from the rider's fills.
enum MeasuredStatus {
  ok,

  /// Fewer than [VehicleSummary.minFills] fills with an odometer reading.
  notEnoughFills,

  /// Under [VehicleSummary.minDistanceKm] between the first and last reading.
  notEnoughDistance,

  /// A bicycle: nothing is filled, the cost is depreciation only.
  notApplicable;

  static MeasuredStatus fromJson(String value) => switch (value) {
    'ok' => ok,
    'not_enough_fills' => notEnoughFills,
    'not_enough_distance' => notEnoughDistance,
    'not_applicable' => notApplicable,
    _ => throw FormatException('Unknown measured status: $value'),
  };
}

enum FuelCostSource {
  measured,
  riderProfile;

  static FuelCostSource? fromJson(String? value) => switch (value) {
    null => null,
    'measured' => measured,
    'rider_profile' => riderProfile,
    _ => throw FormatException('Unknown fuel cost source: $value'),
  };
}

/// `GET /vehicle/summary`: the running cost of one more km (fuel + depreciation).
/// Fixed monthly costs are not part of it.
class VehicleSummary {
  const VehicleSummary({
    required this.fuelUnit,
    required this.windowDays,
    required this.minFills,
    required this.minDistanceKm,
    required this.fillCount,
    required this.distanceKm,
    required this.measuredStatus,
    required this.currency,
    this.latestOdometerKm,
    this.latestOdometerOn,
    this.kmPerUnit,
    this.fuelCostPerKm,
    this.fuelCostSource,
    this.depreciationPerKm,
    this.costPerKm,
  });

  factory VehicleSummary.fromJson(Map<String, dynamic> json) => VehicleSummary(
    fuelUnit: FuelUnit.fromJson(json['fuel_unit'] as String?),
    latestOdometerKm: _decimalOrNull(json['latest_odometer_km']),
    latestOdometerOn: switch (json['latest_odometer_on']) {
      final String value => parseIsoDate(value),
      _ => null,
    },
    windowDays: json['window_days'] as int,
    minFills: json['min_fills'] as int,
    minDistanceKm: json['min_distance_km'] as int,
    fillCount: json['fill_count'] as int,
    distanceKm: Decimal.parse(json['distance_km'] as String),
    measuredStatus: MeasuredStatus.fromJson(json['measured_status'] as String),
    kmPerUnit: _decimalOrNull(json['km_per_unit']),
    fuelCostPerKm: _decimalOrNull(json['fuel_cost_per_km']),
    fuelCostSource: FuelCostSource.fromJson(
      json['fuel_cost_source'] as String?,
    ),
    depreciationPerKm: _decimalOrNull(json['depreciation_per_km']),
    costPerKm: _decimalOrNull(json['cost_per_km']),
    currency: json['currency'] as String,
  );

  /// `null` for a bicycle (no fuel fields in the expense form).
  final FuelUnit? fuelUnit;

  /// Newest reading of any fuel record (hint in the expense form).
  final Decimal? latestOdometerKm;
  final DateTime? latestOdometerOn;
  final int windowDays;
  final int minFills;
  final int minDistanceKm;

  /// Fills in the window with an odometer reading.
  final int fillCount;

  /// Last minus first reading in the window.
  final Decimal distanceKm;
  final MeasuredStatus measuredStatus;

  /// Measured km per litre (kWh). `null` also when the status is ok but a fill
  /// after the first reading has no quantity.
  final Decimal? kmPerUnit;
  final Decimal? fuelCostPerKm;
  final FuelCostSource? fuelCostSource;

  /// From the rider profile.
  final Decimal? depreciationPerKm;

  /// fuel + depreciation; `null` while the fuel cost is unknown.
  final Decimal? costPerKm;
  final String currency;

  /// Fills with a reading still to record before the cost is measured.
  int get fillsMissing => fillCount >= minFills ? 0 : minFills - fillCount;

  /// Km still to ride between readings before the cost is measured.
  Decimal get distanceMissing {
    final missing = Decimal.fromInt(minDistanceKm) - distanceKm;
    return missing > Decimal.zero ? missing : Decimal.zero;
  }
}

Decimal? _decimalOrNull(Object? value) =>
    value == null ? null : Decimal.parse(value as String);
