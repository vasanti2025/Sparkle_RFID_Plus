import '../../../core/constants/app_constants.dart';
import '../../../core/network/api_client.dart';

class FaceApi {
  FaceApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Future<void> saveFace(Map<String, dynamic> face) async {
    await _client.post(AppConstants.addFace, face);
  }

  Future<List<Map<String, dynamic>>> allFaces(String clientCode) async {
    final body = await _client.post(AppConstants.getAllFaceLogin, {'clientCode': clientCode});
    return _rows(body);
  }

  List<Map<String, dynamic>> _rows(dynamic body) {
    if (body is List) {
      return body.whereType<Map>().map(Map<String, dynamic>.from).toList();
    }
    if (body is Map) {
      for (final key in const ['Data', 'data', 'items', 'Items']) {
        final nested = body[key];
        if (nested is List) return _rows(nested);
      }
    }
    return const [];
  }
}
