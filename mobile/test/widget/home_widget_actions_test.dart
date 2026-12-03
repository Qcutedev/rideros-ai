import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideros_ai/app/app.dart';
import 'package:rideros_ai/app/early_links.dart';
import 'package:rideros_ai/core/platform/widget_storage.dart';
import 'package:rideros_ai/features/auth/presentation/login_screen.dart';
import 'package:rideros_ai/features/dashboard/presentation/home_screen.dart';
import 'package:rideros_ai/features/profile/domain/rider_profile.dart';
import 'package:rideros_ai/features/profit/data/shift_timer_store.dart';
import 'package:rideros_ai/features/profit/domain/shift_timer.dart';
import 'package:rideros_ai/features/profit/presentation/income_form_screen.dart';
import 'package:rideros_ai/features/profit/presentation/work_session_form_screen.dart';

import '../helpers/fakes.dart';
import '../helpers/file_bundle.dart';
import '../helpers/profit_fakes.dart';
import '../helpers/pump.dart';

final _profile = RiderProfile(
  vehicleType: VehicleType.motorcycle,
  fuelKmPerLiter: Decimal.parse('45.5'),
  timezone: 'Asia/Bangkok',
  isConfigured: true,
);

/// The whole app. A running clock never settles, so [settle] = false pumps a
/// few frames instead.
Future<void> _pumpApp(
  WidgetTester tester,
  List<Override> overrides, {
  bool settle = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        brandIntroEnabledProvider.overrideWithValue(false),
        ...overrides,
      ],
      retry: (retryCount, error) => null,
      child: DefaultAssetBundle(
        bundle: FileAssetBundle(),
        child: const RiderOsApp(),
      ),
    ),
  );
  settle ? await tester.pumpAndSettle() : await _pumpFrames(tester);
}

Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// What Android does when the app is in the background and the widget opens
/// it with a link (Flutter deep linking → `pushRouteInformation`).
Future<void> _openLink(
  WidgetTester tester,
  String link, {
  bool settle = true,
}) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    SystemChannels.navigation.codec.encodeMethodCall(
      MethodCall('pushRouteInformation', {'location': link, 'state': null}),
    ),
    (_) {},
  );
  settle ? await tester.pumpAndSettle() : await _pumpFrames(tester);
}

