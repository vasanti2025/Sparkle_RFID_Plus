class InvoiceBranchPlace {
  const InvoiceBranchPlace({required this.id, required this.name, this.country = '', this.state = ''});

  final int id;
  final String name;
  final String country;
  final String state;
}

class InvoiceTaxChoice {
  const InvoiceTaxChoice({required this.name, required this.percent, required this.country, required this.india});

  final String name;
  final double percent;
  final String country;
  final bool india;
}

/// Tax for the selected branch. India uses GST. Any other country uses that country's tax, such as VAT.
InvoiceTaxChoice? invoiceTaxForBranch({
  required List<Map<String, dynamic>> rows,
  required String country,
  int branchId = 0,
}) {
  final usable = rows.where(_activeTax).toList();
  final source = usable.isEmpty ? rows : usable;
  Map<String, dynamic>? row;
  if (branchId > 0) {
    for (final item in source) {
      final id = int.tryParse('${item['BranchId'] ?? 0}') ?? 0;
      if (id == branchId) {
        row = item;
        break;
      }
    }
  }
  final place = country.trim().toLowerCase();
  if (row == null && place.isNotEmpty) {
    for (final item in source) {
      if (_country(item) == place) {
        row = item;
        break;
      }
    }
  }
  if (row == null && place == 'india') {
    for (final item in source) {
      if (_name(item).toLowerCase().contains('gst')) {
        row = item;
        break;
      }
    }
  }
  if (row == null && place.isNotEmpty && place != 'india') {
    for (final item in source) {
      final name = _name(item).toLowerCase();
      if (name.contains('vat') && _country(item).isEmpty) {
        row = item;
        break;
      }
    }
  }
  if (row == null && source.length == 1) row = source.first;
  if (row == null) return null;

  final rawName = _name(row);
  final rowCountry = _country(row);
  final resolved = rowCountry.isNotEmpty ? rowCountry : place;
  final india = resolved == 'india' || rawName.toLowerCase().contains('gst');
  final name = rawName.isNotEmpty ? rawName : (india ? 'GST' : 'VAT');
  return InvoiceTaxChoice(
    name: name,
    percent: _percent(row),
    country: resolved,
    india: india,
  );
}

bool _activeTax(Map<String, dynamic> row) {
  for (final key in const ['IsActive', 'TaxStatus', 'Status', 'Active']) {
    if (!row.containsKey(key) || row[key] == null) continue;
    final text = '${row[key]}'.trim().toLowerCase();
    if (text.isEmpty) continue;
    return text != 'false' && text != '0' && text != 'inactive' && text != 'no';
  }
  return true;
}

String _country(Map<String, dynamic> row) {
  for (final key in const ['Country', 'CountryName', 'BranchCountry']) {
    final text = '${row[key] ?? ''}'.trim().toLowerCase();
    if (text.isNotEmpty && text != 'null') return text;
  }
  return '';
}

String _name(Map<String, dynamic> row) {
  for (final key in const ['TaxName', 'TaxType', 'Name']) {
    final text = '${row[key] ?? ''}'.trim();
    if (text.isNotEmpty && text != 'null') return text;
  }
  return '';
}

double _percent(Map<String, dynamic> row) {
  for (final key in const ['TaxPercentage', 'TaxPercent', 'TaxRate', 'Rate', 'Percentage']) {
    final number = double.tryParse('${row[key] ?? ''}'.trim());
    if (number != null && number > 0) return number;
  }
  return 0;
}
