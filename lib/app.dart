import 'dart:async';

import 'package:flutter/material.dart';

import 'core/constants/app_strings.dart';
import 'core/session/session_expiry.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/screen_scale.dart';
import 'features/products/presentation/widgets/product_sync_banner.dart';
import 'features/orders/data/order_sync.dart';
import 'features/splash/presentation/pages/splash_page.dart';

class SparkleRfidPlusApp extends StatefulWidget {
  const SparkleRfidPlusApp({super.key});

  @override
  State<SparkleRfidPlusApp> createState() => _SparkleRfidPlusAppState();
}

class _SparkleRfidPlusAppState extends State<SparkleRfidPlusApp> with WidgetsBindingObserver {
  Timer? _sessionTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(SessionExpiry.enforce());
    });
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(SessionExpiry.enforce());
      unawaited(OrderSync.flush());
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: SessionExpiry.navigatorKey,
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final scale = screenTextScale(media.size);
        return MediaQuery(
          data: media.copyWith(textScaler: screenTextScaler(media)),
          child: Theme(
            data: Theme.of(context).copyWith(
              iconTheme: Theme.of(context).iconTheme.copyWith(
                size: 24 * scale,
              ),
            ),
            child: Stack(
              children: [?child, const ProductSyncBanner()],
            ),
          ),
        );
      },
      home: const SplashPage(),
    );
  }
}
