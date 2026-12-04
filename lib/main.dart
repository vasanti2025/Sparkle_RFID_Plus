import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/di/injection.dart';
import 'core/locale/app_language.dart';
import 'core/theme/screen_scale.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLanguage.instance.load();
  await loadAndroidTv();
  await SystemChrome.setPreferredOrientations(
    androidTv ? const [DeviceOrientation.landscapeLeft] : const [DeviceOrientation.portraitUp],
  );
  await Injection.init();
  runApp(const SparkleRfidPlusApp());
}
