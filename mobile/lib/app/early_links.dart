import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds a link Android hands over before the router exists.
///
/// When the app's process was killed but its activity kept (Recents), a tap on
/// the home-screen widget makes Android recreate the activity and then deliver
/// the link as a new intent. Flutter passes it on at once, before the first
/// frame has built the router, and the framework would drop it. Attached in
/// `main` before `runApp`, this observer keeps the last such link until the
/// router is created and takes it ([takeAndDetach]).
class EarlyLinkCatcher with WidgetsBindingObserver {
  Uri? _link;
  bool _catching = false;

  void attach() {
    _catching = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) {
    if (!_catching) return Future.value(false);
    _link = routeInformation.uri;
    return Future.value(true);
  }

  /// Stops catching (the router's own observer takes over) and returns the
  /// link caught meanwhile, if any.
  Uri? takeAndDetach() {
    _catching = false;
    WidgetsBinding.instance.removeObserver(this);
    final link = _link;
    _link = null;
    return link;
  }
}

/// Set in `main`; `null` in tests that do not start the app that way.
final earlyLinkCatcherProvider = Provider<EarlyLinkCatcher?>((ref) => null);
