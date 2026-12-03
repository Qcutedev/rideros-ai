import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideros_ai/core/errors/app_failure.dart';
import 'package:rideros_ai/core/platform/widget_storage.dart';
import 'package:rideros_ai/core/utils/clock.dart';
import 'package:rideros_ai/features/auth/data/auth_repository_impl.dart';
import 'package:rideros_ai/features/auth/domain/session_state.dart';
import 'package:rideros_ai/features/auth/presentation/session_controller.dart';
import 'package:rideros_ai/features/dashboard/presentation/home_widget_sync.dart';
import 'package:rideros_ai/features/profile/data/rider_profile_repository_impl.dart';
import 'package:rideros_ai/features/profit/data/shift_timer_store.dart';
import 'package:rideros_ai/features/profit/domain/shift_timer.dart';
import 'package:rideros_ai/features/profit/presentation/shift_timer_controller.dart';

import '../../helpers/fakes.dart';
import '../../helpers/profit_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final start = DateTime.utc(2026, 11, 10, 3);
  final key = 'shift_timer.${testUser.id}';

  group('WidgetShiftTimerStore', () {
    late MemoryWidgetStorage widget;
    late MemoryShiftTimerStore legacy;
    late WidgetShiftTimerStore store;

    setUp(() {
      widget = MemoryWidgetStorage();
      legacy = MemoryShiftTimerStore();
      store = WidgetShiftTimerStore(widget, legacy: legacy);
    });

    test(
      'writes the same key and text the widget reads, then redraws it',
      () async {
        await store.write(testUser.id, TimerRunning(start));
        expect(widget.entries[key], '2026-11-10T03:00:00.000Z|');
        expect(widget.refreshes, 1);
        expect(await store.read(testUser.id), TimerRunning(start));

        await store.write(testUser.id, const TimerIdle());
        expect(widget.entries, isEmpty);
        expect(widget.refreshes, 2);
      },
    );

    test('reads what the widget wrote (milliseconds, from Kotlin)', () async {
      widget.entries[key] = '2026-11-10T03:00:00.000Z|2026-11-10T05:30:00.000Z';
      expect(
        await store.read(testUser.id),
        TimerStopped(start, start.add(const Duration(hours: 2, minutes: 30))),
      );
    });

    test('a timer from the older app moves over once, running on', () async {
      legacy.entries[testUser.id] = encodeShiftTimer(TimerRunning(start))!;
      expect(await store.read(testUser.id), TimerRunning(start));
      expect(widget.entries[key], encodeShiftTimer(TimerRunning(start)));
      expect(legacy.entries, isEmpty);
      expect(widget.refreshes, 1);
      // The widget's copy wins from now on.
      legacy.entries[testUser.id] = encodeShiftTimer(TimerRunning(testNow()))!;
      expect(await store.read(testUser.id), TimerRunning(start));
    });

    test('nothing anywhere is idle, and nothing is written', () async {
      expect(await store.read(testUser.id), const TimerIdle());
      expect(widget.entries, isEmpty);
      expect(legacy.writes, 0);
    });

    test('a widget that cannot be redrawn still keeps the timer', () async {
      widget.refreshError = PlatformException(code: 'gone');
      await store.write(testUser.id, TimerRunning(start));
      expect(widget.entries[key], isNotNull);
    });

    test(
      'a storage failure reaches the caller (the timer then reads idle)',
      () {
        widget.error = PlatformException(code: 'broken');
        expect(store.read(testUser.id), throwsA(isA<PlatformException>()));
      },
    );
  });

  group('MethodChannelWidgetStorage', () {
    const channel = MethodChannel('rideros/widget');
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'read' ? 'stored' : null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'read, write (null removes) and refresh go over rideros/widget',
      () async {
        const storage = MethodChannelWidgetStorage();
        expect(await storage.read('k'), 'stored');
        await storage.write('k', 'v');
        await storage.write('k', null);
        await storage.refresh();
        expect(calls.map((c) => c.method), [
          'read',
          'write',
          'write',
          'refresh',
        ]);
        expect(calls[0].arguments, {'key': 'k'});
        expect(calls[1].arguments, {'key': 'k', 'value': 'v'});
        expect(calls[2].arguments, {'key': 'k', 'value': null});
      },
    );

    test('Android has the widget; other platforms do not', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(
        ProviderContainer.test().read(widgetStorageProvider),
        isA<MethodChannelWidgetStorage>(),
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(ProviderContainer.test().read(widgetStorageProvider), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('app and widget together', () {
    late FakeAuthRepository auth;
    late FakeRiderProfileRepository profiles;
    late MemoryWidgetStorage widget;
    late MemoryShiftTimerStore timerStore;

    Future<ProviderContainer> launch({bool listenTimer = true}) async {
      final container = ProviderContainer.test(
        retry: (retryCount, error) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          riderProfileRepositoryProvider.overrideWithValue(profiles),
          widgetStorageProvider.overrideWithValue(widget),
          shiftTimerStoreProvider.overrideWithValue(timerStore),
          clockProvider.overrideWithValue(testNow),
        ],
      );
      container.listen(homeWidgetSyncProvider, (_, _) {});
      if (listenTimer) container.listen(shiftTimerProvider, (_, _) {});
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return container;
    }

    setUp(() {
      auth = FakeAuthRepository()..restoreUser = testUser;
      profiles = FakeRiderProfileRepository(configured: true);
      widget = MemoryWidgetStorage();
      timerStore = MemoryShiftTimerStore();
    });

    test(
      'signed in with a profile: the widget gets the rider; sign out clears it',
      () async {
        final c = await launch();
        expect(c.read(sessionControllerProvider), isA<SignedIn>());
        expect(widget.entries[WidgetKeys.userId], testUser.id);
        expect(widget.refreshes, 1);

        await c.read(sessionControllerProvider.notifier).logout();
        await Future<void>.delayed(Duration.zero);
        expect(widget.entries.containsKey(WidgetKeys.userId), isFalse);
        expect(widget.refreshes, 2);
      },
    );

    test('no rider profile yet: the widget asks to sign in', () async {
      profiles = FakeRiderProfileRepository();
      widget.entries[WidgetKeys.userId] = 'left-over';
      final c = await launch();
      expect(c.read(sessionControllerProvider), isA<SignedIn>());
      expect(widget.entries.containsKey(WidgetKeys.userId), isFalse);
    });

    test('while restoring (or after an offline failure) the widget keeps its rider', () async {
      auth.restoreError = const NetworkFailure();
      widget.entries[WidgetKeys.userId] = testUser.id;
      final c = await launch();
      expect(c.read(sessionControllerProvider), isA<SessionRestoreFailed>());
      expect(widget.entries[WidgetKeys.userId], testUser.id);
      expect(widget.refreshes, 0);
    });

    test('a broken widget channel does not disturb the app', () async {
      widget.error = PlatformException(code: 'broken');
      final c = await launch();
      expect(c.read(sessionControllerProvider), isA<SignedIn>());
    });

    test('no widget on this platform: nothing is told', () async {
      final container = ProviderContainer.test(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          riderProfileRepositoryProvider.overrideWithValue(profiles),
          widgetStorageProvider.overrideWithValue(null),
        ],
      );
      container.listen(homeWidgetSyncProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(widget.entries, isEmpty);
    });

    test('reload picks up a timer the widget started or stopped', () async {
      final c = await launch();
      final timer = c.read(shiftTimerProvider.notifier);
      expect(c.read(shiftTimerProvider).value, const TimerIdle());

      timerStore.entries[testUser.id] = encodeShiftTimer(TimerRunning(start))!;
      expect(await timer.reload(), TimerRunning(start));
      expect(c.read(shiftTimerProvider).value, TimerRunning(start));

      final stop = start.add(const Duration(hours: 2));
      timerStore.entries[testUser.id] = encodeShiftTimer(
        TimerStopped(start, stop),
      )!;
      expect(await timer.reload(), TimerStopped(start, stop));
      expect(c.read(shiftTimerProvider).value, TimerStopped(start, stop));
    });

    test(
      'reload waits for the first read and keeps the timer on a read error',
      () async {
        timerStore.entries[testUser.id] = encodeShiftTimer(
          TimerRunning(start),
        )!;
        final c = await launch(listenTimer: false);
        c.listen(shiftTimerProvider, (_, _) {});
        final timer = c.read(shiftTimerProvider.notifier);
        expect(await timer.reload(), TimerRunning(start));

        timerStore.readError = Exception('broken');
        expect(await timer.reload(), TimerRunning(start));
        expect(c.read(shiftTimerProvider).value, TimerRunning(start));
      },
    );

    test('reload signed out is idle', () async {
      auth.restoreUser = null;
      final c = await launch();
      expect(c.read(sessionControllerProvider), isA<SignedOut>());
      expect(
        await c.read(shiftTimerProvider.notifier).reload(),
        const TimerIdle(),
      );
    });
  });
}
