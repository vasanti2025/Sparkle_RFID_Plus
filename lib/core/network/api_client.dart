import 'dart:convert';

import 'package:http/http.dart' as http;

import '../error/exceptions.dart';
import '../session/app_session.dart';
import 'api_debug_log.dart';
import 'api_host.dart';

class ApiClient {
  ApiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// Called when the server rejects the signed-in token. Login itself is ignored.
  static void Function(String path)? onUnauthorized;

  Future<dynamic> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 30),
    String? baseUrl,
  }) async {
    final response = await _send(path, body, timeout, baseUrl: baseUrl);
    if (response.body.isEmpty) return null;
    return jsonDecode(response.body);
  }

  /// Raw JSON for large catalogues. Decode it off the UI isolate.
  Future<String> postRaw(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 120),
  }) async {
    return (await _send(path, body, timeout)).body;
  }

  /// Status and decoded body, including a non-2xx response.
  Future<({int status, dynamic body})> postResult(
    String path,
    Object body, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final response = await _send(path, body, timeout, strict: false);
    final text = response.body.trim();
    if (text.isEmpty) return (status: response.statusCode, body: null);
    try {
      return (status: response.statusCode, body: jsonDecode(text));
    } catch (_) {
      return (status: response.statusCode, body: text);
    }
  }

  /// JSON object or list. Used by Scan to Desktop, which posts a row array.
  Future<dynamic> postBody(
    String path,
    Object body, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final response = await _send(path, body, timeout);
    if (response.body.isEmpty) return null;
    return jsonDecode(response.body);
  }

  /// One multipart JSON file. Used for a full stock-verification list.
  Future<void> postFile(
    String path,
    String filePath,
    Map<String, String> fields, {
    Duration timeout = const Duration(minutes: 30),
  }) async {
    final host = ApiHost.base.replaceAll(RegExp(r'/+$'), '');
    final request = http.MultipartRequest('POST', Uri.parse('$host$path'));
    final token = AppSession.token;
    if (token.isNotEmpty) request.headers['Authorization'] = 'Bearer $token';
    request.fields.addAll(fields);
    request.files.add(await http.MultipartFile.fromPath('jsonFile', filePath));
    final streamed = await request.send().timeout(timeout);
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401) _reportUnauthorized(path);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ServerException(_failureMessage(response.statusCode, response.body));
    }
  }

  Future<http.Response> _send(
    String path,
    Object body,
    Duration timeout, {
    String? baseUrl,
    bool strict = true,
  }) async {
    final host = (baseUrl ?? ApiHost.base).replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$host$path');
    final encoded = jsonEncode(body);
    try {
      final token = AppSession.token;
      final response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              if (token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: encoded,
          )
          .timeout(timeout);
      debugApiBox(
        method: 'POST',
        url: uri.toString(),
        payload: body,
        status: response.statusCode,
        response: response.body,
      );
      if (response.statusCode == 401) _reportUnauthorized(path);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ServerException(_failureMessage(response.statusCode, response.body));
      }
      return response;
    } on ServerException {
      rethrow;
    } catch (error) {
      debugApiBox(method: 'POST', url: uri.toString(), payload: body, error: error);
      throw ServerException(error.toString());
    }
  }

  static void _reportUnauthorized(String path) {
    if (path.toLowerCase().contains('clientonboardinglogin')) return;
    final notify = onUnauthorized;
    if (notify != null) notify(path);
  }
}

String _failureMessage(int status, String body) {
  final text = body.trim();
  if (text.isNotEmpty) {
    try {
      final message = _messageOf(jsonDecode(text));
      if (message.isNotEmpty) return message;
    } catch (_) {
      if (!text.startsWith('{') && !text.startsWith('[')) return text;
    }
  }
  if (status == 401) {
    return 'Sign in again. This server did not accept the login token.';
  }
  return 'Request failed ($status)';
}

String _messageOf(dynamic body) {
  if (body is Map) {
    for (final key in const ['Message', 'message', 'error', 'Error', 'title']) {
      final text = '${body[key] ?? ''}'.trim();
      if (text.isNotEmpty && text != 'null' && text != 'false') return text;
    }
  }
  if (body is List && body.isNotEmpty) return _messageOf(body.first);
  return '';
}
