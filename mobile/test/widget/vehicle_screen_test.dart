import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideros_ai/app/routes.dart';
import 'package:rideros_ai/core/errors/app_failure.dart';
import 'package:rideros_ai/features/profile/domain/rider_profile.dart';
import 'package:rideros_ai/features/vehicle/domain/vehicle_summary.dart';
import 'package:rideros_ai/features/vehicle/presentation/vehicle_screen.dart';

import '../helpers/fakes.dart';
import '../helpers/profit_fakes.dart';
import '../helpers/pump.dart';

final _profile = RiderProfile(
  vehicleType: VehicleType.motorcycle,
  fuelKmPerLiter: Decimal.parse('40'),
  fuelPricePerLiter: Decimal.parse('35'),
  depreciationPerKm: Decimal.parse('0.36'),
  dailyGoal: Decimal.parse('800'),
  isConfigured: true,
);

/// 4 fills over 300 km: ฿1.20/km fuel, 33.33 km/l.
VehicleSummary _measured({
  FuelUnit unit = FuelUnit.liter,
  String? kmPerUnit = '33.33',
  String? depreciation = '0.36',
  String cost = '1.56',
}) => vehicleSummary(
  fuelUnit: unit,
  measuredStatus: MeasuredStatus.ok,
  fillCount: 4,
  distanceKm: '300.0',
  latestOdometerKm: '10300.0',
  latestOdometerOn: DateTime.utc(2026, 11, 8),
  kmPerUnit: kmPerUnit,
  fuelCostPerKm: '1.20',
  fuelCostSource: FuelCostSource.measured,
  depreciationPerKm: depreciation,
  costPerKm: cost,
);

