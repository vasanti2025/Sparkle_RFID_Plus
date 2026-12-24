import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/database/product_database.dart';
import '../../../../core/widgets/item_thumb.dart';
import '../../../../core/utils/record_time.dart';
import '../../products/data/datasources/product_local_data_source.dart';
import '../domain/entities/quotation_summary.dart';
import '../domain/entities/stock_item.dart';
import 'datasources/quotation_remote_data_source.dart';

const _photoKeys = {
  'images',
  'image',
  'imageurl',
  'imageurls',
  'imagepath',
  'productimage',
  'itemimage',
  'photo',
};

/// Keeps a large labelled-stock catalogue in memory.
///
/// The first page is shown immediately. The rest is appended without another
/// loading state, and later opens reuse the same rows.
class LabeledStockIndex {
  LabeledStockIndex(this._remote);

  final QuotationRemoteDataSource _remote;
  String clientCode = '';
  List<StockItem> rows = const [];
  Future<void>? _job;
  int _stockGeneration = 0;
  int _indexedGeneration = -1;
  Map<String, StockItem> _tagMap = const {};
  Map<String, String> _storedPhotos = const {};

  bool readyFor(String code) => clientCode == code && rows.isNotEmpty;
  var _showingBulk = false;

  void _replaceRows(List<StockItem> next) {
    rows = [for (final item in next) _withStoredPhoto(item)];
    _stockGeneration++;
  }

  /// Photo saved with the synced labelled-stock row, even when this catalogue
  /// page was loaded for another branch and that API row has no Images value.
  String storedPhoto(Iterable<String> codes) {
    for (final raw in codes) {
      final code = raw.trim().toLowerCase();
      if (code.isEmpty) continue;
      final photo = _storedPhotos[code];
      if (photo != null && photo.isNotEmpty) return photo;
    }
    return '';
  }

  StockItem _withStoredPhoto(StockItem item) {
    if (namedImage(item.extras).isNotEmpty) return item;
    final photo = storedPhoto([
      item.itemCode,
      item.rfid,
      item.identity,
      item.extras['rfidcode'] ?? '',
      item.extras['tidnumber'] ?? '',
      item.extras['tid'] ?? '',
      item.extras['epc'] ?? '',
    ]);
    if (photo.isEmpty) return item;
    return StockItem(
      itemCode: item.itemCode,
      name: item.name,
      rfid: item.rfid,
      gross: item.gross,
      net: item.net,
      design: item.design,
      extras: {...item.extras, 'images': photo},
    );
  }

  Future<void> _loadStoredPhotos() async {
    final photos = <String, String>{};
    try {
      final database = await ProductDatabase.open();
      var offset = 0;
      const page = 500;
      while (true) {
        final stored = await database.query(
          'synced_records',
          columns: ['item_code', 'rfid', 'payload'],
          where: 'kind = ?',
          whereArgs: ['product'],
          orderBy: 'id',
          limit: page,
          offset: offset,
        );
        if (stored.isEmpty) break;
        for (final row in stored) {
          final decoded = jsonDecode(row['payload'] as String? ?? '{}');
          if (decoded is! Map) continue;
          final payload = Map<String, dynamic>.from(decoded);
          final photo = _storedPhoto(payload);
          if (photo.isEmpty) continue;
          void remember(String? raw) {
            final code = (raw ?? '').trim().toLowerCase();
            if (code.isEmpty || code == 'null') return;
            photos.putIfAbsent(code, () => photo);
          }

          remember(row['item_code'] as String?);
          remember(row['rfid'] as String?);
          remember('${payload['ItemCode'] ?? ''}');
          remember('${payload['RFIDCode'] ?? ''}');
          remember('${payload['TIDNumber'] ?? ''}');
          remember('${payload['EPC'] ?? ''}');
          remember('${payload['BarcodeNumber'] ?? ''}');
        }
        offset += stored.length;
        await Future<void>.delayed(Duration.zero);
        if (stored.length < page) break;
      }
    } catch (_) {}
    _storedPhotos = photos;
    if (rows.isNotEmpty) _replaceRows(rows);
  }

