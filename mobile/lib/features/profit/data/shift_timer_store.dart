import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/platform/widget_storage.dart';
import '../domain/shift_timer.dart';

/// Keeps the Home timer across app restarts, one entry per account so a second
/// rider on the same phone never sees someone else's timer.
abstract interface class ShiftTimerStore {
  Future<ShiftTimerState> read(String userId);
  Future<void> write(String userId, ShiftTimerState state);
}

/// On Android the timer is kept where the home-screen widget reads and changes
/// it too; elsewhere in `shared_preferences`.
final shiftTimerStoreProvider = Provider<ShiftTimerStore>((ref) {
  final prefs = SharedPreferencesShiftTimerStore(SharedPreferencesAsync());
  final widget = ref.watch(widgetStorageProvider);
  return widget == null ? prefs : WidgetShiftTimerStore(widget, legacy: prefs);
});

String _key(String userId) => 'shift_timer.$userId';

/// The timer in the widget's storage (same key and text as before), redrawing
/// the widget after each change. A timer kept by an older version of the app in
/// [legacy] moves here on first read, so a running timer survives the update.
class WidgetShiftTimerStore implements ShiftTimerStore {
  WidgetShiftTimerStore(this._widget, {required this._legacy});

  final WidgetStorage _widget;
  final ShiftTimerStore _legacy;

  @override
  Future<ShiftTimerState> read(String userId) async {
    final stored = await _widget.read(_key(userId));
    if (stored != null) return decodeShiftTimer(stored);
    final old = await _legacy.read(userId);
    if (old is TimerIdle) return old;
    await write(userId, old);
    await _legacy.write(userId, const TimerIdle());
    return old;
  }

  @override
  Future<void> write(String userId, ShiftTimerState state) async {
    await _widget.write(_key(userId), encodeShiftTimer(state));
    try {
      await _widget.refresh();
    } on Object {
      // The timer is stored; a widget that is not redrawn catches up later.
    }
  }
}

/// Stored as `"<start>|<stop>"` (UTC ISO-8601, stop empty while running).
class SharedPreferencesShiftTimerStore implements ShiftTimerStore {
  SharedPreferencesShiftTimerStore(this._prefs);

  final SharedPreferencesAsync _prefs;

  @override
  Future<ShiftTimerState> read(String userId) async =>
      decodeShiftTimer(await _prefs.getString(_key(userId)));

  @override
  Future<void> write(String userId, ShiftTimerState state) {
    final value = encodeShiftTimer(state);
    return value == null
        ? _prefs.remove(_key(userId))
        : _prefs.setString(_key(userId), value);
  }
}

String? encodeShiftTimer(ShiftTimerState state) => switch (state) {
  TimerIdle() => null,
  TimerRunning(:final startedAt) => '${_iso(startedAt)}|',
  TimerStopped(:final startedAt, :final stoppedAt) =>
    '${_iso(startedAt)}|${_iso(stoppedAt)}',
};

/// Anything unreadable counts as "no timer" rather than an error on Home.
ShiftTimerState decodeShiftTimer(String? value) {
  if (value == null) return const TimerIdle();
  final parts = value.split('|');
  if (parts.length != 2) return const TimerIdle();
  final start = DateTime.tryParse(parts[0]);
  if (start == null) return const TimerIdle();
  if (parts[1].isEmpty) return TimerRunning(start);
  final stop = DateTime.tryParse(parts[1]);
  return stop == null ? TimerRunning(start) : TimerStopped(start, stop);
}

String _iso(DateTime t) => t.toUtc().toIso8601String();
