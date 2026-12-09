import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/session/app_session.dart';
import '../../auth/data/models/user_model.dart';

/// Signed-in account used by the location APIs. Background upload reads the
/// saved session because the UI session is not available in that isolate.
class LocationAccount {
  const LocationAccount({
    required this.clientCode,
    required this.userId,
    required this.branchId,
    required this.token,
  });

  final String clientCode;
  final int userId;
  final int branchId;
  final String token;

  static Future<LocationAccount?> read() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('auth_keep_signed_in') == false) return null;
    final raw = prefs.getString('auth_session_blob');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final user = UserModel.fromJson(Map<String, dynamic>.from(decoded));
      final parsed = int.tryParse(user.id) ?? 0;
      final userId = parsed > 0 ? parsed : user.staffId;
      if (user.token.isEmpty || user.clientCode.isEmpty || userId <= 0 || user.branchId <= 0) {
        return null;
      }
      return LocationAccount(
        clientCode: user.clientCode,
        userId: userId,
        branchId: user.branchId,
        token: user.token,
      );
    } catch (_) {
      return null;
    }
  }

  void bind() {
    if (AppSession.token.isNotEmpty) return;
    AppSession.apply(
      clientCode: clientCode,
      userId: '$userId',
      token: token,
      branchId: branchId,
    );
  }
}
