import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../profit/domain/shift_timer.dart';
import '../../profit/presentation/shift_timer_controller.dart';
import 'widgets/shift_timer_card.dart';

/// Runs what a tap on the Android home-screen widget asked Home for
/// (`/home?widget=`). The parameter is cleared first, so coming back to Home
/// does not run it again and the next tap with the same action still does.
class WidgetActionHandler extends ConsumerStatefulWidget {
  const WidgetActionHandler({
    required this.action,
    required this.child,
    super.key,
  });

  final WidgetAction? action;
  final Widget child;

  @override
  ConsumerState<WidgetActionHandler> createState() =>
      _WidgetActionHandlerState();
}

class _WidgetActionHandlerState extends ConsumerState<WidgetActionHandler> {
  @override
  void initState() {
    super.initState();
    _schedule(widget.action);
  }

  @override
  void didUpdateWidget(WidgetActionHandler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.action != oldWidget.action) _schedule(widget.action);
  }

  void _schedule(WidgetAction? action) {
    if (action == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _run(action));
  }

  Future<void> _run(WidgetAction action) async {
    if (!mounted) return;
    context.go(Routes.home);
    // Let the router settle on plain Home before a form goes over it.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    switch (action) {
      case WidgetAction.income:
        await context.push(Routes.incomeNew);
      case WidgetAction.saveTimer:
        // The widget changed the stored timer while the app was away.
        final timer = await ref.read(shiftTimerProvider.notifier).reload();
        // Only a stopped timer: an old link (e.g. reopened from Recents) must
        // never stop a timer that is running now.
        if (timer is TimerStopped && mounted) {
          await saveStoppedTimer(context, ref, timer);
        }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
