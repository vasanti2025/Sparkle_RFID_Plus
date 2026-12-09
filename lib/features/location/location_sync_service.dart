import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'location_sync_runner.dart';

const String kLocationSyncWorker = 'location_sync_data_worker';

@pragma('vm:entry-point')
void locationCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      if (task == kLocationSyncWorker) await LocationSyncRunner.runOnce();
    } catch (error) {
      debugPrint('Location background task failed: $error');
    }
    return true;
  });
}

/// Uploads this device's GPS every 15 minutes while Location is enabled.
class LocationSyncService {
  LocationSyncService._();

  static const enabledKey = 'settings_location';
  static const consentKey = 'settings_location_consent';

  static Timer? _foregroundTimer;
  static bool _syncInFlight = false;
  static bool _workerReady = false;

  static Future<void> initializeIfEnabled() async {
    if (!_workerReady) {
      try {
        await Workmanager().initialize(locationCallbackDispatcher);
        _workerReady = true;
      } catch (error) {
        debugPrint('Location worker init failed: $error');
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(enabledKey) == true && prefs.getBool(consentKey) == true;
    await applySettings(enabled);
    if (!enabled) return;
    final accountReady = prefs.getBool('auth_keep_signed_in') != false &&
        (prefs.getString('auth_session_blob') ?? '').isNotEmpty;
    if (!accountReady) return;
    Future<void>.delayed(const Duration(seconds: 25), () {
      unawaited(syncNow());
    });
  }

  static Future<void> applySettings(bool enabled) async {
    _foregroundTimer?.cancel();
    _foregroundTimer = null;
    if (enabled) {
      _foregroundTimer = Timer.periodic(const Duration(minutes: 15), (_) {
        unawaited(syncNow());
      });
      try {
        await Workmanager().registerPeriodicTask(
          kLocationSyncWorker,
          kLocationSyncWorker,
          frequency: const Duration(minutes: 15),
          initialDelay: const Duration(minutes: 1),
          constraints: Constraints(networkType: NetworkType.connected),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        );
      } catch (error) {
        debugPrint('Location worker register failed: $error');
      }
      return;
    }
    try {
      await Workmanager().cancelByUniqueName(kLocationSyncWorker);
    } catch (error) {
      debugPrint('Location worker cancel failed: $error');
    }
  }

  static Future<LocationSyncResult> syncNow() async {
    if (_syncInFlight) {
      return const LocationSyncResult(uploaded: false, serverCount: 0, error: 'Sync already running');
    }
    _syncInFlight = true;
    try {
      return await LocationSyncRunner.runOnce();
    } catch (error) {
      debugPrint('LocationSyncService.syncNow error: $error');
      return LocationSyncResult(uploaded: false, serverCount: 0, error: error.toString());
    } finally {
      _syncInFlight = false;
    }
  }
}
