import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

bool androidTv = false;

const _displayChannel = MethodChannel('com.loyalstring.sparkle_rfid_plus/permissions');

Future<void> loadAndroidTv() async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    androidTv = await _displayChannel.invokeMethod<bool>('isTelevision') ?? false;
  } catch (_) {
    androidTv = false;
  }
}

/// A tablet or a wide window. Phones stay on the current layout.
bool isLargeScreen(Size size) {
  if (androidTv) return true;
  return size.shortestSide >= 600 || size.width >= 900;
}

/// Layout text scale. Phones stay at 1. Tablets and iPads stay only about
/// 2–3px above the phone size, so fields do not grow tall. Android TV is
/// larger because the screen is watched from across the room.
double screenTextScale(Size size) {
  if (androidTv) return 1.65;
  if (size.shortestSide >= 900 || size.width >= 1200) return 1.18;
  if (isLargeScreen(size)) return 1.14;
  if (size.width < 360) return 0.9;
  return 1;
}

/// Login and other narrow forms use this instead of the phone width.
double formMaxWidth(Size size) {
  if (!isLargeScreen(size)) return 480;
  return (size.width * 0.62).clamp(680.0, 920.0);
}

TextScaler screenTextScaler(MediaQueryData media) {
  final scaled = media.textScaler.scale(1) * screenTextScale(media.size);
  return TextScaler.linear(scaled.clamp(0.85, 2.1));
}
