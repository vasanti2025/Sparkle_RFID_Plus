import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/location_account.dart';
import 'data/location_api.dart';
import 'data/location_store.dart';
import 'domain/location_item.dart';
import 'location_service.dart';
import 'location_sync_service.dart';

class LocationSyncResult {
  const LocationSyncResult({required this.uploaded, required this.serverCount, this.error});

  final bool uploaded;
  final int serverCount;
  final String? error;
}

class LocationSyncRunner {
  static Future<LocationSyncResult> runOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(LocationSyncService.enabledKey) != true) {
      return const LocationSyncResult(uploaded: false, serverCount: 0, error: 'Location sync disabled');
    }
    if (prefs.getBool(LocationSyncService.consentKey) != true) {
      return const LocationSyncResult(uploaded: false, serverCount: 0, error: 'Background location consent not granted');
    }
    final account = await LocationAccount.read();
    if (account == null) {
      return const LocationSyncResult(uploaded: false, serverCount: 0, error: 'Not logged in');
    }
    account.bind();

    final reading = await LocationService.current();
    if (reading == null) {
      final count = (await _refresh(account)).length;
      return LocationSyncResult(uploaded: false, serverCount: count, error: 'GPS unavailable');
    }

    final api = LocationApi();
    final addError = await api.add(
      clientCode: account.clientCode,
      userId: account.userId,
      branchId: account.branchId,
      latitude: reading.latitude,
      longitude: reading.longitude,
      address: reading.address,
    );
    final uploaded = addError == null;
    debugPrint('LocationSync: AddClientLocation => $uploaded (${reading.latitude},${reading.longitude})');
    if (uploaded) await Future<void>.delayed(const Duration(milliseconds: 400));

    var locations = await api.list(
      clientCode: account.clientCode,
      userId: account.userId,
      branchId: account.branchId,
    );
    final store = LocationStore.instance;
    if (locations.isNotEmpty) {
      await store.replaceAll(locations);
    } else if (uploaded) {
      final now = DateTime.now().toIso8601String();
      final local = LocationItem(
        id: DateTime.now().millisecondsSinceEpoch,
        clientCode: account.clientCode,
        userId: account.userId,
        branchId: account.branchId,
        latitude: reading.latitude,
        longitude: reading.longitude,
        address: reading.address,
        createdOn: now,
        lastUpdated: now,
        statusType: true,
      );
      final existing = await store.all();
      await store.replaceAll([local, ...existing]);
      locations = await store.all();
    }
    return LocationSyncResult(uploaded: uploaded, serverCount: locations.length, error: uploaded ? null : addError);
  }

  static Future<List<LocationItem>> fetchFromServer() async {
    final account = await LocationAccount.read();
    if (account == null) return LocationStore.instance.all();
    account.bind();
    return _refresh(account);
  }

  static Future<List<LocationItem>> _refresh(LocationAccount account) async {
    final locations = await LocationApi().list(
      clientCode: account.clientCode,
      userId: account.userId,
      branchId: account.branchId,
    );
    if (locations.isNotEmpty) {
      await LocationStore.instance.replaceAll(locations);
      return locations;
    }
    return LocationStore.instance.all();
  }
}
