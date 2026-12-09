import '../../../core/constants/app_constants.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../domain/location_item.dart';

class LocationApi {
  LocationApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  /// Null when the server accepted the point.
  Future<String?> add({
    required String clientCode,
    required int userId,
    required int branchId,
    required String latitude,
    required String longitude,
    required String address,
  }) async {
    try {
      await _client.postResult(AppConstants.addClientLocation, {
        'ClientCode': clientCode,
        'UserId': userId,
        'BranchId': branchId,
        'Latitude': latitude,
        'Longitude': longitude,
        'Address': address,
      });
      return null;
    } on ServerException catch (error) {
      return error.message;
    }
  }

  Future<List<LocationItem>> list({
    required String clientCode,
    required int userId,
    required int branchId,
  }) async {
    try {
      final result = await _client.postResult(AppConstants.getClientLocations, {
        'ClientCode': clientCode,
        'UserId': userId,
        'BranchId': branchId,
      });
      return _rows(result.body);
    } on ServerException {
      return [];
    }
  }

  List<LocationItem> _rows(dynamic data) {
    List<dynamic>? list;
    if (data is List) {
      list = data;
    } else if (data is Map) {
      final nested = data['locations'] ?? data['Locations'] ?? data['data'] ?? data['Data'];
      if (nested is List) list = nested;
    }
    if (list == null) return [];
    return list
        .whereType<Map>()
        .map((row) => LocationItem.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }
}
