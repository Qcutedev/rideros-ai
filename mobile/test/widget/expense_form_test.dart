import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideros_ai/app/router.dart';
import 'package:rideros_ai/core/errors/app_failure.dart';
import 'package:rideros_ai/features/profit/domain/profit_records.dart';
import 'package:rideros_ai/features/profit/presentation/expense_form_screen.dart';
import 'package:rideros_ai/features/vehicle/domain/vehicle_summary.dart';

import '../helpers/fakes.dart';
import '../helpers/profit_fakes.dart';
import '../helpers/pump.dart';

void main() {
  late ProfitFakes profit;

  setUp(() => profit = ProfitFakes());

  Future<void> open(
    WidgetTester tester, {
    String? id,
    ExpenseCategory? initialCategory,
  }) => pushScreen(
    tester,
    pattern: id == null ? Routes.expenseNew : Routes.expenseEditPattern,
    location: id == null ? Routes.expenseNew : Routes.expenseEdit(id),
    screen: ExpenseFormScreen(id: id, initialCategory: initialCategory),
    overrides: fakeRepositories(FakeAuthRepository(), null, profit),
  );

  Future<void> pickCategory(WidgetTester tester, String label) async {
    await tapKey(tester, 'expense.category');
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('category and amount are required', (tester) async {
    await open(tester);
    await tapKey(tester, 'expense.submit');
    expect(find.text(t.validationRequired), findsNWidgets(2));
    expect(profit.expenses.calls, isEmpty);
  });

  testWidgets('description longer than 500 is cut at the limit', (
    tester,
  ) async {
    await open(tester);
    await pickCategory(tester, t.expenseCategoryOther);
    await enter(tester, 'expense.amount', '10');
    await enter(tester, 'expense.description', 'y' * 600);
    await tapKey(tester, 'expense.submit');
    expect(profit.expenses.lastInput!.description, hasLength(500));
  });

  testWidgets('create sends category, amount and description', (tester) async {
    await open(tester);
    await pickCategory(tester, t.expenseCategoryFuel);
    await enter(tester, 'expense.amount', '150.75');
    await enter(tester, 'expense.description', ' PTT ');
    await tapKey(tester, 'expense.submit');

    final input = profit.expenses.lastInput!;
    expect(input.category, ExpenseCategory.fuel);
    expect(input.amount, d('150.75'));
    expect(input.description, 'PTT');
    expect(input.occurredOn, DateTime.utc(2026, 11, 10));
    expect(find.text('route:${Routes.home}'), findsOneWidget);
  });

  testWidgets('server failure banner', (tester) async {
    // No connection queues the record instead (offline_queue_test.dart).
    profit.expenses.saveError = const ApiFailure(
      statusCode: 500,
      code: 'internal_error',
    );
    await open(tester);
    await pickCategory(tester, t.expenseCategoryMaintenance);
    await enter(tester, 'expense.amount', '300');
    await tapKey(tester, 'expense.submit');
    expect(find.text(t.failureServer), findsOneWidget);
    expect(find.byType(ExpenseFormScreen), findsOneWidget);
  });

  testWidgets('edit prefills, changes category, deletes', (tester) async {
    final existing = profit.expenses.add(
      ExpenseInput(
        occurredOn: DateTime.utc(2026, 11, 1),
        category: ExpenseCategory.fuel,
        amount: d('120.00'),
      ),
    );
    await open(tester, id: existing.id);
    expect(find.text(t.expenseEditTitle), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.text(t.expenseCategoryFuel), findsOneWidget);

    await pickCategory(tester, t.expenseCategoryDepreciation);
    await tapKey(tester, 'expense.submit');
    expect(profit.expenses.calls.last, 'update:${existing.id}');
    expect(profit.expenses.lastInput!.category, ExpenseCategory.depreciation);
  });

  testWidgets('delete after confirming', (tester) async {
    final existing = profit.expenses.add(
      ExpenseInput(
        occurredOn: DateTime.utc(2026, 11, 1),
        category: ExpenseCategory.other,
        amount: d('5'),
      ),
    );
    await open(tester, id: existing.id);
    await tapKey(tester, 'expense.delete');
    await tapKey(tester, 'confirm.delete');
    expect(profit.expenses.items, isEmpty);
    expect(find.text(t.recordDeleted), findsOneWidget);
  });

  testWidgets('a failed delete stays on the form with the reason', (
    tester,
  ) async {
    final existing = profit.expenses.add(
      ExpenseInput(
        occurredOn: DateTime.utc(2026, 11, 1),
        category: ExpenseCategory.other,
        amount: d('5'),
      ),
    );
    profit.expenses.deleteError = const ApiFailure(
      statusCode: 404,
      code: 'expense_not_found',
    );
    await open(tester, id: existing.id);
    await tapKey(tester, 'expense.delete');
    await tapKey(tester, 'confirm.delete');
    expect(find.text(t.failureNotFound), findsOneWidget);
    expect(find.byType(ExpenseFormScreen), findsOneWidget);
  });

  group('fuel quantity and odometer', () {
    Finder field(String key) => find.byKey(Key(key));

    testWidgets('only fuel shows them, with the latest reading as a hint', (
      tester,
    ) async {
      profit.vehicle.result = vehicleSummary(
        latestOdometerKm: '12345.0',
        latestOdometerOn: DateTime.utc(2026, 11, 8),
      );
      await open(tester);
      expect(field('expense.quantity'), findsNothing);
      expect(profit.vehicle.fetches, 0); // not fetched for other categories

      await pickCategory(tester, t.expenseCategoryFuel);
      expect(find.text(t.expenseQuantityLiter), findsOneWidget);
      expect(
        find.text(t.expenseOdometerLatest('12,345', '8 พ.ย.')),
        findsOneWidget,
      );
      await enter(tester, 'expense.amount', '120');
      await enter(tester, 'expense.quantity', '3.25');
      await enter(tester, 'expense.odometer', '12480.5');
      await tapKey(tester, 'expense.submit');

      final input = profit.expenses.lastInput!;
      expect((input.quantity, input.odometerKm), (d('3.25'), d('12480.5')));
    });

    testWidgets('they are optional and validated', (tester) async {
      await open(tester, initialCategory: ExpenseCategory.fuel);
      expect(
        find.text(t.expenseOdometerHelper),
        findsOneWidget,
      ); // no reading yet
      await enter(tester, 'expense.amount', '120');
      await enter(tester, 'expense.quantity', '0');
      await enter(tester, 'expense.odometer', '100.25');
      await tapKey(tester, 'expense.submit');
      expect(find.text(t.validationNumberMustBePositive), findsOneWidget);
      expect(find.text(t.validationNumberTooManyDecimals(1)), findsOneWidget);
      expect(profit.expenses.calls, isEmpty);

      await enter(tester, 'expense.quantity', '');
      await enter(tester, 'expense.odometer', '');
      await tapKey(tester, 'expense.submit');
      final input = profit.expenses.lastInput!;
      expect(input.category, ExpenseCategory.fuel);
      expect((input.quantity, input.odometerKm), (null, null));
    });

    testWidgets('an EV fills kWh', (tester) async {
      profit.vehicle.result = vehicleSummary(fuelUnit: FuelUnit.kwh);
      await open(tester, initialCategory: ExpenseCategory.fuel);
      expect(find.text(t.expenseQuantityKwh), findsOneWidget);
    });

    testWidgets('a bicycle has no fuel fields', (tester) async {
      profit.vehicle.result = vehicleSummary(
        fuelUnit: null,
        measuredStatus: MeasuredStatus.notApplicable,
      );
      await open(tester, initialCategory: ExpenseCategory.fuel);
      expect(field('expense.quantity'), findsNothing);
      expect(field('expense.odometer'), findsNothing);
    });

    testWidgets('offline: shown in litres without a hint', (tester) async {
      profit.vehicle.error = const NetworkFailure();
      await open(tester, initialCategory: ExpenseCategory.fuel);
      expect(find.text(t.expenseQuantityLiter), findsOneWidget);
      expect(find.text(t.expenseOdometerHelper), findsOneWidget);
    });

    testWidgets('moving a fuel record to another category clears them', (
      tester,
    ) async {
      final existing = profit.expenses.add(
        ExpenseInput(
          occurredOn: DateTime.utc(2026, 11, 1),
          category: ExpenseCategory.fuel,
          amount: d('120'),
          quantity: d('3'),
          odometerKm: d('5000'),
        ),
      );
      await open(tester, id: existing.id);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('5000'), findsOneWidget);

      await pickCategory(tester, t.expenseCategoryMaintenance);
      expect(field('expense.odometer'), findsNothing);
      await tapKey(tester, 'expense.submit');
      final input = profit.expenses.lastInput!;
      expect(input.category, ExpenseCategory.maintenance);
      expect((input.quantity, input.odometerKm), (null, null));
    });

    testWidgets('a bicycle record that has readings keeps them editable', (
      tester,
    ) async {
      profit.vehicle.result = vehicleSummary(fuelUnit: null);
      final existing = profit.expenses.add(
        ExpenseInput(
          occurredOn: DateTime.utc(2026, 11, 1),
          category: ExpenseCategory.fuel,
          amount: d('120'),
          odometerKm: d('5000'),
        ),
      );
      await open(tester, id: existing.id);
      expect(field('expense.odometer'), findsOneWidget);
    });

    testWidgets('a reading out of date order shows why', (tester) async {
      profit.expenses.saveError = const ApiFailure(
        statusCode: 422,
        code: ApiErrorCode.odometerOutOfOrder,
      );
      await open(tester, initialCategory: ExpenseCategory.fuel);
      await enter(tester, 'expense.amount', '120');
      await enter(tester, 'expense.odometer', '100');
      await tapKey(tester, 'expense.submit');
      expect(find.text(t.failureOdometerOutOfOrder), findsOneWidget);
      expect(find.byType(ExpenseFormScreen), findsOneWidget);
    });
  });
}
