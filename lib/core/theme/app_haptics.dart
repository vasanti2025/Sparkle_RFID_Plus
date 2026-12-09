import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class AppHaptics {
  static const _channel = MethodChannel('com.loyalstring.sparkle_rfid_plus/permissions');

  static void click() => _play('click');

  static void success() => _play('success');

  static void error() => _play('error');

  /// Runs [action] after a click vibration. A null action stays disabled.
  static void Function()? press(Object? action) {
    if (action is! Function) return null;
    return () {
      click();
      (action as dynamic)();
    };
  }

  static void _play(String kind) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      _channel.invokeMethod<void>('haptic', kind).catchError((_) {});
      return;
    }
    switch (kind) {
      case 'success':
        HapticFeedback.mediumImpact();
      case 'error':
        HapticFeedback.heavyImpact();
      default:
        HapticFeedback.selectionClick();
    }
  }
}
