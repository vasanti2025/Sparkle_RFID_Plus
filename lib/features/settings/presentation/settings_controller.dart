import 'package:flutter/foundation.dart';

import '../domain/entities/app_preferences.dart';
import '../domain/repositories/settings_repository.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._repository);

  final SettingsRepository _repository;
  AppPreferences preferences = AppPreferences.empty;

  bool get enablePos => preferences.enablePos;

  bool get localWifiMode => preferences.localWifiMode;

  String get language => preferences.language;

  String get sheetUrl => preferences.sheetUrl;

  bool get notifications => preferences.notifications;

  bool get reusableTags => preferences.reusableTags;

  bool get autoSync => preferences.autoSync;

  int get autoSyncMinutes => preferences.autoSyncMinutes;

  String get stockTransferUrl => preferences.stockTransferUrl;

  String get backupEmail => preferences.backupEmail;

  bool get locationEnabled => preferences.locationEnabled;

  bool get radarEnabled => preferences.radarEnabled;

  Future<void> load() async {
    preferences = await _repository.load();
    notifyListeners();
  }

  Future<void> setEnablePos(bool value) async {
    preferences = preferences.copyWith(enablePos: value);
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setLocalWifiMode(bool value) async {
    preferences = preferences.copyWith(localWifiMode: value);
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setLanguage(String value) async {
    final language = value == 'hi' || value == 'ar' ? value : 'en';
    preferences = preferences.copyWith(language: language);
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setSheetUrl(String value) async {
    preferences = preferences.copyWith(sheetUrl: value.trim());
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setNotifications(bool value) async {
    preferences = preferences.copyWith(notifications: value);
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setReusableTags(bool value) async {
    preferences = preferences.copyWith(reusableTags: value);
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setRadarEnabled(bool value) async {
    preferences = preferences.copyWith(radarEnabled: value);
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setLocationEnabled(bool value) async {
    preferences = preferences.copyWith(locationEnabled: value);
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setAutoSync({required bool enabled, required int minutes}) async {
    preferences = preferences.copyWith(autoSync: enabled, autoSyncMinutes: minutes);
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setStockTransferUrl(String value) async {
    preferences = preferences.copyWith(stockTransferUrl: value.trim());
    notifyListeners();
    await _repository.save(preferences);
  }

  Future<void> setBackupEmail(String value) async {
    preferences = preferences.copyWith(backupEmail: value.trim());
    notifyListeners();
    await _repository.save(preferences);
  }
}
