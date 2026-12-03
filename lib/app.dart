import 'package:flutter/material.dart';

import 'core/constants/app_strings.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/screen_scale.dart';
import 'features/products/presentation/widgets/product_sync_banner.dart';
import 'features/splash/presentation/pages/splash_page.dart';

class SparkleRfidPlusApp extends StatelessWidget {
  const SparkleRfidPlusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
