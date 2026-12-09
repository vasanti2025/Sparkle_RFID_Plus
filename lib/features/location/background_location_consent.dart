import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/locale/feature_strings.dart';
import '../../core/theme/app_colors.dart';
import 'location_sync_service.dart';

/// Disclosure shown before GPS is uploaded in the background.
class BackgroundLocationConsent {
  static bool _promptOpen = false;

  static Future<bool> request(BuildContext context) async {
    if (_promptOpen) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(LocationSyncService.consentKey) == true && await _hasBackground()) {
      return true;
    }
    _promptOpen = true;
    try {
      if (!context.mounted) return false;
      final agreed = await _showDisclosure(context);
      await prefs.setBool(LocationSyncService.consentKey, agreed);
      if (!agreed) return false;
      return _requestForegroundThenBackground();
    } finally {
      _promptOpen = false;
    }
  }

  static Future<bool> _showDisclosure(BuildContext context) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: AppColors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text(
              tx('backgroundLocationTitle', 'Background location'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: AppColors.charcoal),
            ),
            content: SingleChildScrollView(
              child: Text(
                tx(
                  'backgroundLocationBody',
                  'This app collects location data to upload this device\'s GPS position to your company server every 15 minutes, even when the app is closed or not in use.\n\nThis is used only for your company\'s employee location record. Location is not used for advertising.',
                ),
                style: const TextStyle(fontSize: 15, height: 1.4, color: AppColors.charcoal),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(tx('notNow', 'Not now')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.charcoal, foregroundColor: AppColors.white),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(tx('continueLabel', 'Continue')),
              ),
            ],
          ),
        );
      },
    ).then((value) => value == true);
  }

  static Future<bool> _hasBackground() async {
    return (await Permission.locationAlways.status).isGranted;
  }

  static Future<bool> _requestForegroundThenBackground() async {
    var foreground = await Permission.locationWhenInUse.status;
    if (!foreground.isGranted) foreground = await Permission.locationWhenInUse.request();
    if (!foreground.isGranted) return false;

    var background = await Permission.locationAlways.status;
    if (background.isGranted) return true;
    final askedAt = DateTime.now();
    background = await Permission.locationAlways.request();
    if (background.isGranted) return true;

    final deadline = DateTime.now().add(const Duration(minutes: 3));
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      background = await Permission.locationAlways.status;
      if (background.isGranted) return true;
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.resumed && DateTime.now().difference(askedAt) > const Duration(seconds: 2)) {
        return (await Permission.locationAlways.status).isGranted;
      }
    }
    return false;
  }
}
