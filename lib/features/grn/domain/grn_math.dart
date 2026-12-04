import '../../quotation/domain/entities/stock_item.dart';

/// GRN line weights and amounts.
///
/// Gross follows total weight minus packing and tag weight. Net is gross minus
/// stone weight minus diamond carats converted to grams (5 ct = 1 g). Fine
/// weight is net times fine percent. Wastage weight follows wastage percent
/// and fixed wastage, or the wastage weight entered on the line when those
/// are blank. Metal, making, and item amount follow the Sparkle POS quotation:
/// metal is net times rate, and making is per gram, fixed making, making
/// percent, and wastage weight times rate.
StockItem priceGrnLine(
  StockItem item, {
  bool lockGross = false,
  bool lockNet = false,
  bool lockWastage = false,
}) {
  final extras = Map<String, String>.from(item.extras);
  final total = _read(extras, const ['totalwt', 'totalweight']);
  final packing = _read(extras, const ['packingwt', 'packingweight']);
  final tag = _read(extras, const ['tagwt', 'tagweight']);
  var gross = _first(item.gross, _read(extras, const ['grosswt', 'grossweight']));
  if (!lockGross && total > 0) gross = _clamp(total - packing - tag);

  final stone = _read(extras, const ['stonewt', 'stoneweight', 'totalstoneweight']);
  final diamondCt = _read(extras, const ['diamondwt', 'diamondweight', 'totaldiamondweight']);
  var net = _first(item.net, _read(extras, const ['netwt', 'netweight']));
  if (!lockNet && (gross > 0 || packing > 0 || tag > 0 || stone > 0 || diamondCt > 0)) {
    net = _clamp(gross - stone - (diamondCt / 5));
  }

  final rate = _read(extras, const ['rate', 'ratepergram', 'metalrate', 'goldrate', 'todaysrate']);
  final finePercent = _read(extras, const ['finepercent', 'finepercentage', 'fineper']);
  final wastagePercent = _read(extras, const ['wastagepercent', 'wastagepercentage']);
  final fixedWastage = _read(extras, const ['fixedwastage', 'makingfixedwastage', 'fixwastage']);
  final typedWastage = _read(extras, const ['wastagewt', 'wastageweight']);
  final fineWt = net * finePercent / 100;
  final wastageWt = lockWastage || (wastagePercent == 0 && fixedWastage == 0)
      ? typedWastage
      : (net * wastagePercent / 100) + fixedWastage;
  final perGram = _read(extras, const ['makingpergram']);
  final makingPercent = _read(extras, const ['makingpercent', 'makingpercentage']);
  final fixedMaking = _read(extras, const ['fixedmaking', 'makingfixedamt', 'makingfixedamount', 'fixmaking']);
  final metal = net * rate;
  final wastageAmount = rate > 0 ? wastageWt * rate : wastageWt;
  final making = (net * perGram) + fixedMaking + (metal * makingPercent / 100) + wastageAmount;
  final stoneAmount = _read(extras, const ['stoneamt', 'stoneamount', 'totalstoneamount']);
  final diamondAmount = _read(extras, const ['diamondamt', 'diamondamount', 'totaldiamondamount']);
  final itemAmount = stoneAmount + diamondAmount + metal + making;

  if (total > 0) extras['totalwt'] = _weight(total);
  if (tag > 0) extras['tagwt'] = _weight(tag);
  extras['grosswt'] = _weight(gross);
  extras['grossweight'] = extras['grosswt']!;
  extras['netwt'] = _weight(net);
  extras['netweight'] = extras['netwt']!;
  extras['finewt'] = _weight(fineWt);
  extras['wastagewt'] = _weight(wastageWt);
  extras['finewastagewt'] = _weight(fineWt + wastageWt);
  extras['totalfinewithwstagewt'] = extras['finewastagewt']!;
  extras['metalamt'] = _money(metal);
  extras['metalamount'] = extras['metalamt']!;
  extras['makingamt'] = _money(making);
  extras['makingamount'] = extras['makingamt']!;
  extras['totalmakingamount'] = extras['makingamt']!;
  extras['itemamt'] = _money(itemAmount);
  extras['itemamount'] = extras['itemamt']!;
  extras['totalitemamount'] = extras['itemamt']!;
  if (rate > 0) {
    final rateText = _money(rate);
    extras['rate'] = rateText;
    extras['metalrate'] = rateText;
    extras['ratepergram'] = rateText;
  }
  return StockItem(
    itemCode: item.itemCode,
    name: item.name,
    rfid: item.rfid,
    gross: extras['grosswt']!,
    net: extras['netwt']!,
    design: item.design,
    extras: extras,
  );
}

double _read(Map<String, String> extras, List<String> keys) {
  for (final key in keys) {
    final value = double.tryParse((extras[key] ?? '').replaceAll(',', '').trim());
    if (value != null) return value;
  }
  return 0;
}

double _first(String raw, double fallback) {
  final value = double.tryParse(raw.replaceAll(',', '').trim());
  if (value != null && value != 0) return value;
  return fallback;
}

double _clamp(double value) => value < 0 ? 0 : value;

String _weight(double value) => value.toStringAsFixed(3);

String _money(double value) => value.toStringAsFixed(2);
