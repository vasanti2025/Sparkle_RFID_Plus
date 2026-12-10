import 'dart:convert';

/// Splits a list response off the UI isolate so a 10k payload does not freeze the list.
List<Map<String, dynamic>> parseJsonRows(String raw) {
  if (raw.trim().isEmpty) return const [];
  return _rows(_decode(raw), 0);
}

dynamic _decode(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! String || decoded.trim().isEmpty) return decoded;
  try {
    return jsonDecode(decoded);
  } catch (_) {
    return decoded;
  }
}

List<Map<String, dynamic>> _rows(dynamic body, int depth) {
  if (depth > 4 || body == null) return const [];
  if (body is List) {
    return [
      for (final row in body)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }
  if (body is Map) {
    const keys = [
      'data',
      'Data',
      'items',
      'Items',
      'result',
      'Result',
      'quotations',
      'Quotations',
      'quotationList',
      'QuotationList',
      'Table',
    ];
    for (final key in keys) {
      final nested = body[key];
      if (nested is List || nested is Map) {
        final rows = _rows(nested, depth + 1);
        if (rows.isNotEmpty) return rows;
      }
    }
    for (final entry in body.entries) {
      if (keys.contains(entry.key)) continue;
      final nested = entry.value;
      if (nested is! List && nested is! Map) continue;
      final rows = _rows(nested, depth + 1);
      if (rows.isNotEmpty) return rows;
    }
  }
  return const [];
}
