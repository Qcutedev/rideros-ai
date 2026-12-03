import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Key-value storage shared with the Android home-screen widget (channel
/// `rideros/widget` in `MainActivity.kt`, file `rideros_widget`). The widget
/// reads the Home timer and the signed-in rider from it, and writes the timer
/// when the rider starts or stops work there.
abstract interface class WidgetStorage {
  Future<String?> read(String key);

  /// `null` removes [key].
  Future<void> write(String key, String? value);

  /// Redraws the widgets on the home screen.
  Future<void> refresh();
}

/// The widget's storage on Android; `null` where there is no widget.
final widgetStorageProvider = Provider<WidgetStorage?>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? const MethodChannelWidgetStorage()
      : null,
);

class MethodChannelWidgetStorage implements WidgetStorage {
  const MethodChannelWidgetStorage();

  static const _channel = MethodChannel('rideros/widget');

  @override
  Future<String?> read(String key) =>
      _channel.invokeMethod<String>('read', {'key': key});

  @override
  Future<void> write(String key, String? value) =>
      _channel.invokeMethod<void>('write', {'key': key, 'value': value});

  @override
  Future<void> refresh() => _channel.invokeMethod<void>('refresh');
}

/// Keys only the widget reads (`widget/WidgetStore.kt`).
abstract final class WidgetKeys {
  /// The signed-in rider; absent while signed out (the widget asks to sign in).
  static const userId = 'widget.user_id';
}
