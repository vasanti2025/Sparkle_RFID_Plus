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
  final sales = [for (final item in source) if (_salesTax(item)) item];
  final pool = sales.isEmpty ? source : sales;
  Map<String, dynamic>? row;
  final place = country.trim().toLowerCase();
  if (branchId > 0) {
    for (final item in pool) {
      final id = int.tryParse('${item['BranchId'] ?? 0}') ?? 0;
      if (id == branchId && _fitsPlace(item, place)) {
        row = item;
        break;
      }
    }
  }
  if (row == null && place.isNotEmpty) {
    for (final item in pool) {
      if (_country(item) == place) {
        row = item;
        break;
      }
    }
  }
  if (row == null && (place == 'india' || place.isEmpty)) {
    for (final item in pool) {
      final name = _name(item).toLowerCase();
      if (name == 'gst' || (name.contains('gst') && !name.contains('repair'))) {
        row = item;
        break;
      }
    }
  }
  if (row == null && place.isNotEmpty && place != 'india') {
    for (final item in pool) {
      final name = _name(item).toLowerCase();
      if (name.contains('vat') && _country(item).isEmpty) {
        row = item;
        break;
      }
    }
  }
  if (row == null && pool.length == 1 && _salesTax(pool.first)) row = pool.first;
  if (row == null || !_salesTax(row)) {
    if (place == 'india' || place.isEmpty) {
      return const InvoiceTaxChoice(name: 'GST', percent: 3, country: 'india', india: true);
    }
    return null;
  }

  final rawName = _name(row);
  final rowCountry = _country(row);
  final resolved = rowCountry.isNotEmpty ? rowCountry : place;
  final india = resolved == 'india' || resolved.isEmpty || rawName.toLowerCase().contains('gst');
  final name = india && (rawName.isEmpty || rawName.toLowerCase().contains('repair'))
      ? 'GST'
      : (rawName.isNotEmpty ? rawName : (india ? 'GST' : 'VAT'));
  var percent = _percent(row);
  if (india && (percent <= 0 || rawName.toLowerCase().contains('repair'))) percent = 3;
  return InvoiceTaxChoice(
    name: name,
    percent: percent,
    country: resolved,
    india: india,
  );
}

bool _salesTax(Map<String, dynamic> row) {
  final name = _name(row).toLowerCase();
  final type = '${row['TaxType'] ?? ''}'.trim().toLowerCase();
  final service = '${row['ServiceName'] ?? ''}'.trim().toLowerCase();
  if (name.contains('repair') || service.contains('repair')) return false;
  if (type.contains('service')) return false;
  return true;
}

bool _fitsPlace(Map<String, dynamic> row, String place) {
  if (place.isEmpty) return true;
  final rowCountry = _country(row);
  if (rowCountry.isEmpty) return true;
  return rowCountry == place;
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
