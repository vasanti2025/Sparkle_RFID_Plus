import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../../../core/di/injection.dart';
import '../../../core/session/app_session.dart';

/// Sends queued orders when the device comes back online.
class OrderSync {
  static var _started = false;

  static void start() {
    if (_started) return;
    _started = true;
    try {
      Connectivity().onConnectivityChanged.listen((results) {
        final online = results.any((result) => result != ConnectivityResult.none);
        if (online) unawaited(flush());
      });
    } catch (_) {}
    Timer.periodic(const Duration(minutes: 2), (_) => unawaited(flush()));
    unawaited(flush());
  }

  static Future<void> flush() async {
    if (AppSession.token.isEmpty || AppSession.clientCode.isEmpty) return;
    try {
      await Injection.orders.syncQueued();
    } catch (_) {}
  }
}