void main() {
  late ProfitFakes profit;
  late FakeRiderProfileRepository profiles;

  setUp(() {
    profit = ProfitFakes();
    profiles = FakeRiderProfileRepository(configured: true, profile: _profile);
  });

  Future<void> open(WidgetTester tester) => pumpScreen(
    tester,
    path: Routes.vehicle,
    screen: const VehicleScreen(),
    overrides: fakeRepositories(FakeAuthRepository(), profiles, profit),
  );

  Finder key(String value) => find.byKey(Key(value));

  testWidgets('measured: cost per km, the rule, the parts and km/l', (
    tester,
  ) async {
    profit.vehicle.result = _measured();
    await open(tester);

    expect(find.text(t.vehicleCostValue('฿1.56')), findsOneWidget);
    expect(find.text(t.vehicleCostLine('฿1.56')), findsOneWidget);
    expect(find.text(t.vehicleCostNote), findsOneWidget);
    expect(key('vehicle.noDepreciation'), findsNothing);
    expect(find.text(t.vehicleCostValue('฿1.20')), findsOneWidget);
    expect(find.text(t.vehicleSourceMeasured), findsOneWidget);
    expect(find.text(t.vehicleCostValue('฿0.36')), findsOneWidget);

    await scrollIntoView(tester, key('vehicle.addFill'));
    expect(find.text(t.vehicleEconomyLiter('33.33')), findsOneWidget);
    expect(find.text(t.badgeEstimate), findsOneWidget);
    expect(find.text(t.vehicleMeasuredFrom(4, '300')), findsOneWidget);
    expect(
      find.text(t.vehicleLatestOdometer('10,300', '8 พ.ย. 2026')),
      findsOneWidget,
    );
  });

  testWidgets('"use in profile" saves km/l and keeps the rest', (tester) async {
    profit.vehicle.result = _measured();
    await open(tester);
    await scrollAndTap(tester, 'vehicle.useInProfile');

    final saved = profiles.lastSaved!;
    expect(saved.fuelKmPerLiter, Decimal.parse('33.33'));
    expect(saved.fuelPricePerLiter, _profile.fuelPricePerLiter);
    expect(saved.depreciationPerKm, _profile.depreciationPerKm);
    expect(saved.dailyGoal, _profile.dailyGoal);
    expect(saved.vehicleType, VehicleType.motorcycle);
    expect(find.text(t.vehicleProfileUpdated), findsOneWidget);
    // The profile reloads and now holds the measured value.
    expect(key('vehicle.useInProfile'), findsNothing);
    expect(key('vehicle.matchesProfile'), findsOneWidget);
  });

  testWidgets('a failed profile save shows why and keeps the button', (
    tester,
  ) async {
    profit.vehicle.result = _measured();
    profiles.saveError = const NetworkFailure();
    await open(tester);
    await scrollAndTap(tester, 'vehicle.useInProfile');
    expect(find.text(t.failureNetwork), findsOneWidget);
    expect(key('vehicle.useInProfile'), findsOneWidget);
  });

  testWidgets('without quantities: cost only, no km/l and no button', (
    tester,
  ) async {
    profit.vehicle.result = _measured(kmPerUnit: null);
    await open(tester);
    await scrollIntoView(tester, key('vehicle.addFill'));
    expect(key('vehicle.missingQuantity'), findsOneWidget);
    expect(key('vehicle.economy'), findsNothing);
    expect(key('vehicle.useInProfile'), findsNothing);
  });

  testWidgets('an EV shows km/kWh and never writes it to the litre field', (
    tester,
  ) async {
    profit.vehicle.result = _measured(unit: FuelUnit.kwh);
    await open(tester);
    expect(find.text(t.vehicleFuelCostKwh), findsOneWidget);
    await scrollIntoView(tester, key('vehicle.addFill'));
    expect(find.text(t.vehicleEconomyKwh('33.33')), findsOneWidget);
    expect(key('vehicle.useInProfile'), findsNothing);
  });

  testWidgets('not enough fills: profile cost and how many fills are left', (
    tester,
  ) async {
    profit.vehicle.result = vehicleSummary(
      fillCount: 1,
      fuelCostPerKm: '0.88',
      fuelCostSource: FuelCostSource.riderProfile,
      costPerKm: '0.88',
    );
    await open(tester);
    expect(find.text(t.vehicleCostLine('฿0.88')), findsOneWidget);
    expect(key('vehicle.noDepreciation'), findsOneWidget);
    expect(find.text(t.vehicleSourceProfile), findsOneWidget);
    expect(find.text(t.vehicleNotSet), findsOneWidget); // depreciation
    await scrollIntoView(tester, key('vehicle.addFill'));
    expect(find.text(t.vehicleNeedFills(3)), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      key('vehicle.fillsProgress'),
    );
    expect(bar.value, closeTo(0.25, 0.001));
    expect(key('vehicle.latestOdometer'), findsNothing);
  });

  testWidgets('not enough distance: km still to ride', (tester) async {
    profit.vehicle.result = vehicleSummary(
      measuredStatus: MeasuredStatus.notEnoughDistance,
      fillCount: 4,
      distanceKm: '150.5',
    );
    await open(tester);
    await scrollIntoView(tester, key('vehicle.addFill'));
    expect(find.text(t.vehicleNeedDistance('49.5')), findsOneWidget);
    expect(key('vehicle.distanceProgress'), findsOneWidget);
  });

  testWidgets('unknown cost points to the profile', (tester) async {
    await open(tester);
    expect(key('vehicle.costUnknown'), findsOneWidget);
    expect(find.text(t.vehicleCostUnknownFuel), findsOneWidget);
    await tapKey(tester, 'vehicle.openProfile');
    expect(find.text('route:${Routes.riderProfile}'), findsOneWidget);
  });

  testWidgets('a bicycle: depreciation only, nothing to measure', (
    tester,
  ) async {
    profit.vehicle.result = vehicleSummary(
      fuelUnit: null,
      measuredStatus: MeasuredStatus.notApplicable,
      depreciationPerKm: '0.10',
      costPerKm: '0.10',
    );
    await open(tester);
    expect(find.text(t.vehicleCostLine('฿0.10')), findsOneWidget);
    expect(key('vehicle.fuelCost'), findsNothing);
    expect(key('vehicle.measured'), findsNothing);
    expect(key('vehicle.bicycle'), findsOneWidget);
  });

  testWidgets('a bicycle without depreciation asks for it', (tester) async {
    profit.vehicle.result = vehicleSummary(
      fuelUnit: null,
      measuredStatus: MeasuredStatus.notApplicable,
    );
    await open(tester);
    expect(find.text(t.vehicleCostUnknownBicycle), findsOneWidget);
  });

  testWidgets('"record a fill" opens the expense form on fuel', (tester) async {
    await open(tester);
    await scrollAndTap(tester, 'vehicle.addFill');
    expect(find.text('route:${Routes.expenseNew}'), findsOneWidget);
  });

  testWidgets('the depreciation row opens the profile form', (tester) async {
    profit.vehicle.result = _measured();
    await open(tester);
    await tapKey(tester, 'vehicle.depreciation');
    expect(find.text('route:${Routes.riderProfile}'), findsOneWidget);
  });

  testWidgets('a load error can be retried', (tester) async {
    profit.vehicle.error = const NetworkFailure();
    await open(tester);
    expect(find.text(t.failureNetwork), findsOneWidget);
    profit.vehicle.error = null;
    await tester.tap(find.text(t.commonRetry));
    await tester.pumpAndSettle();
    expect(key('vehicle.costUnknown'), findsOneWidget);
  });
}