  Map<String, StockItem> _tagIndex() {
    if (_indexedGeneration == _stockGeneration) return _tagMap;
    final map = <String, StockItem>{};
    for (final item in rows) {
      _indexTag(map, item.rfid, item, tid: true);
      _indexTag(map, item.itemCode, item);
      _indexTag(map, item.extras['tidnumber'], item, tid: true);
      _indexTag(map, item.extras['tid'], item, tid: true);
      _indexTag(map, item.extras['tidvalue'], item, tid: true);
      _indexTag(map, item.extras['rfidcode'], item, tid: true);
      _indexTag(map, item.extras['epc'], item, tid: true);
      _indexTag(map, item.extras['epcvalue'], item, tid: true);
      _indexTag(map, item.extras['barcode'], item);
      _indexTag(map, item.extras['barcodenumber'], item);
    }
    _tagMap = map;
    _indexedGeneration = _stockGeneration;
    return map;
  }

  List<StockItem> findTags(Iterable<String> codes) {
    if (rows.isEmpty) return const [];
    final map = _tagIndex();
    final found = <String, StockItem>{};
    for (final raw in codes) {
      final item = _lookupTag(map, raw);
      if (item != null) found[item.identity] = item;
    }
    return found.values.toList();
  }

  bool matchesTag(StockItem item, String raw) {
    return _tagKeysMatch(item.rfid, raw, tid: true) ||
        _tagKeysMatch(item.itemCode, raw) ||
        _tagKeysMatch(item.extras['tidnumber'] ?? '', raw, tid: true) ||
        _tagKeysMatch(item.extras['tid'] ?? '', raw, tid: true) ||
        _tagKeysMatch(item.extras['tidvalue'] ?? '', raw, tid: true) ||
        _tagKeysMatch(item.extras['rfidcode'] ?? '', raw, tid: true) ||
        _tagKeysMatch(item.extras['epc'] ?? '', raw, tid: true) ||
        _tagKeysMatch(item.extras['epcvalue'] ?? '', raw, tid: true) ||
        _tagKeysMatch(item.extras['barcode'] ?? '', raw) ||
        _tagKeysMatch(item.extras['barcodenumber'] ?? '', raw);
  }

  List<StockItem> filter(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return rows;
    final matches = <StockItem>[];
    for (final item in rows) {
      final haystack = '${item.itemCode} ${item.name} ${item.rfid} ${item.design}'.toLowerCase();
      if (haystack.contains(needle)) {
        matches.add(item);
        if (matches.length == 80) break;
      }
    }
    return matches;
  }

  Future<void> warm(String code, void Function() onRows) {
    final pending = _warm(code, onRows);
    return pending;
  }

  Future<void> _warm(String code, void Function() onRows) async {
    final bulk = await _bulkCatalogue();
    if (bulk == _showingBulk && clientCode == code && rows.isNotEmpty && _job == null) {
      await _loadStoredPhotos();
      onRows();
      return;
    }
    if (clientCode == code && _job != null && bulk == _showingBulk) {
      await _job;
      return;
    }
    clientCode = code;
    _showingBulk = bulk;
    await _loadStoredPhotos();
    _replaceRows(const []);
    final job = bulk ? _fillBulk(onRows) : _fill(code, onRows);
    _job = job;
    return job.whenComplete(() {
      if (identical(_job, job)) _job = null;
    });
  }

