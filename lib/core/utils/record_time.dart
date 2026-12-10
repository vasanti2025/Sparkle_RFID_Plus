/// Milliseconds for a list date, so the newest record can be sorted first.
/// Accepts ISO dates and day-month-year text such as 10-12-2026.
int recordTime(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text.toLowerCase() == 'null') return 0;
  final parsed = DateTime.tryParse(text);
  if (parsed != null) return parsed.millisecondsSinceEpoch;
  final parts = text.split(RegExp(r'[-/ ]'));
  if (parts.length < 3) return 0;
  final first = int.tryParse(parts[0]);
  final middle = _month(parts[1]);
  final last = int.tryParse(parts[2]);
  if (first == null || middle == null || last == null) return 0;
  if (parts[0].length == 4) return DateTime(first, middle, last).millisecondsSinceEpoch;
  if (last > 31) return DateTime(last, middle, first).millisecondsSinceEpoch;
  return 0;
}

int? _month(String value) {
  final number = int.tryParse(value);
  if (number != null && number >= 1 && number <= 12) return number;
  const names = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
  final token = value.toLowerCase();
  final index = names.indexWhere((name) => token.startsWith(name));
  if (index < 0) return null;
  return index + 1;
}
