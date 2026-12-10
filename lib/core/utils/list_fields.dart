/// Scalar values from one list-API row. Nested lists and objects are left out.
Map<String, String> listScalarFields(Map<String, dynamic> row) {
  final fields = <String, String>{};
  row.forEach((key, value) {
    if (value == null || value is Map || value is List) return;
    final text = '$value'.trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return;
    if (text.length > 160) return;
    final token = key.toLowerCase();
    if (token.contains('password') || token.contains('image') || token.contains('token')) return;
    fields[key] = text;
  });
  return fields;
}

String listFieldLabel(String key) {
  final spaced = key
      .replaceAll('_', ' ')
      .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (match) => '${match[1]} ${match[2]}');
  return spaced.trim();
}

/// Every field that appears on the loaded list rows. [labels] supplies the module's own names.
List<(String, String)> listFieldColumns(
  Iterable<Map<String, String>> rows, {
  Map<String, String> labels = const {},
  List<String> prefer = const [],
}) {
  final named = <String, String>{};
  for (final entry in labels.entries) {
    named[entry.key.toLowerCase()] = entry.value;
  }
  final keys = <String>[];
  final seen = <String>{};
  for (final row in rows) {
    for (final key in row.keys) {
      final token = key.toLowerCase();
      if (token == 'search' || token == 'actions' || token == 'action') continue;
      if (seen.add(token)) keys.add(key);
    }
  }
  final rank = <String, int>{};
  for (var index = 0; index < prefer.length; index++) {
    rank.putIfAbsent(prefer[index].toLowerCase(), () => index);
  }
  String labelOf(String key) => named[key.toLowerCase()] ?? listFieldLabel(key);
  keys.sort((a, b) {
    final left = rank[a.toLowerCase()];
    final right = rank[b.toLowerCase()];
    if (left != null && right != null) return left.compareTo(right);
    if (left != null) return -1;
    if (right != null) return 1;
    return labelOf(a).compareTo(labelOf(b));
  });
  return [
    for (final key in keys) (key, named[key.toLowerCase()] ?? listFieldLabel(key)),
  ];
}

String listFieldValue(Map<String, String> fields, String key) {
  final direct = fields[key];
  if (direct != null && direct.isNotEmpty) return direct;
  final wanted = key.toLowerCase();
  for (final entry in fields.entries) {
    if (entry.key.toLowerCase() == wanted && entry.value.isNotEmpty) return entry.value;
  }
  return '';
}

List<(String, String)> selectedListFields({
  required List<(String, String)> columns,
  required Set<String> selected,
  required Map<String, String> values,
  Set<String> hiddenOnCard = const {},
}) {
  final hidden = hiddenOnCard.map((key) => key.toLowerCase()).toSet();
  final chosen = selected.map((key) => key.toLowerCase()).toSet();
  final lines = <(String, String)>[];
  for (final column in columns) {
    if (!chosen.contains(column.$1.toLowerCase())) continue;
    if (hidden.contains(column.$1.toLowerCase())) continue;
    final value = listFieldValue(values, column.$1);
    if (value.isEmpty) continue;
    lines.add((column.$2, value));
  }
  return lines;
}
