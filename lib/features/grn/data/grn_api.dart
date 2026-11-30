import 'dart:convert';

import '../../../core/constants/app_constants.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../quotation/domain/entities/stock_item.dart';

class GrnVendor {
  const GrnVendor({required this.id, required this.name, this.firm = ''});

  final int id;
  final String name;
  final String firm;
}

class GrnListRow {
  const GrnListRow({required this.id, required this.values});

  final int id;
  final Map<String, String> values;

  String field(String key) {
    final direct = values[key];
    if (direct != null && direct.isNotEmpty) return direct;
    for (final name in _aliases[key] ?? const <String>[]) {
      final value = values[name];
      if (value != null && value.isNotEmpty) return value;
    }
    return '';
  }

  static const _aliases = <String, List<String>>{
    'InvoiceNo': ['VoucherNo', 'PurchaseNo', 'GRNNo'],
    'PurchaseOrderNo': ['OrderNo'],
    'VendorName': ['FirmName'],
    'PurchaseDate': ['InvoiceDate', 'Date'],
    'LotNumber': ['LotNo'],
    'TotalGrossWt': ['GrossWt'],
    'TotalNetWt': ['NetWt'],
    'PurchaseStatus': ['Status'],
    'Remark': ['Description'],
    'Description': ['Remark'],
  };
}

class GrnApi {
  GrnApi({ApiClient? client}) : _api = client ?? ApiClient();

  final ApiClient _api;

  Future<List<GrnVendor>> vendors(String clientCode) async {
    final body = await _api.post(AppConstants.getAllPartyDetails, {
      'ClientCode': clientCode,
    });
    _failIfRejected(body);
    return _rows(body).map((row) {
      final id = _int(row, const ['Id', 'VendorId', 'PartyId']);
      final name = _text(row, const ['VendorName', 'FirmName', 'Name']);
      return GrnVendor(
        id: id,
        name: name,
        firm: _text(row, const ['FirmName']),
      );
    }).where((vendor) => vendor.id > 0 && vendor.name.isNotEmpty).toList();
  }

  Future<GrnVendor> addVendor({
    required String clientCode,
    required String name,
    required String firm,
    required String type,
    required String mobile,
    required String email,
    required String pan,
    required String gst,
    required String aadhar,
    required String street,
    required String city,
    required String state,
    required String country,
    required String pincode,
    required int branchId,
  }) async {
    final body = await _api.post(AppConstants.addPartyDetails, {
      'ClientCode': clientCode,
      'VendorName': name,
      'FirmName': firm.isEmpty ? name : firm,
      'VendorType': type,
      'Mobile': mobile,
      'ContactNo': mobile,
      'Email': email,
      'PanNo': pan,
      'GstNo': gst,
      'AadharNo': aadhar,
      'CurrAddStreet': street,
      'Address': street,
      'City': city,
      'State': state,
      'Country': country,
      'Pincode': pincode,
      'BranchId': branchId,
      'Status': 'Active',
    });
    _failIfRejected(body);
    final createdId = _id(body);
    if (createdId > 0) {
      return GrnVendor(id: createdId, name: name, firm: firm);
    }
    final all = await vendors(clientCode);
    for (final vendor in all) {
      if (vendor.name.toLowerCase() == name.toLowerCase()) return vendor;
    }
    throw const ServerException('Vendor was saved, but it could not be selected.');
  }

  Future<List<GrnListRow>> list({
    required String clientCode,
    required int branchId,
  }) async {
    final body = await _api.post(AppConstants.getAllRdPurchase, {
      'ClientCode': clientCode,
      'PurchaseStatus': 'GRN',
      'BranchId': branchId,
      'VendorId': 0,
      'CategoryId': 0,
      'ProductId': 0,
      'ProductName': null,
      'DesignId': 0,
      'DesignName': null,
      'PurityId': 0,
      'PurityName': null,
    });
    _failIfRejected(body);
    final rows = _rows(body).map((row) {
      final values = <String, String>{};
      row.forEach((key, value) {
        if (value == null || value is Map || value is List) return;
        final text = '$value'.trim();
        if (text.isEmpty || text == 'null') return;
        values[key] = text;
      });
      return GrnListRow(
        id: _int(row, const ['Id', 'PurchaseId']),
        values: values,
      );
    }).where((row) => row.id > 0).toList();
    rows.sort((a, b) => b.id.compareTo(a.id));
    return rows;
  }

