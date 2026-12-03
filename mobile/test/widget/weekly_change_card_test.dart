import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideros_ai/app/router.dart';
import 'package:rideros_ai/app/theme/app_theme.dart';
import 'package:rideros_ai/core/errors/app_failure.dart';
import 'package:rideros_ai/core/widgets/status_views.dart';
import 'package:rideros_ai/features/profit/domain/profit_records.dart';
import 'package:rideros_ai/features/profit/domain/weekly_change.dart';
import 'package:rideros_ai/features/profit/presentation/true_profit_screen.dart';
import 'package:rideros_ai/features/profit/presentation/widgets/weekly_change_card.dart';

import '../helpers/fakes.dart';
import '../helpers/profit_fakes.dart';
import '../helpers/pump.dart';

void main() {
  late ProfitFakes profit;

  setUp(() => profit = ProfitFakes());

  List<Override> overrides() => fakeRepositories(
    FakeAuthRepository()..restoreUser = testUser,
    FakeRiderProfileRepository(configured: true),
    profit,
  );

  Future<void> pumpCard(WidgetTester tester, {bool settle = true}) =>
      pumpScreen(
        tester,
        path: Routes.profit,
        screen: const Scaffold(
          body: SingleChildScrollView(child: WeeklyChangeCard()),
        ),
        overrides: overrides(),
        settle: settle,
      );

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  /// 30 h × ฿120 → 24 h × ฿125, fuel ฿500 → ฿700 (see the backend unit test).
  WeeklyChange dropped({
    bool partialWeek = false,
    List<SessionWithoutIncome> sessions = const [],
    int? sessionCount,
    List<DateTime> untimedDates = const [],
  }) => weeklyResult(
    partialWeek: partialWeek,
    change: '-800.00',
    previous: metrics(revenue: '3600.00', expenses: '500.00', hours: '30'),
    current: metrics(revenue: '3000.00', expenses: '700.00', hours: '24'),
    components: [
      changeLine(ChangeKind.hours, '-735.00', previous: '30', current: '24'),
      changeLine(
        ChangeKind.expense,
        '-200.00',
        category: ExpenseCategory.fuel,
        previous: '500.00',
        current: '700.00',
      ),
      changeLine(
        ChangeKind.revenuePerHour,
        '135.00',
        previous: '120.00',
        current: '125.00',
      ),
    ],
    sessions: sessions,
    sessionCount: sessionCount,
    untimedDates: untimedDates,
  );

  testWidgets('a drop split by reason, largest first', (tester) async {
    profit.profit.weeklyChangeResult = dropped();
    await pumpCard(tester);
    expect(text(tester, 'weekly.headline'), t.weeklyChangeDown('฿800.00'));
    expect(
      text(tester, 'weekly.net'),
      t.weeklyChangeFromTo('฿3,100.00', '฿2,300.00'),
    );
    expect(
      text(tester, 'weekly.against'),
      t.weeklyChangeAgainst('2 พ.ย. – 8 พ.ย. 2026'),
    );
    expect(find.text(t.weeklyChangeHours), findsOneWidget);
    expect(find.text(t.weeklyChangeHoursDetail('30', '24')), findsOneWidget);
    expect(text(tester, 'weekly.effect.0'), '-฿735.00');
    expect(
      find.text(t.weeklyChangeExpense(t.expenseCategoryFuel)),
      findsOneWidget,
    );
    expect(
      find.text(t.weeklyChangeFromTo('฿500.00', '฿700.00')),
      findsOneWidget,
    );
    expect(text(tester, 'weekly.effect.1'), '-฿200.00');
    expect(find.text(t.weeklyChangeRevenuePerHour), findsOneWidget);
    expect(text(tester, 'weekly.effect.2'), '+฿135.00');
    final colors = Theme.of(
      tester.element(find.byKey(const Key('weekly.effect.0'))),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const Key('weekly.effect.0')))
          .style
          ?.color,
      colors.colorScheme.error,
    );
    expect(find.byKey(const Key('weekly.unpaid')), findsNothing);
    expect(find.byKey(const Key('weekly.untimed')), findsNothing);
    expect(find.byKey(const Key('weekly.noHours')), findsNothing);
  });

  testWidgets('a rise, the running week and revenue as one line', (
    tester,
  ) async {
    profit.profit.weeklyChangeResult = weeklyResult(
      change: '600.00',
      noWorkingHours: true,
      current: metrics(revenue: '2600.00', hours: '10'),
      previous: metrics(revenue: '2000.00'),
      components: [
        changeLine(
          ChangeKind.revenue,
          '600.00',
          previous: '2000.00',
          current: '2600.00',
        ),
      ],
    );
    await pumpCard(tester);
    expect(text(tester, 'weekly.headline'), t.weeklyChangeUp('฿600.00'));
    expect(
      text(tester, 'weekly.against'),
      t.weeklyChangeAgainstPartial('2 พ.ย. – 3 พ.ย. 2026'),
    );
    expect(find.text(t.weeklyChangeRevenue), findsOneWidget);
    expect(text(tester, 'weekly.effect.0'), '+฿600.00');
    expect(find.text(t.weeklyChangeNoHoursNote), findsOneWidget);
  });

  testWidgets('no change in net profit', (tester) async {
    profit.profit.weeklyChangeResult = weeklyResult(
      status: WeeklyChangeStatus.ok,
      current: metrics(revenue: '500.00', hours: '5'),
      previous: metrics(revenue: '500.00', hours: '5'),
    );
    await pumpCard(tester);
    expect(text(tester, 'weekly.headline'), t.weeklyChangeSame);
    expect(find.byKey(const Key('weekly.line.0')), findsNothing);
  });

  testWidgets('a week without records is not explained', (tester) async {
    profit.profit.weeklyChangeResult = weeklyResult(
      missing: MissingWeek.previous,
    );
    await pumpCard(tester);
    expect(text(tester, 'weekly.insufficient'), t.weeklyChangeMissingPrevious);
    expect(find.byKey(const Key('weekly.headline')), findsNothing);
  });

  testWidgets('the current week or both weeks without records', (tester) async {
    profit.profit.weeklyChangeResult = weeklyResult(
      missing: MissingWeek.current,
      partialWeek: false,
    );
    await pumpCard(tester);
    expect(text(tester, 'weekly.insufficient'), t.weeklyChangeMissingCurrent);
  });

  testWidgets('both weeks without records', (tester) async {
    await pumpCard(tester);
    expect(text(tester, 'weekly.insufficient'), t.weeklyChangeMissingBoth);
  });

  testWidgets('a running week of one day shows one date', (tester) async {
    profit.profit.weeklyChangeResult = WeeklyChange(
      status: WeeklyChangeStatus.insufficientData,
      missing: MissingWeek.both,
      partialWeek: true,
      current: WeekFigures(
        startDate: DateTime.utc(2026, 11, 9),
        endDate: DateTime.utc(2026, 11, 9),
        metrics: metrics(),
      ),
      previous: WeekFigures(
        startDate: DateTime.utc(2026, 11, 2),
        endDate: DateTime.utc(2026, 11, 2),
        metrics: metrics(),
      ),
      netProfitChange: d('0'),
      currency: 'THB',
    );
    await pumpCard(tester);
    expect(
      text(tester, 'weekly.against'),
      t.weeklyChangeAgainstPartial('2 พ.ย. 2026'),
    );
  });

  testWidgets('gaps: sessions without income open a linked income form', (
    tester,
  ) async {
    profit.profit.weeklyChangeResult = dropped(
      sessions: [
        SessionWithoutIncome(
          id: 's2',
          startedAt: DateTime(2026, 11, 7, 22),
          endedAt: DateTime(2026, 11, 8, 1, 30),
        ),
        SessionWithoutIncome(
          id: 's1',
          startedAt: DateTime(2026, 11, 3, 18),
          endedAt: DateTime(2026, 11, 3, 20),
        ),
      ],
      sessionCount: 23,
      untimedDates: [DateTime.utc(2026, 11, 2), DateTime.utc(2026, 11, 6)],
    );
    await pumpCard(tester);
    expect(find.text(t.weeklyChangeUnpaidSessions(23)), findsOneWidget);
    expect(
      find.text(t.weeklyChangeUntimedIncome(2, '2 พ.ย., 6 พ.ย.')),
      findsOneWidget,
    );

    await tapKey(tester, 'weekly.addIncome');
    expect(find.text(t.weeklyChangeSheetTitle), findsOneWidget);
    expect(find.text(t.weeklyChangeSheetMore(2, 23)), findsOneWidget);
    expect(find.text('7 พ.ย. 2026'), findsOneWidget);
    expect(
      find.text('22:00 – ${t.sessionEndsNextDay('01:30')}'),
      findsOneWidget,
    );
    expect(find.text('18:00 – 20:00'), findsOneWidget);

    await tapKey(tester, 'weekly.session.s1');
    expect(find.text('route:/income/new?session=s1'), findsOneWidget);
    expect(find.byKey(const Key('weekly.sheet')), findsNothing);
  });

  testWidgets('the sheet lists every session when none is left out', (
    tester,
  ) async {
    profit.profit.weeklyChangeResult = weeklyResult(
      missing: MissingWeek.previous,
      sessions: [
        SessionWithoutIncome(
          id: 's1',
          startedAt: DateTime(2026, 11, 9, 9),
          endedAt: DateTime(2026, 11, 9, 11),
        ),
      ],
    );
    await pumpCard(tester);
    expect(find.text(t.weeklyChangeUnpaidSessions(1)), findsOneWidget);
    await tapKey(tester, 'weekly.addIncome');
    expect(find.byKey(const Key('weekly.sheetMore')), findsNothing);
  });

  testWidgets('loading skeleton, then an error banner', (tester) async {
    profit.profit
      ..gate = Completer<void>()
      ..weeklyChangeError = const NetworkFailure();
    await pumpCard(tester, settle: false);
    await tester.pump();
    expect(find.byType(SkeletonBox), findsOneWidget);
    profit.profit.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('weekly.error')), findsOneWidget);
  });

  testWidgets('readable in dark mode', (tester) async {
    profit.profit.weeklyChangeResult = dropped(
      sessions: [
        SessionWithoutIncome(
          id: 's1',
          startedAt: DateTime(2026, 11, 3, 18),
          endedAt: DateTime(2026, 11, 3, 20),
        ),
      ],
    );
    await pumpScreen(
      tester,
      path: Routes.profit,
      screen: Theme(
        data: AppTheme.dark,
        child: const Scaffold(
          body: SingleChildScrollView(child: WeeklyChangeCard()),
        ),
      ),
      overrides: overrides(),
    );
    expect(find.byKey(const Key('weekly.line.2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('on the TrueProfit screen', () {
    Future<void> pumpProfit(WidgetTester tester) => pumpScreen(
      tester,
      path: Routes.profit,
      screen: const TrueProfitScreen(),
      overrides: overrides(),
    );

    testWidgets('only in the week view, for the week on screen', (
      tester,
    ) async {
      profit.profit.weeklyChangeResult = dropped();
      await pumpProfit(tester);
      expect(find.byKey(const Key('profit.weekly')), findsNothing);
      expect(profit.profit.calls.where((c) => c.startsWith('weekly')), isEmpty);

      await tester.tap(find.text(t.periodWeek));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profit.weekly')), findsOneWidget);
      expect(profit.profit.calls, contains('weekly:-'));

      await tester.tap(find.text(t.periodMonth));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profit.weekly')), findsNothing);

      await tester.tap(find.text(t.periodWeek));
      await tester.pumpAndSettle();
      await tapKey(tester, 'profit.previous');
      expect(profit.profit.calls, contains('weekly:2026-11-08'));
      expect(find.byKey(const Key('profit.weekly')), findsOneWidget);
    });

    testWidgets('pull to refresh reloads the card', (tester) async {
      await pumpProfit(tester);
      await tester.tap(find.text(t.periodWeek));
      await tester.pumpAndSettle();
      final before = profit.profit.calls.where((c) => c == 'weekly:-').length;
      await tester.fling(
        find.byKey(const Key('profit.period')),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(
        profit.profit.calls.where((c) => c == 'weekly:-').length,
        before + 1,
      );
    });
  });
}
