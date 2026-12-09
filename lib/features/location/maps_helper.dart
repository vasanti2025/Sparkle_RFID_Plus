import 'package:url_launcher/url_launcher.dart';

import 'domain/location_item.dart';

class MapsHelper {
  static Future<void> openSinglePoint({
    required String latitude,
    required String longitude,
    required String label,
  }) async {
    final lat = latitude.trim();
    final lng = longitude.trim();
    final geo = Uri.parse('geo:$lat,$lng?q=$lat,$lng(${Uri.encodeComponent(label)})');
    try {
      if (await launchUrl(geo, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    final web = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    await launchUrl(web, mode: LaunchMode.externalApplication);
  }

  static Future<void> openDayRoute(List<LocationItem> points) async {
    final route = _forMaps(points);
    if (route.length < 2) return;
    final origin = '${route.first.latitude},${route.first.longitude}';
    final destination = '${route.last.latitude},${route.last.longitude}';
    final middle = route.length > 2 ? route.sublist(1, route.length - 1) : const <LocationItem>[];
    final waypoints = middle.map((point) => '${point.latitude},${point.longitude}').join('|');
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'origin': origin,
      'destination': destination,
      if (waypoints.isNotEmpty) 'waypoints': waypoints,
      'travelmode': 'driving',
    });
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Maps directions accepts a short stop list. Keep the first and last point
  /// and spread the stops between them so a full day still draws.
  static List<LocationItem> _forMaps(List<LocationItem> points) {
    const maxStops = 11;
    if (points.length <= maxStops) return points;
    final last = points.length - 1;
    final indexes = <int>{0, last};
    const slots = maxStops - 2;
    for (var i = 1; i <= slots; i++) {
      indexes.add((last * i / (slots + 1)).round());
    }
    final ordered = indexes.toList()..sort();
    return [for (final index in ordered) points[index]];
  }
}