  Future<bool> _bulkCatalogue() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(productCatalogueSourceKey) == productCatalogueBulk;
  }

  Future<void> _fillBulk(void Function() onRows) async {
    final database = await ProductDatabase.open();
    final loaded = <StockItem>[];
    var offset = 0;
    const page = 500;
    while (true) {
      final rows = await database.query(
        'synced_records',
        columns: ['payload'],
        where: 'kind = ?',
        whereArgs: ['product'],
        orderBy: 'id',
        limit: page,
        offset: offset,
      );
      if (rows.isEmpty) break;
      for (final row in rows) {
        try {
          final decoded = jsonDecode(row['payload'] as String? ?? '{}');
          if (decoded is! Map) continue;
          final item = _stockFromStored(Map<String, dynamic>.from(decoded));
          if (item != null) loaded.add(item);
        } catch (_) {}
      }
      offset += rows.length;
      await Future<void>.delayed(Duration.zero);
      if (rows.length < page) break;
    }
    _replaceRows(loaded);
    onRows();
  }

  StockItem? _stockFromStored(Map<String, dynamic> payload) {
    String text(List<String> keys) {
      for (final key in keys) {
        final value = payload[key]?.toString().trim() ?? '';
        if (value.isNotEmpty && value.toLowerCase() != 'null') return value;
      }
      return '';
    }

    final itemCode = text(const ['ItemCode', 'itemCode']);
    final name = text(const ['ProductName', 'productName']);
    final rfid = text(const ['RFIDCode', 'RfidCode', 'RFID']);
    final epc = text(const ['EPC', 'Epc']);
    if (itemCode.isEmpty && rfid.isEmpty && epc.isEmpty) return null;
    final image = _storedPhoto(payload);
    String rateText(List<String> keys) {
      for (final key in keys) {
        final value = text([key]);
        final amount = double.tryParse(value.replaceAll(',', '')) ?? 0;
        if (amount > 0) return value;
      }
      return '';
    }

    final extras = <String, String>{
      'epc': epc,
      'tidnumber': text(const ['TIDNumber', 'TidNumber']),
      'rfidcode': rfid,
      'categoryname': text(const ['CategoryName']),
      'purity': text(const ['PurityName', 'Purity']),
      'purityname': text(const ['PurityName', 'Purity']),
      'purityid': text(const ['PurityId']),
      'todaysrate': rateText(const ['TodaysRate', 'TodayRate']),
      'rate': rateText(const ['Rate', 'MetalRate', 'TodaysRate', 'TodayRate', 'RatePerGram']),
      'metalrate': rateText(const ['MetalRate', 'Rate', 'TodaysRate']),
      'makingpergram': text(const ['MakingPerGram']),
      'makingpercent': text(const ['MakingPercentage', 'MakingPercent']),
      'makingfixedamt': text(const ['MakingFixedAmt']),
      'makingfixedwastage': text(const ['MakingFixedWastage']),
      'stonewt': text(const ['StoneWt', 'TotalStoneWeight', 'StoneWeight']),
      'branchid': text(const ['BranchId', 'branchId']),
      'stonepcs': text(const ['StonePieces', 'TotalStonePieces', 'StonePcs']),
      'stonepieces': text(const ['StonePieces', 'TotalStonePieces', 'StonePcs']),
      'stoneamt': text(const ['StoneAmount', 'TotalStoneAmount']),
      'diamondwt': text(const ['DiamondWeight', 'TotalDiamondWeight']),
      'diamondpcs': text(const ['DiamondPieces', 'TotalDiamondPieces', 'DiamondPcs']),
      'diamondpieces': text(const ['DiamondPieces', 'TotalDiamondPieces', 'DiamondPcs']),
      'diamondamt': text(const ['DiamondAmount', 'TotalDiamondAmount', 'DiamondSellAmount']),
      'diamondrate': text(const ['DiamondRate', 'DiamondSellRate']),
      'mrp': text(const ['MRP']),
      'grosswt': text(const ['GrossWt', 'GrossWeight']),
      'netwt': text(const ['NetWt', 'NetWeight']),
      if (image.isNotEmpty) 'images': image,
    }..removeWhere((_, value) => value.isEmpty);
    return StockItem(
      itemCode: itemCode.isEmpty ? rfid : itemCode,
      name: name.isEmpty ? itemCode : name,
      rfid: rfid,
      gross: text(const ['GrossWt', 'GrossWeight']),
      net: text(const ['NetWt', 'NetWeight']),
      design: text(const ['DesignName']),
      extras: extras,
    );
  }

  /// Same photo the labelled-stock list uses, including relative server paths.
  String _storedPhoto(Map<String, dynamic> payload) {
    final mapped = mapImage(payload);
    if (mapped.isNotEmpty) return _firstPhoto(mapped);
    for (final entry in payload.entries) {
      final key = entry.key.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
      if (!_photoKeys.contains(key)) continue;
      final value = entry.value;
      final text = value is List ? value.map((part) => '$part').join(',') : '$value';
      final photo = _firstPhoto(text);
      if (photo.isNotEmpty) return photo;
    }
    return '';
  }

  String _firstPhoto(String raw) {
    var text = raw.trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return '';
    if (text.length > 2 && text.startsWith('[') && text.endsWith(']')) {
      text = text.substring(1, text.length - 1).split(',').first.trim();
      if (text.length > 1 &&
          ((text.startsWith('"') && text.endsWith('"')) || (text.startsWith("'") && text.endsWith("'")))) {
        text = text.substring(1, text.length - 1).trim();
      }
    }
    final link = RegExp(r'https?://[^\s"<>\],]+').firstMatch(text);
    if (link != null) return link.group(0)!;
    for (final part in text.split(RegExp(r'[,|]'))) {
      final value = part.trim();
      if (value.isEmpty || value.toLowerCase() == 'null' || value.startsWith('[')) continue;
      if (value.length > 500) continue;
      return value;
    }
    return '';
  }

  Future<void> _fill(String code, void Function() onRows) async {
    final first = await _remote.labeledStockPage(
      clientCode: code,
      pageNumber: 1,
      pageSize: AppConstants.stockPageSize,
    );
    if (clientCode != code) return;
    _replaceRows(first);
    onRows();
    if (first.length < AppConstants.stockPageSize) return;

    List<StockItem> bulk = const [];
    try {
      bulk = await _remote.labeledStockPage(
        clientCode: code,
        pageNumber: 1,
        pageSize: AppConstants.stockBulkSize,
        bulk: true,
      );
    } catch (_) {}
    if (clientCode != code) return;
    if (bulk.length > rows.length) {
      _replaceRows(bulk);
      onRows();
      return;
    }

    final seen = rows.map((item) => item.identity).toSet();
    var page = 2;
    while (clientCode == code && page <= 80) {
      final next = await _remote.labeledStockPage(
        clientCode: code,
        pageNumber: page,
        pageSize: 200,
      );
      if (next.isEmpty) break;
      final added = <StockItem>[];
      for (final item in next) {
        if (seen.add(item.identity)) added.add(item);
      }
      if (added.isNotEmpty) {
        _replaceRows([...rows, ...added]);
        onRows();
      }
      if (next.length < 200) break;
      page++;
    }
  }
}

