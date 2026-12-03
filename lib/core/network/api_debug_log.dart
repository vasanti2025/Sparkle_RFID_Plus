import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Debug-only box for one HTTP call: API, payload, and response.
void debugApiBox({
  required String method,
  required String url,
  Object? payload,
  int? status,
  Object? response,
  Object? error,
}) {
  if (!kDebugMode) return;
  final lines = <String>[
    '$method $url',
    'payload',
    _pretty(payload),
    if (status != null) 'response $status' else 'response',
    _pretty(response),
    if (error != null) 'error',
    if (error != null) _pretty(error),
  ];
  const width = 72;
  final rule = '─' * width;
  debugPrint('┌$rule');
  for (final block in lines) {
    for (final line in block.split('\n')) {
      debugPrint('│ $line');
    }
  }
  debugPrint('└$rule');
}

String _pretty(Object? value) {
  if (value == null) return 'null';
  try {
    final decoded = value is String && (value.trim().startsWith('{') || value.trim().startsWith('['))
        ? jsonDecode(value)
        : value;
    final text = const JsonEncoder.withIndent('  ').convert(decoded);
    return _cap(text);
  } catch (_) {
    return _cap('$value');
  }
}

String _cap(String text) {
  const limit = 8000;
  if (text.length <= limit) return text;
  return '${text.substring(0, limit)}\n... truncated, ${text.length} chars';
}
