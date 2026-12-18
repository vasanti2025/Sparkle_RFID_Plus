import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/app_preferences.dart';

class SettingsLocalDataSource {
  static const _enablePos = 'enable_pos';
  static const _localWifi = 'local_wifi_mode';
  static const _language = 'app_language';
  static const _sheetUrl = 'sheet_url';
  static const _notifications = 'settings_notifications';
  static const _reusable = 'settings_reusable_tags';
  static const _autoSync = 'settings_auto_sync';
  static const _autoSyncMinutes = 'settings_auto_sync_minutes';
  static const _transferUrl = 'settings_stock_transfer_url';
  static const _backupEmail = 'settings_backup_email';
  static const _location = 'settings_location';
  static const _radar = 'settings_radar';

  Future<AppPreferences> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('client_code');
    await prefs.remove('user_id');
    final language = prefs.getString(_language) ?? 'en';
    final minutes = prefs.getInt(_autoSyncMinutes) ?? 30;
    return AppPreferences(
      enablePos: prefs.getBool(_enablePos) ?? false,
      localWifiMode: prefs.getBool(_localWifi) ?? false,
      language: language == 'hi' || language == 'ar' ? language : 'en',
      sheetUrl: prefs.getString(_sheetUrl) ?? '',
      notifications: prefs.getBool(_notifications) ?? true,
      reusableTags: prefs.getBool(_reusable) ?? false,
      autoSync: prefs.getBool(_autoSync) ?? false,
      autoSyncMinutes: minutes <= 0 ? 30 : minutes,
      stockTransferUrl: prefs.getString(_transferUrl) ?? '',
      backupEmail: prefs.getString(_backupEmail) ?? '',
      locationEnabled: prefs.getBool(_location) ?? false,
      radarEnabled: prefs.getBool(_radar) ?? false,
    );
  }

  Future<void> save(AppPreferences preferences) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enablePos, preferences.enablePos);
    await prefs.setBool(_localWifi, preferences.localWifiMode);
    await prefs.setString(_language, preferences.language);
    await prefs.setString(_sheetUrl, preferences.sheetUrl);
    await prefs.setBool(_notifications, preferences.notifications);
    await prefs.setBool(_reusable, preferences.reusableTags);
    await prefs.setBool(_autoSync, preferences.autoSync);
    await prefs.setInt(_autoSyncMinutes, preferences.autoSyncMinutes);
    await prefs.setString(_transferUrl, preferences.stockTransferUrl);
    await prefs.setString(_backupEmail, preferences.backupEmail);
    await prefs.setBool(_location, preferences.locationEnabled);
    await prefs.setBool(_radar, preferences.radarEnabled);
  }
}