void _indexTag(Map<String, StockItem> map, String? raw, StockItem item, {bool tid = false}) {
  final compact = _compactTag(raw);
  if (compact.isEmpty) return;
  _indexCompact(map, compact, item);
  for (final alias in _tagAliases(compact, tid: tid)) {
    _indexCompact(map, alias, item);
  }
}

void _indexCompact(Map<String, StockItem> map, String compact, StockItem item) {
  map.putIfAbsent(compact, () => item);
  if (compact.length > 12) {
    map.putIfAbsent(compact.substring(compact.length - 12), () => item);
  }
  if (compact.length > 16) {
    map.putIfAbsent(compact.substring(compact.length - 16), () => item);
  }
  if (compact.length > 24) {
    map.putIfAbsent(compact.substring(compact.length - 24), () => item);
  }
}

StockItem? _lookupTag(Map<String, StockItem> map, String raw) {
  final compact = _compactTag(raw);
  if (compact.isEmpty) return null;
  final direct = _lookupCompact(map, compact);
  if (direct != null) return direct;
  for (final alias in _tagAliases(compact, tid: true)) {
    final match = _lookupCompact(map, alias);
    if (match != null) return match;
  }
  return null;
}

StockItem? _lookupCompact(Map<String, StockItem> map, String compact) {
  final direct = map[compact];
  if (direct != null) return direct;
  if (compact.length > 12) {
    final tail = map[compact.substring(compact.length - 12)];
    if (tail != null) return tail;
  }
  if (compact.length > 16) {
    final tail = map[compact.substring(compact.length - 16)];
    if (tail != null) return tail;
  }
  if (compact.length > 24) {
    final tail = map[compact.substring(compact.length - 24)];
    if (tail != null) return tail;
  }
  return null;
}

