import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'location_sync_service.dart';

class LocationReading {
  const LocationReading({
    required this.latitude,
    required this.longitude,
    required this.address,
  });

  final String latitude;
  final String longitude;
  final String address;
}

class LocationService {
  static Future<bool> ensurePermission() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(LocationSyncService.consentKey) != true) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.always || permission == LocationPermission.whileInUse;
  }

  static Future<String> _addressFor(double lat, double lng) async {
    var address = 'Unknown location';
    try {
      final places = await placemarkFromCoordinates(lat, lng).timeout(
        const Duration(seconds: 3),
        onTimeout: () => <Placemark>[],
      );
      if (places.isNotEmpty) {
        final place = places.first;
        address = [place.street, place.subLocality, place.locality, place.administrativeArea, place.postalCode]
            .where((part) => part != null && part.trim().isNotEmpty)
            .join(', ');
        if (address.isEmpty) address = place.name ?? address;
      }
    } catch (_) {}
    return address;
  }

  static Future<LocationReading?> current() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) return null;
    if (!await ensurePermission()) return null;

    Position? position = await Geolocator.getLastKnownPosition();
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 6),
        ),
      );
    } catch (_) {}
    if (position == null) return null;
    return LocationReading(
      latitude: position.latitude.toString(),
      longitude: position.longitude.toString(),
      address: await _addressFor(position.latitude, position.longitude),
    );
  }
}