void main() {
  late FakeAuthRepository auth;
  late FakeRiderProfileRepository profiles;
  late ProfitFakes profit;
  final start = DateTime(2026, 11, 10, 9, 58, 41); // testNow is 14:07

  setUp(() {
    auth = FakeAuthRepository()..restoreUser = testUser;
    profiles = FakeRiderProfileRepository(configured: true, profile: _profile);
    profit = ProfitFakes();
  });

  List<Override> overrides() => fakeRepositories(auth, profiles, profit);

  /// What the widget leaves in the shared store.
  void stored(ShiftTimerState state) {
    final value = encodeShiftTimer(state);
    value == null
        ? profit.timer.entries.remove(testUser.id)
        : profit.timer.entries[testUser.id] = value;
  }

  testWidgets('the widget learns the signed-in rider', (tester) async {
    await _pumpApp(tester, overrides());
    expect(profit.widget.entries[WidgetKeys.userId], testUser.id);
    expect(profit.widget.refreshes, 1);
  });

  testWidgets('"+ รายได้": the income form over Home; Back returns to Home; '
      'the next tap opens it again', (tester) async {
    await _pumpApp(tester, overrides());

    await _openLink(tester, 'rideros://widget/income');
    expect(find.byType(IncomeFormScreen), findsOneWidget);
    expect(find.byKey(const Key('income.skip')), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(IncomeFormScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);

    await _openLink(tester, 'rideros://widget/income');
    expect(find.byType(IncomeFormScreen), findsOneWidget);
  });

  testWidgets('"หยุด": the timer stopped at the tap → session form → income '
      'form linked to it', (tester) async {
    stored(TimerRunning(start));
    await _pumpApp(tester, overrides(), settle: false);
    expect(find.byKey(const Key('timer.running')), findsOneWidget);

    // MainActivity stops the stored timer before the link reaches Flutter.
    stored(TimerStopped(start, DateTime(2026, 11, 10, 13, 30, 5)));
    await _openLink(tester, 'rideros://widget/stop', settle: false);
    await tester.pumpAndSettle();

    expect(find.byType(WorkSessionFormScreen), findsOneWidget);
    await tapKey(tester, 'session.submit');
    final saved = profit.sessions.lastInput!;
    expect(saved.startedAt, DateTime(2026, 11, 10, 9, 58));
    expect(saved.endedAt, DateTime(2026, 11, 10, 13, 30));
    expect(profit.timer.entries, isEmpty);

    expect(find.byType(IncomeFormScreen), findsOneWidget);
    expect(find.text(t.incomeForSession('09:58 – 13:30')), findsOneWidget);
    await tapKey(tester, 'income.skip');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(const Key('timer.idle')), findsOneWidget);
  });

  testWidgets('"บันทึกช่วงทำงาน" on a stopped widget opens the same flow', (
    tester,
  ) async {
    stored(TimerStopped(start, testNow()));
    await _pumpApp(tester, overrides());
    await _openLink(tester, 'rideros://widget/save-timer');
    expect(find.byType(WorkSessionFormScreen), findsOneWidget);
  });

  testWidgets('stopped under a minute: the same question as on Home', (
    tester,
  ) async {
    await _pumpApp(tester, overrides());
    stored(
      TimerStopped(testNow().subtract(const Duration(seconds: 30)), testNow()),
    );
    await _openLink(tester, 'rideros://widget/stop');
    expect(find.text(t.timerTooShortTitle), findsOneWidget);
    await tapKey(tester, 'timer.shortDiscard');
    expect(find.byKey(const Key('timer.idle')), findsOneWidget);
    expect(find.byType(WorkSessionFormScreen), findsNothing);
  });

  testWidgets('an old stop link never stops a timer running now', (
    tester,
  ) async {
    stored(TimerRunning(start));
    await _pumpApp(tester, overrides(), settle: false);
    await _openLink(tester, 'rideros://widget/stop', settle: false);
    expect(find.byType(WorkSessionFormScreen), findsNothing);
    expect(find.byKey(const Key('timer.running')), findsOneWidget);
    expect(
      profit.timer.entries[testUser.id],
      encodeShiftTimer(TimerRunning(start)),
    );
  });

  testWidgets('a save link with no timer just shows Home', (tester) async {
    await _pumpApp(tester, overrides());
    await _openLink(tester, 'rideros://widget/save-timer');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(WorkSessionFormScreen), findsNothing);
  });

  testWidgets('cold start from the widget: after the session is back, the '
      'form opens over Home', (tester) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        'rideros://widget/income';
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );
    await _pumpApp(tester, overrides());
    expect(find.byType(IncomeFormScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('process killed, activity kept: a link that arrives before the '
      'router exists is kept for it', (tester) async {
    final catcher = EarlyLinkCatcher()..attach();
    // Android recreates the activity, then hands over the widget's link at
    // once: before runApp has built the router.
    await _openLink(tester, 'rideros://widget/income', settle: false);
    await _pumpApp(tester, [
      ...overrides(),
      earlyLinkCatcherProvider.overrideWithValue(catcher),
    ]);
    expect(find.byType(IncomeFormScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    // Caught once; later links go straight to the router.
    expect(catcher.takeAndDetach(), isNull);
    await _openLink(tester, 'rideros://widget/income');
    expect(find.byType(IncomeFormScreen), findsOneWidget);
  });

  testWidgets('signed out: a widget link goes to login, nothing opens', (
    tester,
  ) async {
    auth.restoreUser = null;
    await _pumpApp(tester, overrides());
    await _openLink(tester, 'rideros://widget/income');
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(IncomeFormScreen), findsNothing);
    expect(profit.widget.entries.containsKey(WidgetKeys.userId), isFalse);
  });

  testWidgets('back in the foreground, Home shows the timer the widget '
      'started', (tester) async {
    await _pumpApp(tester, overrides());
    expect(find.byKey(const Key('timer.idle')), findsOneWidget);

    stored(TimerRunning(start));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpFrames(tester);
    expect(find.byKey(const Key('timer.running')), findsOneWidget);
    expect(find.text(t.timerStartedAt('09:58')), findsOneWidget);
  });
}