bool _tagKeysMatch(String stored, String scanned, {bool tid = false}) {
  final left = _compactTag(stored);
  final right = _compactTag(scanned);
  if (left.isEmpty || right.isEmpty) return false;
  if (left == right) return true;
  final leftNames = {left, ..._tagAliases(left, tid: tid)};
  final rightNames = {right, ..._tagAliases(right, tid: true)};
  if (leftNames.intersection(rightNames).isNotEmpty) return true;
  if (left.length >= 12 && right.length >= 12) {
    final leftTail = left.substring(left.length - 12);
    final rightTail = right.substring(right.length - 12);
    return left.endsWith(rightTail) || right.endsWith(leftTail);
  }
  return false;
}

/// A tag may be stored or scanned with four leading zeros, such as 0000SP28
/// or hex 000053503238. Those zeros are ignored. The rest of the tag is unchanged.
Set<String> _tagAliases(String compact, {required bool tid}) {
  final aliases = <String>{};
  final trimmed = _withoutLeadingTidZeros(compact);
  if (trimmed != compact) aliases.add(trimmed);
  if (tid) {
    for (final source in {compact, trimmed}) {
      final text = _asciiFromHex(source);
      if (text == null) continue;
      aliases.add(text);
      final plain = _withoutLeadingTidZeros(text);
      if (plain != text) aliases.add(plain);
    }
  }
  for (final source in {compact, trimmed}) {
    final hex = _hexFromAscii(source);
    if (hex == null) continue;
    aliases.add(hex);
    aliases.add('0000$hex');
    final padded = _hexFromAscii('0000$source');
    if (padded != null) aliases.add(padded);
  }
  return aliases;
}

String? _asciiFromHex(String compact) {
  if (compact.length < 4 || compact.length.isOdd) return null;
  if (!RegExp(r'^[0-9a-f]+$').hasMatch(compact)) return null;
  // Chainway EPCs that start with E are looked up as-is. Other EPCs are the
  // item code in hex, often padded with 00 bytes. Scan to Display strips those.
  if (compact.startsWith('e')) return null;
  final chars = StringBuffer();
  for (var i = 0; i < compact.length; i += 2) {
    final byte = int.parse(compact.substring(i, i + 2), radix: 16);
    if (byte < 32) continue;
    if (byte > 126) return null;
    chars.writeCharCode(byte);
  }
  final text = chars.toString().trim().toLowerCase();
  if (text.length < 2 || text.length > 32) return null;
  return text;
}

String? _hexFromAscii(String compact) {
  if (compact.length < 2 || compact.length > 20) return null;
  if (!RegExp(r'^[a-z0-9]+$').hasMatch(compact) || !RegExp(r'[a-z]').hasMatch(compact)) {
    return null;
  }
  return compact.toUpperCase().codeUnits.map((unit) => unit.toRadixString(16).padLeft(2, '0')).join();
}

/// Labelled-stock TIDs are sometimes padded with four leading zeros.
String _withoutLeadingTidZeros(String compact) {
  if (compact.startsWith('0000') && compact.length > 4) {
    return compact.substring(4);
  }
  return compact;
}

/// Scan values plus readable item-code forms, such as 000053503238 and SP28.
List<String> scanLookupKeys(String raw) {
  final compact = _compactTag(raw);
  if (compact.isEmpty) return const [];
  final keys = <String>[raw.trim(), ..._tagAliases(compact, tid: true)];
  final seen = <String>{};
  return [for (final key in keys) if (key.isNotEmpty && seen.add(key.toLowerCase())) key];
}

