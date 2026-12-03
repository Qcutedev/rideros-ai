import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/presentation/submit_notifier.dart';
import '../../profile/data/rider_profile_repository_impl.dart';
import '../../profile/domain/rider_profile.dart';
import '../../profile/presentation/profile_providers.dart';
import '../../profit/presentation/profit_providers.dart';
import '../data/vehicle_repository_impl.dart';
import '../domain/vehicle_summary.dart';

/// `GET /vehicle/summary` for "My vehicle" and the hint in the fuel form. Reloads
/// after every record change; saving the rider profile bumps the same revision.
final vehicleSummaryProvider = FutureProvider.autoDispose<VehicleSummary>((
  ref,
) {
  ref.watch(profitDataRevisionProvider);
  return ref.watch(vehicleRepositoryProvider).summary();
});

/// "Use this in my profile": the measured km per litre replaces the profile's
/// (the rider taps it; nothing changes on its own). `PUT` replaces the whole
/// profile, so the other fields are sent back unchanged.
class MeasuredEconomyController extends SubmitNotifier {
  Future<bool> save(RiderProfile current, Decimal kmPerLiter) => run(() async {
    await ref
        .read(riderProfileRepositoryProvider)
        .save(
          RiderProfileInput.from(current).copyWith(fuelKmPerLiter: kmPerLiter),
        );
    ref.invalidate(riderProfileProvider);
  });
}

final measuredEconomyFormProvider =
    NotifierProvider.autoDispose<MeasuredEconomyController, AsyncValue<void>>(
      MeasuredEconomyController.new,
    );
