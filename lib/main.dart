import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/di/injection.dart';
import 'core/locale/app_language.dart';
import 'core/network/api_client.dart';
import 'core/session/session_expiry.dart';
import 'core/theme/screen_scale.dart';
import 'features/location/location_sync_service.dart';
import 'features/orders/data/order_sync.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLanguage.instance.load();
  await loadAndroidTv();
  await SystemChrome.setPreferredOrientations(
    androidTv ? const [DeviceOrientation.landscapeLeft] : const [DeviceOrientation.portraitUp],
  );
  await Injection.init();
  ApiClient.onUnauthorized = SessionExpiry.onUnauthorized;
  unawaited(LocationSyncService.initializeIfEnabled());
  OrderSync.start();
  runApp(const SparkleRfidPlusApp());
}