String _compactTag(String? raw) {
  return (raw ?? '').trim().toLowerCase().replaceAll(RegExp(r'[\s\-:]'), '');
}

/// Same first-page-then-fill behaviour for the quotation list.
class QuotationListIndex {
  QuotationListIndex(this._remote);

  final QuotationRemoteDataSource _remote;
  String clientCode = '';
  List<QuotationSummary> rows = const [];
  final Map<String, String> _names = {};
  Future<void>? _job;

  bool readyFor(String code) => clientCode == code && rows.isNotEmpty;

  List<QuotationSummary> filter(String query) {
    final needle = query.trim().toLowerCase();
    final matched = needle.isEmpty
        ? rows.map(_named).toList()
        : [
            for (final row in rows)
              if (_named(row).searchText.contains(needle)) _named(row),
          ];
    matched.sort((a, b) {
      final byDate = recordTime(b.date).compareTo(recordTime(a.date));
      if (byDate != 0) return byDate;
      return b.id.compareTo(a.id);
    });
    return matched;
  }

  void remember({required String number, required String customerName}) {
    final name = customerName.trim();
    if (number.trim().isEmpty || name.isEmpty) return;
    _names[number.trim()] = name;
    rows = [for (final row in rows) _named(row)];
  }

  void remove(int id) {
    rows = [for (final row in rows) if (row.id != id) row];
  }

  String _quotationKey(QuotationSummary row) {
    if (row.id != 0) return 'id:${row.id}';
    return 'no:${row.number}';
  }

  QuotationSummary _named(QuotationSummary row) {
    if (row.customerName.trim().isNotEmpty) return row;
    final remembered = _names[row.number.trim()];
    if (remembered == null || remembered.isEmpty) return row;
    return QuotationSummary(
      id: row.id,
      number: row.number,
      customerName: remembered,
      amount: row.amount,
      branch: row.branch,
      date: row.date,
      pieces: row.pieces,
      gross: row.gross,
      net: row.net,
      fields: row.fields,
      image: row.image,
      productName: row.productName,
      codes: row.codes,
    );
  }

  Future<void> warm(String code, void Function() onRows, {bool refresh = false}) {
    if (!refresh && clientCode == code && rows.isNotEmpty && _job == null) {
      Future<void>.microtask(onRows);
      return Future<void>.value();
    }
    if (!refresh && clientCode == code && _job != null) return _job!;
    clientCode = code;
    final job = _fill(code, onRows);
    _job = job;
    return job.whenComplete(() {
      if (identical(_job, job)) _job = null;
    });
  }

  Future<void> _fill(String code, void Function() onRows) async {
    final first = await _remote.quotationPage(
      clientCode: code,
      pageNumber: 1,
      pageSize: AppConstants.quotationListPageSize,
    );
    if (clientCode != code) return;
    rows = first.map(_named).toList();
    onRows();
    if (first.length < AppConstants.quotationListPageSize) return;

    List<QuotationSummary> bulk = const [];
    try {
      bulk = await _remote.quotationPage(
        clientCode: code,
        pageNumber: 1,
        pageSize: AppConstants.stockBulkSize,
        bulk: true,
      );
    } catch (_) {}
    if (clientCode != code) return;
    if (bulk.length > rows.length) {
      rows = bulk.map(_named).toList();
      onRows();
      return;
    }

    final seen = rows.map(_quotationKey).toSet();
    var page = 2;
    while (clientCode == code && page <= 80) {
      final next = await _remote.quotationPage(
        clientCode: code,
        pageNumber: page,
        pageSize: 200,
      );
      if (next.isEmpty) break;
      final added = <QuotationSummary>[];
      for (final row in next) {
        if (seen.add(_quotationKey(row))) added.add(row);
      }
      if (added.isNotEmpty) {
        rows = [...rows, ...added].map(_named).toList();
        onRows();
      }
      if (next.length < 200) break;
      page++;
    }
  }
}
