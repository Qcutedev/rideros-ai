import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/widget_storage.dart';
import '../../auth/domain/session_state.dart';
import '../../auth/presentation/session_controller.dart';

/// Tells the Android home-screen widget whose timer to show: the rider's id once
/// signed in with a rider profile, nothing otherwise (the widget then asks to
/// sign in). While the session is being restored the widget keeps what it had,
/// so it does not flash "sign in first" at every start or after an offline start.
final homeWidgetSyncProvider = Provider<void>((ref) {
  final storage = ref.watch(widgetStorageProvider);
  if (storage == null) return;
  Object? told = _nothingYet;
  ref.listen<SessionState>(sessionControllerProvider, (_, session) {
    final String? userId;
    switch (session) {
      case SessionRestoring() || SessionRestoreFailed():
        return;
      case SignedIn(profileConfigured: true, :final user):
        userId = user.id;
      case SignedIn() || SignedOut():
        userId = null;
    }
    if (userId == told) return;
    told = userId;
    unawaited(_tell(storage, userId));
  }, fireImmediately: true);
});

const _nothingYet = Object();

Future<void> _tell(WidgetStorage storage, String? userId) async {
  try {
    await storage.write(WidgetKeys.userId, userId);
    await storage.refresh();
  } on Object {
    // The widget is a convenience; the app works the same without it.
  }
}
