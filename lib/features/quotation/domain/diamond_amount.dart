import 'entities/stock_item.dart';

/// Diamond amount = diamond weight in carats × diamond rate.
/// A typed diamond amount is kept when [keepAmount] is true.
StockItem withDiamondAmount(StockItem item, {bool keepAmount = false}) {
  if (keepAmount) return item;
  final extras = Map<String, String>.from(item.extras);
  double read(List<String> keys) {
    for (final key in keys) {
      final value = double.tryParse((extras[key] ?? '').replaceAll(',', '').trim()) ?? 0;
      if (value > 0) return value;
    }
    return 0;
  }

  final weight = read(const ['diamondwt', 'diamondweight', 'totaldiamondweight']);
  final rate = read(const ['diamondrate', 'diamondsellrate', 'diasellrate', 'sellrate']);
  if (weight <= 0 || rate <= 0) return item;
  final amount = (weight * rate).toStringAsFixed(2);
  extras['diamondamt'] = amount;
  extras['diamondamount'] = amount;
  extras['totaldiamondamount'] = amount;
  if ((extras['diamondrate'] ?? '').trim().isEmpty) {
    extras['diamondrate'] = rate.toStringAsFixed(2);
  }
  return StockItem(
    itemCode: item.itemCode,
    name: item.name,
    rfid: item.rfid,
    gross: item.gross,
    net: item.net,
    design: item.design,
    extras: extras,
  );
}