  /// Columns the web currently shows for this user on GRN Entries List.
  Future<List<({String key, String label})>> visibleColumns({
    required String clientCode,
    required String userId,
  }) async {
    final parsed = int.tryParse(userId);
    final body = await _api.post(AppConstants.getAllDynamicColumnSelection, {
      'ClientCode': clientCode,
      'UserId': parsed ?? userId,
      'PageName': 'GRNEntriesList',
    });
    _failIfRejected(body);
    final rows = _columnRows(body);
    if (rows.isEmpty) return const [];
    var raw = rows.first['ColumnsObj'] ?? rows.first['columnsObj'];
    if (raw is String && raw.trim().startsWith('[')) {
      raw = jsonDecode(raw);
    }
    if (raw is! List) return const [];
    final columns = <({String key, String label})>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final key = '${item['key'] ?? item['Key'] ?? ''}'.trim();
      if (key.isEmpty) continue;
      final label = '${item['label'] ?? item['Label'] ?? ''}'.trim();
      columns.add((key: key, label: label));
    }
    return columns;
  }

  List<Map<String, dynamic>> _columnRows(dynamic body) {
    if (body is List) {
      final rows = body.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
      if (rows.length == 1 && (rows.first.containsKey('key') || rows.first.containsKey('Key'))) {
        return [
          {'ColumnsObj': rows},
        ];
      }
      if (rows.isNotEmpty && rows.every((row) => row.containsKey('key') || row.containsKey('Key'))) {
        return [
          {'ColumnsObj': rows},
        ];
      }
      return rows;
    }
    if (body is Map) {
      final row = Map<String, dynamic>.from(body);
      if (row.containsKey('ColumnsObj') || row.containsKey('columnsObj')) return [row];
      for (final key in const ['Data', 'data', 'Result', 'result', 'Items', 'items']) {
        if (!row.containsKey(key)) continue;
        final found = _columnRows(row[key]);
        if (found.isNotEmpty) return found;
      }
    }
    return const [];
  }

  Future<String> nextLot(String clientCode, int branchId) async {
    final body = await _api.post(AppConstants.lastLotNumber, {
      'ClientCode': clientCode,
      'BranchId': branchId,
    });
    _failIfRejected(body);
    final last = _lastLot(body);
    return '${last > 0 ? last + 1 : 1}';
  }

  Future<({Map<String, dynamic> header, List<StockItem> items})> load({
    required String clientCode,
    required int id,
  }) async {
    final headerBody = await _api.post(AppConstants.getRdPurchaseById, {
      'ClientCode': clientCode,
      'Id': id,
      'PurchaseId': id,
    });
    _failIfRejected(headerBody);
    final headers = _rows(headerBody);
    final header = headers.isEmpty ? <String, dynamic>{} : headers.first;
    final itemBody = await _api.post(AppConstants.getRdPurchaseItems, {
      'ClientCode': clientCode,
      'Id': id,
      'PurchaseId': id,
    });
    _failIfRejected(itemBody);
    final items = _rows(itemBody).map(_stock).where((item) => item.identity.isNotEmpty).toList();
    return (header: header, items: items);
  }

  Future<int> save({
    required String clientCode,
    required int id,
    required int vendorId,
    required String vendorName,
    required int branchId,
    required String invoiceNo,
    required String lotNo,
    required String date,
    required String orderNo,
    required bool addToStock,
    required bool hallmarked,
    required int employeeId,
    required List<StockItem> items,
  }) async {
    final editing = id > 0;
    final header = <String, dynamic>{
      'ClientCode': clientCode,
      'VendorId': vendorId,
      'VendorName': vendorName,
      'BranchId': branchId,
      'InvoiceNo': invoiceNo,
      'LotNumber': lotNo,
      'PurchaseDate': date,
      'PurchaseOrderNo': orderNo,
      'PurchaseStatus': 'GRN',
      'directAddStock': addToStock,
      'AddToStock': addToStock,
      'IsHallMark': hallmarked,
      'IsHallmarked': hallmarked,
      'EmployeeId': employeeId,
      'TotalGrossWt': _sum(items, const ['grosswt', 'grossweight'], (item) => item.gross),
      'TotalNetWt': _sum(items, const ['netwt', 'netweight'], (item) => item.net),
      'TotalStoneWeight': _sum(items, const ['totalstoneweight', 'stonewt', 'stoneweight']),
      'TotalDiamondWeight': _sum(items, const ['diamondweight', 'diamondwt']),
      'TotalFineWithWstageWt': _sum(items, const ['finewastagewt', 'totalfinewithwstagewt']),
      'TotalPurchaseAmount': _sum(items, const ['itemamt', 'totalitemamt', 'totalitemamount']),
    };
    if (editing) header['Id'] = id;
    final headerBody = await _api.post(
      editing ? AppConstants.updateRdPurchaseOnly : AppConstants.addRdPurchaseOnly,
      header,
    );
    _failIfRejected(headerBody);
    final purchaseId = editing ? id : _id(headerBody);
    if (purchaseId <= 0) {
      throw const ServerException('GRN was saved, but the entry number was missing.');
    }
    final rows = items.map((item) => _item(item, purchaseId, clientCode)).toList();
    if (rows.isNotEmpty) {
      final itemBody = await _api.postBody(
        editing ? AppConstants.updateRdPurchaseItem : AppConstants.addRdPurchaseItem,
        rows,
      );
      _failIfRejected(itemBody);
    }
    return purchaseId;
  }

  Map<String, dynamic> _item(StockItem item, int purchaseId, String clientCode) {
    String pick(List<String> keys) {
      for (final key in keys) {
        final value = item.extras[key];
        if (value != null && value.trim().isNotEmpty) return value.trim();
      }
      return '';
    }

    double amount(List<String> keys, [String fallback = '']) {
      final raw = pick(keys);
      return double.tryParse(raw.isEmpty ? fallback : raw) ?? 0;
    }

    return {
      'ClientCode': clientCode,
      'PurchaseId': purchaseId,
      'PurchaseStatus': 'GRN',
      'ItemCode': item.itemCode,
      'RFIDCode': item.rfid,
      'ProductName': item.name,
      'CategoryName': pick(const ['categoryname', 'category']),
      'DesignName': item.design,
      'PurityName': pick(const ['purityname', 'purity']),
      'Pieces': amount(const ['pieces', 'qty'], '1'),
      'GrossWt': amount(const ['grosswt', 'grossweight'], item.gross),
      'NetWt': amount(const ['netwt', 'netweight'], item.net),
      'TotalStoneWeight': amount(const ['totalstoneweight', 'stonewt', 'stoneweight']),
      'DiamondWeight': amount(const ['diamondweight', 'diamondwt']),
      'FinePercent': amount(const ['finepercent']),
      'WastagePercent': amount(const ['wastagepercent']),
      'FineWt': amount(const ['finewt']),
      'FineWastageWt': amount(const ['finewastagewt', 'totalfinewithwstagewt']),
      'MetalRate': amount(const ['metalrate', 'ratepergram', 'rate']),
      'MakingPerGram': amount(const ['makingpergram']),
      'MakingPercentage': amount(const ['makingpercentage', 'makingpercent']),
      'MakingFixedAmt': amount(const ['makingfixedamt', 'fixedmaking']),
      'StoneAmount': amount(const ['stoneamount', 'stoneamt']),
      'DiamondAmount': amount(const ['diamondamount', 'diamondamt']),
      'ItemAmt': amount(const ['itemamt', 'totalitemamt', 'totalitemamount']),
      'HallmarkAmount': amount(const ['hallmarkamount', 'huidamount']),
      'PackingWeight': amount(const ['packingweight', 'packingwt']),
      'TagWt': amount(const ['tagwt']),
    };
  }

  StockItem _stock(Map<String, dynamic> row) {
    final extras = <String, String>{};
    row.forEach((key, value) {
      final text = '$value'.trim();
      if (text.isEmpty || text == 'null') return;
      extras[_token(key)] = text;
    });
    final itemCode = _text(row, const ['ItemCode', 'itemCode']);
    final design = _text(row, const ['DesignName', 'Design']);
    final gross = _text(row, const ['GrossWt', 'GrossWeight']);
    final net = _text(row, const ['NetWt', 'NetWeight']);
    final rfid = _text(row, const ['RFIDCode', 'TIDNumber']);
    final name = _text(row, const ['ProductName', 'DesignName', 'ItemName', 'Name']);
    return StockItem(
      itemCode: itemCode,
      name: name,
      rfid: rfid,
      gross: gross,
      net: net,
      design: design,
      extras: extras,
    );
  }

  double _sum(
    List<StockItem> items,
    List<String> keys, [
    String Function(StockItem item)? fallback,
  ]) {
    var total = 0.0;
    for (final item in items) {
      String raw = '';
      for (final key in keys) {
        final value = item.extras[key];
        if (value != null && value.trim().isNotEmpty) {
          raw = value;
          break;
        }
      }
      if (raw.isEmpty && fallback != null) raw = fallback(item);
      total += double.tryParse(raw) ?? 0;
    }
    return total;
  }

  int _lastLot(dynamic body) {
    if (body is num) return body.toInt();
    if (body is String) {
      return int.tryParse(body.trim()) ?? double.tryParse(body.trim())?.toInt() ?? 0;
    }
    if (body is List) {
      for (final item in body) {
        final number = _lastLot(item);
        if (number > 0) return number;
      }
      return 0;
    }
    if (body is Map) {
      for (final key in const ['LastLotNumber', 'LastLotNo', 'LotNumber']) {
        if (!body.containsKey(key)) continue;
        final number = _lastLot(body[key]);
        if (number > 0) return number;
      }
      for (final key in const ['Data', 'data', 'Result', 'result']) {
        if (!body.containsKey(key)) continue;
        final number = _lastLot(body[key]);
        if (number > 0) return number;
      }
    }
    return 0;
  }

  void _failIfRejected(dynamic body) {
    if (body is! Map) return;
    final status = body['StatusType'] ?? body['statusType'];
    if (status == false || status == 'false') {
      final message = '${body['Message'] ?? body['message'] ?? ''}'.trim();
      throw ServerException(message.isEmpty ? 'The server could not save this GRN.' : message);
    }
  }

  List<Map<String, dynamic>> _rows(dynamic body) {
    if (body is List) {
      return body.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
    }
    if (body is Map) {
      for (final key in const ['Data', 'data', 'Items', 'items', 'Result', 'result']) {
        final value = body[key];
        if (value is List || value is Map) return _rows(value);
      }
      if (body.containsKey('Id') || body.containsKey('InvoiceNo') || body.containsKey('VendorName')) {
        return [Map<String, dynamic>.from(body)];
      }
    }
    return const [];
  }

  int _id(dynamic body) {
    if (body is num) return body.toInt();
    if (body is String) return int.tryParse(body.trim()) ?? 0;
    if (body is Map) {
      final direct = _int(Map<String, dynamic>.from(body), const ['Id', 'PurchaseId', 'id']);
      if (direct > 0) return direct;
      return _id(body['Data'] ?? body['data'] ?? body['Result']);
    }
    return 0;
  }

  int _int(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final number = int.tryParse('${row[key] ?? ''}'.trim());
      if (number != null && number > 0) return number;
    }
    return 0;
  }

  String _text(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final text = '${row[key] ?? ''}'.trim();
      if (text.isNotEmpty && text != 'null') return text;
    }
    return '';
  }

  String _token(String value) => value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
}
