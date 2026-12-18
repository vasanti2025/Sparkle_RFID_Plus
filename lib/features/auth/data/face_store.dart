import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models/user_model.dart';

/// Local copy of the last registered face, used when the server list is empty.
class FaceStore {
  static const _embedding = 'face_embedding';
  static const _username = 'face_username';
  static const _userJson = 'face_user_json';

  Future<void> save({
    required String embedding,
    required String username,
    required String userJson,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_embedding, embedding);
    await prefs.setString(_username, username);
    await prefs.setString(_userJson, userJson);
  }

  Future<({String embedding, String username, String userJson})> read() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      embedding: prefs.getString(_embedding) ?? '',
      username: prefs.getString(_username) ?? '',
      userJson: prefs.getString(_userJson) ?? '',
    );
  }
}

UserModel? userFromFaceJson(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);
    if (map.containsKey('username') || map.containsKey('token') || map.containsKey('sessionJson')) {
      final user = UserModel.fromJson(map);
      if (user.username.isEmpty && user.token.isEmpty) return null;
      return user;
    }
    final clients = map['Clients'] is Map ? Map<String, dynamic>.from(map['Clients'] as Map) : const <String, dynamic>{};
    final username = _text(map['Username'] ?? map['UserName'] ?? map['username']);
    if (username.isEmpty) return null;
    return UserModel(
      id: _text(map['Id'] ?? map['id'] ?? map['UserId']),
      username: username,
      token: _text(map['token'] ?? map['Token']),
      displayName: _text(map['displayName'] ?? map['FirstName']),
      clientCode: _text(clients['ClientCode'] ?? map['ClientCode'] ?? map['clientCode']),
      branchId: _int(map['DefaultBranchId'] ?? map['branchId']),
      roleId: _int(map['RoleId'] ?? map['roleId']),
      roleName: _text(map['RoleName'] ?? map['roleName'] ?? map['Designation']),
      branchName: _text(map['DefaultBranch'] ?? map['BranchName'] ?? map['branchName']),
      organisationName: _text(clients['OrganisationName'] ?? map['organisationName']),
      sessionJson: trimmed,
    );
  } catch (_) {
    return null;
  }
}

String _text(Object? value) => value?.toString().trim() ?? '';

int _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
