import 'vehicle_summary.dart';

/// Every method throws an `AppFailure` on error.
abstract interface class VehicleRepository {
  Future<VehicleSummary> summary();
}
