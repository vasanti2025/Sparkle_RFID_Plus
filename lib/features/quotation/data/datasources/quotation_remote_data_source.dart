import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/list_fields.dart';
import '../../../../core/widgets/item_thumb.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/session/app_session.dart';
import '../../domain/entities/customer_record.dart';
import '../../domain/entities/quotation_detail.dart';
import '../../domain/entities/quotation_field.dart';
import '../../domain/entities/quotation_summary.dart';
import '../../domain/quotation_math.dart';
import '../../domain/entities/stock_item.dart';
import 'json_row_parser.dart';

class QuotationRemoteDataSource {
  const QuotationRemoteDataSource(this._api);

  final ApiClient _api;

  Future<CustomerIndex> loadCustomers(String clientCode) async {
    final body = await _api.post(AppConstants.getAllCustomers, {
      'ClientCode': clientCode,
    });
    final rows = _maps(body);
    final records = <CustomerRecord>[];
    for (final row in rows) {
      final first = _text(row, const ['FirstName', 'CustomerName', 'Name']);
      final last = _text(row, const ['LastName']);
      final name = '$first $last'.trim();
      if (name.isEmpty) continue;
      records.add(
        CustomerRecord(
          id: _int(row['Id'] ?? row['CustomerId']),
          name: name,
          mobile: _text(row, const ['Mobile', 'Phone']),
          email: _text(row, const ['Email']),
        ),
      );
    }
    return CustomerIndex(records);
  }

  Future<CustomerRecord> addCustomer({
    required String clientCode,
    required String name,
    required String mobile,
    required String email,
    String pan = '',
    String gst = '',
    String street = '',
    String city = '',
    String state = '',
    String country = '',
    int branchId = 0,
  }) async {
    final parts = name.trim().split(RegExp(r'\s+'));
    final first = parts.first;
    final last = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to add a customer');
    }
    final body = await _api.post(
      AppConstants.addCustomer,
      {
        'FirstName': first,
        'MiddleName': '',
        'LastName': last,
        'Email': email,
        'CustomerLoginId': email,
        'Password': '',
        'Gender': '',
        'CustomerSlabId': 0,
        'CreditPeriodId': 0,
        'RateOfInterestId': 0,
        'Mobile': mobile,
        'OnlineStatus': 'Active',
        'DateOfBirth': '',
        'AdvanceAmount': '0',
        'BalanceAmount': '0',
        'CurrAddStreet': street,
        'Area': '',
        'PerAddTown': '',
        'City': city,
        'CurrAddState': state,
        'CurrAddPincode': '',
        'PerAddStreet': '',
        'PerAddState': '',
        'PerAddPincode': '',
        'Country': country,
        'PerAddCountry': '',
        'AadharNo': '',
        'Discount': '0',
        'CreditPeriod': '0',
        'PanNo': pan,
        'FineGold': '0',
        'FineSilver': '0',
        'GstNo': gst,
        'ClientCode': clientCode,
        'BranchId': branchId,
        'VendorId': 0,
        'Remark': '',
        'AddToVendor': false,
        'Id': 0,
      },
      baseUrl: AppConstants.qaBaseUrl,
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Customer could not be added'}');
    }
    if (body is Map) {
      final message = '${body['Message'] ?? body['message'] ?? ''}'.trim();
      final lower = message.toLowerCase();
      if (lower.contains('error') || lower.contains('fail') || lower.contains('exist')) {
        throw ServerException(message);
      }
    }
    return CustomerRecord(id: _createdId(body), name: name.trim(), mobile: mobile, email: email);
  }

  int _createdId(dynamic body) {
    if (body is! Map) return 0;
    final direct = _int(body['Id'] ?? body['CustomerId']);
    if (direct > 0) return direct;
    final nested = body['Data'] ?? body['data'] ?? body['Customer'];
    if (nested is Map) return _int(nested['Id'] ?? nested['CustomerId']);
    return 0;
  }

  Future<List<({int id, String name})>> loadBranches(String clientCode) async {
    final body = await _api.post(AppConstants.getAllBranchMaster, {
      'ClientCode': clientCode,
    });
    final branches = <({int id, String name})>[];
    for (final row in _maps(body)) {
      final id = _int(row['Id'] ?? row['BranchId']);
      final name = _text(row, const ['BranchName', 'Name']);
      if (id <= 0 || name.isEmpty) continue;
      branches.add((id: id, name: name));
    }
    return branches;
  }

  Future<List<StockItem>> searchStock({
    required String clientCode,
    required String query,
    int pageNumber = 1,
    int branchId = 0,
  }) async {
    Future<List<StockItem>> load(int branch) async {
      final body = await _api.post(AppConstants.getAllLabeledStock, {
        'BranchId': branch,
        'CategoryId': 0,
        'ClientCode': clientCode,
        'CounterId': 0,
        'DesignId': 0,
        'FromDate': null,
        'ListType': 'ascending',
        'PageNumber': pageNumber,
        'PageSize': AppConstants.stockPageSize,
        'ProductId': 0,
        'RFIDCode': '',
        'SearchQuery': query,
        'SortColumn': null,
        'Status': 'Active',
        'ToDate': null,
      });
      return _maps(body).map(_stockItem).where((item) => item.identity.isNotEmpty).toList();
    }

    final preferred = branchId > 0 ? branchId : (AppSession.branchId > 0 ? AppSession.branchId : 1);
    final rows = await load(preferred);
    if (rows.isNotEmpty || preferred == 0) return rows;
    return load(0);
  }

  /// Labelled pieces for tags the reader just reported.
  ///
  /// The TID lookup is the same one invoice uses. The labelled-stock call also
  /// sends the code as RFID and item code, because SearchQuery alone misses tags.
  Future<List<StockItem>> lookupScannedStock({
    required String clientCode,
    required List<String> tids,
    required List<String> queries,
  }) async {
    final found = <String, StockItem>{};
    final branchId = AppSession.branchId > 0 ? AppSession.branchId : 1;
    Future<void> lookup(int branch) async {
      final tidList = [for (final tid in tids) tid.trim()].where((tid) => tid.isNotEmpty).take(40).toList();
      if (tidList.isNotEmpty) {
        try {
          final body = await _api.post(AppConstants.labelledStockByTid, {
            'ClientCode': clientCode,
            'BranchId': branch,
            'CompanyId': 0,
            'CounterId': 0,
            'EmployeeId': AppSession.employeeId,
            'TIDNumbers': tidList,
          });
          final rows = _maps(body).map(_stockItem).where((item) => item.identity.isNotEmpty).toList();
          if (rows.isNotEmpty && rows.length <= tidList.length) {
            for (final item in rows) {
              found[item.identity] = item;
            }
            return;
          }
        } catch (_) {}
      }
      for (final query in queries.take(24)) {
        final text = query.trim();
        if (text.isEmpty) continue;
        try {
          final body = await _api.post(AppConstants.getAllLabeledStock, {
            'BranchId': branch,
            'CategoryId': 0,
            'ClientCode': clientCode,
            'CounterId': 0,
            'DesignId': 0,
            'FromDate': null,
            'ListType': 'ascending',
            'PageNumber': 1,
            'PageSize': 20,
            'ProductId': 0,
            'RFIDCode': text,
            'ItemCode': text,
            'SearchQuery': text,
            'SortColumn': null,
            'Status': 'Active',
            'ToDate': null,
          });
          for (final item in _maps(body).map(_stockItem).where((item) => item.identity.isNotEmpty)) {
            if (!_codeHit(item, text)) continue;
            found[item.identity] = item;
          }
        } catch (_) {}
      }
    }

    await lookup(branchId);
    if (found.isEmpty && branchId != 0) await lookup(0);
    return found.values.toList();
  }

  Future<List<StockItem>> labeledStockPage({
    required String clientCode,
    required int pageNumber,
    required int pageSize,
    bool bulk = false,
  }) async {
    final body = _stockBody(clientCode, pageNumber, pageSize, '');
    if (!bulk) {
      return _maps(await _api.post(AppConstants.getAllLabeledStock, body))
          .map(_stockItem)
          .where((item) => item.identity.isNotEmpty)
          .toList();
    }
    final raw = await _api.postRaw(AppConstants.getAllLabeledStock, body);
    final rows = await compute(parseJsonRows, raw);
    return [for (final row in rows) _stockItem(row)].where((item) => item.identity.isNotEmpty).toList();
  }

  Map<String, dynamic> _stockBody(
    String clientCode,
    int pageNumber,
    int pageSize,
    String query,
  ) {
    return {
      'BranchId': 1,
      'CategoryId': 0,
      'ClientCode': clientCode,
      'CounterId': 0,
      'DesignId': 0,
      'FromDate': null,
      'ListType': 'ascending',
      'PageNumber': pageNumber,
      'PageNo': pageNumber,
      'PageSize': pageSize,
      'PageCount': pageSize,
      'ProductId': 0,
      'RFIDCode': '',
      'SearchQuery': query,
      'SortColumn': null,
      'Status': 'Active',
      'ToDate': null,
    };
  }

  Future<List<QuotationSummary>> quotationPage({
    required String clientCode,
    required int pageNumber,
    required int pageSize,
    bool bulk = false,
  }) async {
    final body = {
      'ClientCode': clientCode,
      'BranchId': AppSession.branchId > 0 ? AppSession.branchId : 1,
      'SearchQuery': '',
      'PageNumber': pageNumber,
      'PageNo': pageNumber,
      'PageSize': pageSize,
      'PageCount': pageSize,
    };
    final rows = bulk
        ? await compute(parseJsonRows, await _api.postRaw(AppConstants.getAllQuotation, body))
        : _quotationRows(await _api.post(AppConstants.getAllQuotation, body));
    return [for (final row in rows) _summary(row)].where((row) => row.id != 0 || row.number.isNotEmpty).toList();
  }

  /// List rows only. A wrapper the page parser does not know must not hide the list.
  List<Map<String, dynamic>> _quotationRows(dynamic body) {
    try {
      final rows = _maps(body);
      if (rows.isNotEmpty) return rows;
    } catch (_) {}
    return _looseRows(body, 0);
  }

  List<Map<String, dynamic>> _looseRows(dynamic body, int depth) {
    if (depth > 4 || body == null) return const [];
    if (body is List) {
      return body.whereType<Map>().map(Map<String, dynamic>.from).toList();
    }
    if (body is Map) {
      for (final value in body.values) {
        if (value is! List && value is! Map) continue;
        final rows = _looseRows(value, depth + 1);
        if (rows.isNotEmpty) return rows;
      }
    }
    return const [];
  }

  QuotationSummary _summary(Map<String, dynamic> row) {
    final customer = _customerName(row);
    final netAmount = _text(row, const ['TotalNetAmount']);
    final total = _text(row, const ['TotalAmount']);
    final items = _itemRows(row);
    final qty = _text(row, const ['Qty', 'QuotationCount', 'Pieces', 'TotalPieces']);
    final pieces = int.tryParse(qty.split('.').first) ?? (items.isEmpty ? 0 : items.length);
    var gross = _text(row, const ['GrossWt', 'GrossWeight', 'TotalGrossWt']);
    var net = _text(row, const ['NetWt', 'NetWeight', 'TotalNetWt']);
    if (gross.isEmpty && items.isNotEmpty) gross = _sumText(items, const ['GrossWt', 'GrossWeight']);
    if (net.isEmpty && items.isNotEmpty) net = _sumText(items, const ['NetWt', 'NetWeight']);
    return QuotationSummary(
      id: _positiveId(row, const ['Id', 'QuotationId']),
      number: _text(row, const ['QuotationNo', 'QuotationNumber']),
      customerName: customer,
      amount: netAmount.isNotEmpty ? netAmount : total,
      branch: _branchName(row),
      date: _text(row, const ['QuotationDate', 'Date', 'CreatedOn']),
      pieces: pieces,
      gross: gross,
      net: net,
      fields: listScalarFields(row),
      image: _leadImage(items, row),
      productName: _leadName(items),
      codes: [
        ...stockCodesIn(items),
        ...stockLookupCodes([
          {
            for (final entry in row.entries)
              if (entry.value is! Map && entry.value is! List) entry.key: '${entry.value ?? ''}',
          },
        ]),
      ],
    );
  }

  String _leadImage(List<Map<String, dynamic>> items, Map<String, dynamic> header) {
    for (final item in items) {
      final image = mapImage(item);
      if (image.isNotEmpty) return image;
    }
    return mapImage(header);
  }

  String _leadName(List<Map<String, dynamic>> items) {
    for (final item in items) {
      final name = _text(item, const ['ProductName', 'productName', 'ItemName', 'DesignName', 'Name']);
      if (name.isNotEmpty) return name;
    }
    return '';
  }

  String _branchName(Map<String, dynamic> row) {
    final named = _clean(_text(row, const ['BranchName', 'Branch']));
    if (named.isNotEmpty && int.tryParse(named) == null) return named;
    for (final key in const ['Branch', 'branch', 'BranchDetails']) {
      final nested = row[key];
      if (nested is! Map) continue;
      final value = _clean(_text(Map<String, dynamic>.from(nested), const ['BranchName', 'Name']));
      if (value.isNotEmpty) return value;
    }
    return int.tryParse(named) == null ? named : '';
  }

  String _sumText(List<Map<String, dynamic>> rows, List<String> keys) {
    var total = 0.0;
    var found = false;
    for (final row in rows) {
      final text = _text(row, keys);
      final value = double.tryParse(text);
      if (value == null) continue;
      total += value;
      found = true;
    }
    if (!found) return '';
    return total.toStringAsFixed(3);
  }

  String _nestedText(Map<String, dynamic> row, List<String> keys) {
    final direct = _clean(_text(row, keys));
    if (direct.isNotEmpty) return direct;
    for (final key in const ['Customer', 'customer', 'CustomerDetails']) {
      final nested = row[key];
      if (nested is! Map) continue;
      final value = _clean(_text(Map<String, dynamic>.from(nested), keys));
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String _customerName(Map<String, dynamic> row) {
    final named = _clean(_text(row, const ['CustomerName', 'Name']));
    if (named.isNotEmpty) return named;
    final direct = _clean('${_text(row, const ['FirstName'])} ${_text(row, const ['LastName'])}');
    if (direct.isNotEmpty) return direct;
    for (final key in const ['Customer', 'customer', 'CustomerDetails']) {
      final nested = row[key];
      if (nested is! Map) continue;
      final map = Map<String, dynamic>.from(nested);
      final nestedName = _clean(_text(map, const ['CustomerName', 'Name']));
      if (nestedName.isNotEmpty) return nestedName;
      final person = _clean('${_text(map, const ['FirstName'])} ${_text(map, const ['LastName'])}');
      if (person.isNotEmpty) return person;
    }
    return '';
  }

  String _clean(String value) {
    final text = value.trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return '';
    return text;
  }

  Future<QuotationDetail> quotationDetail({
    required String clientCode,
    required int id,
  }) async {
    final branchId = AppSession.branchId > 0 ? AppSession.branchId : 1;
    final body = await _api.post(AppConstants.getQuotationById, {
      'clientCode': clientCode,
      'ClientCode': clientCode,
      'id': id,
      'Id': id,
      'BranchId': branchId,
      'branchId': branchId,
    });
    final source = _detailMap(body);
    final itemRows = _itemRows(source);
    if (itemRows.isNotEmpty) source['QuotationItem'] = itemRows;
    final first = _text(source, const ['FirstName']);
    final last = _text(source, const ['LastName']);
    final named = _customerName(source);
    return QuotationDetail(
      id: _int(source['Id'] ?? id),
      number: _text(source, const ['QuotationNo']),
      customer: CustomerRecord(
        id: _int(source['CustomerId']),
        name: named.isNotEmpty ? named : '$first $last'.trim(),
        mobile: _nestedText(source, const ['MobileNo', 'Mobile']),
        email: _nestedText(source, const ['Email']),
      ),
      items: [
        for (final row in itemRows)
          if (_printableItem(_quotationStockItem(row))) _quotationStockItem(row),
      ],
      gstApplied: _bool(source['GSTApplied'] ?? source['GstApplied']),
      source: source,
    );
  }

  Map<String, dynamic> _detailMap(dynamic body) {
    final decoded = _decodeJson(body);
    if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
      return _detailMap(decoded.first);
    }
    if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      for (final key in const ['data', 'Data', 'result', 'Result', 'quotation', 'Quotation']) {
        final nested = _decodeJson(map[key]);
        if (nested is List && nested.isNotEmpty && nested.first is Map) {
          final source = Map<String, dynamic>.from(nested.first as Map);
          if (_looksLikeQuotation(source)) {
            if (_itemRows(source).isEmpty) {
              final outer = _itemRows(map);
              if (outer.isNotEmpty) source['QuotationItem'] = outer;
            }
            return source;
          }
        }
        if (nested is Map && _looksLikeQuotation(Map<String, dynamic>.from(nested))) {
          final source = Map<String, dynamic>.from(nested);
          if (_itemRows(source).isEmpty) {
            final outer = _itemRows(map);
            if (outer.isNotEmpty) source['QuotationItem'] = outer;
          }
          return source;
        }
      }
      return map;
    }
    throw const ServerException('Quotation could not be opened');
  }

  bool _looksLikeQuotation(Map<String, dynamic> map) {
    return map.containsKey('Id') ||
        map.containsKey('QuotationNo') ||
        map.containsKey('id') ||
        map.containsKey('quotationNo') ||
        _itemRows(map).isNotEmpty;
  }

  dynamic _decodeJson(dynamic value) {
    if (value is! String) return value;
    final text = value.trim();
    if (text.isEmpty || (text[0] != '{' && text[0] != '[')) return value;
    try {
      return jsonDecode(text);
    } catch (_) {
      return value;
    }
  }

  List<Map<String, dynamic>> _itemRows(Map<String, dynamic> source) {
    List<Map<String, dynamic>> mapsOf(dynamic value) {
      final decoded = _decodeJson(value);
      if (decoded is List) {
        return [
          for (final row in decoded)
            if (row is Map) Map<String, dynamic>.from(row),
        ];
      }
      if (decoded is Map) return [Map<String, dynamic>.from(decoded)];
      return const [];
    }

    List<Map<String, dynamic>> read(Map<String, dynamic> map) {
      for (final key in const [
        'QuotationItem',
        'QuotationItems',
        'quotationItem',
        'quotationItems',
        'Items',
        'items',
      ]) {
        final rows = mapsOf(map[key]);
        if (rows.isNotEmpty) return rows;
      }
      return const [];
    }

    final direct = read(source);
    if (direct.isNotEmpty) return direct;
    for (final key in const ['data', 'Data', 'result', 'Result', 'quotation', 'Quotation']) {
      final nested = _decodeJson(source[key]);
      if (nested is Map) {
        final rows = read(Map<String, dynamic>.from(nested));
        if (rows.isNotEmpty) return rows;
      }
      if (nested is List && nested.isNotEmpty && nested.first is Map) {
        final rows = read(Map<String, dynamic>.from(nested.first as Map));
        if (rows.isNotEmpty) return rows;
      }
    }
    return const [];
  }

  bool _printableItem(StockItem item) {
    return item.identity.isNotEmpty || item.name.trim().isNotEmpty || item.design.trim().isNotEmpty;
  }

  Future<String> saveQuotation({
    required String clientCode,
    required CustomerRecord customer,
    required List<StockItem> items,
    required bool gstApplied,
    required double gstRate,
    int id = 0,
    String number = '',
    Map<String, dynamic> source = const {},
    int branchId = 0,
  }) async {
    final quotationNo = id > 0 && number.isNotEmpty ? number : await _nextQuotationNo(clientCode);
    final payload = _quotationPayload(
      clientCode: clientCode,
      customer: customer,
      items: items,
      gstApplied: gstApplied,
      gstRate: gstRate,
      id: id,
      number: quotationNo,
      source: source,
      branchId: branchId,
    );
    final path = id > 0 ? AppConstants.updateQuotation : AppConstants.addQuotation;
    final body = await _api.post(path, payload);
    if (body is Map) {
      final message = '${body['Message'] ?? body['message'] ?? ''}'.trim();
      final lower = message.toLowerCase();
      if (lower.contains('error') || lower.contains('fail') || lower.contains('required')) {
        throw ServerException(message);
      }
      final saved = _text(Map<String, dynamic>.from(body), const ['QuotationNo', 'quotationNo']);
      if (saved.isNotEmpty) return saved;
    }
    return quotationNo;
  }

  Future<void> deleteQuotation({
    required String clientCode,
    required int id,
  }) async {
    final body = await _api.post(AppConstants.deleteQuotation, {
      'Id': id,
      'ClientCode': clientCode,
      'BranchId': 1,
    });
    if (body is Map) {
      final message = '${body['Message'] ?? body['message'] ?? ''}'.trim();
      final lower = message.toLowerCase();
      if (lower.contains('error') || lower.contains('fail') || lower.contains('not found')) {
        throw ServerException(message.isEmpty ? 'Quotation could not be deleted' : message);
      }
    }
  }

  Future<({String name, String address, String gst})> companyProfile(String clientCode) async {
    final body = await _api.post(AppConstants.companyDetails, {'ClientCode': clientCode});
    final rows = _companyRows(body);
    if (rows.isEmpty) return (name: '', address: '', gst: '');
    final row = rows.first;
    final name = _text(row, const ['CompName', 'OrganisationName', 'OrganizationName', 'CompShortName']);
    final address = [
      _text(row, const ['CompRegisteredAddress', 'CompFactoryAddress', 'StreetAddress']),
      _text(row, const ['City', 'Town']),
      _text(row, const ['State']),
      _text(row, const ['Country']),
    ].where((part) => part.isNotEmpty).join(', ');
    final gst = _text(row, const [
      'CompGSTINNo',
      'CompGstinNo',
      'GSTINNo',
      'GSTIN',
      'GSTN',
      'GSTNNo',
      'GSTNo',
      'GstNo',
    ]);
    return (name: name, address: address, gst: gst);
  }

  List<Map<String, dynamic>> _companyRows(dynamic body) {
    try {
      final rows = _maps(body);
      if (rows.isNotEmpty) return rows;
    } catch (_) {}
    if (body is! Map) return const [];
    final map = Map<String, dynamic>.from(body);
    if (_text(map, const ['CompName', 'OrganisationName', 'OrganizationName']).isNotEmpty) {
      return [map];
    }
    for (final key in const ['data', 'Data', 'result', 'Result', 'companies', 'Companies']) {
      final nested = map[key];
      if (nested is Map) return [Map<String, dynamic>.from(nested)];
    }
    return const [];
  }

  Future<String> _nextQuotationNo(String clientCode) async {
    final body = await _api.post(AppConstants.lastQuotationNo, {
      'ClientCode': clientCode,
      'BranchId': 1,
    });
    var last = '';
    if (body is Map) {
      last = '${body['LastQuotationNo'] ?? body['lastQuotationNo'] ?? ''}'.trim();
    }
    final next = (int.tryParse(last) ?? 0) + 1;
    return '$next';
  }

  Map<String, dynamic> _quotationPayload({
    required String clientCode,
    required CustomerRecord customer,
    required List<StockItem> items,
    required bool gstApplied,
    required double gstRate,
    required int id,
    required String number,
    required Map<String, dynamic> source,
    int branchId = 0,
  }) {
    final names = customer.name.trim().split(RegExp(r'\s+'));
    final first = names.isEmpty ? '' : names.first;
    final last = names.length > 1 ? names.sublist(1).join(' ') : first;
    final now = DateTime.now();
    final date =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final priced = [
      for (final item in items) withLinePrice(item, priceLine(item, applyGst: gstApplied, gstFraction: gstRate)),
    ];
    final lines = [
      for (final item in priced) priceLine(item, applyGst: gstApplied, gstFraction: gstRate),
    ];
    final gross = _sum(priced, const ['grosswt', 'grossweight']);
    final stoneWeight = _sum(priced, const ['stonewt', 'stoneweight']);
    final stoneAmount = lines.fold<double>(0, (sum, line) => sum + line.stone);
    final diamondWeight = _sum(priced, const ['diamondwt', 'diamondweight']);
    final diamondAmount = lines.fold<double>(0, (sum, line) => sum + line.diamond);
    final diamondPieces = _sum(priced, const ['diamondpcs', 'diamondpieces']);
    final rateBase = lines.where((line) => !line.mrp).fold<double>(0, (sum, line) => sum + line.item);
    final mrpBase = lines.where((line) => line.mrp).fold<double>(0, (sum, line) => sum + line.total);
    final base = rateBase + mrpBase;
    final gst = lines.where((line) => !line.mrp).fold<double>(0, (sum, line) => sum + line.gst);
    final net = base + gst;
    final savedBranch = branchId > 0 ? branchId : 1;
    final quotationItems = [
      for (final item in priced) _quotationItem(item, customer.id, id, clientCode, savedBranch),
    ];
    final payload = source.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(source);
    payload.removeWhere((key, _) {
      final token = key.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
      return token == 'quotationitem' || token == 'quotationitems' || token == 'items';
    });
    payload.addAll({
      'Id': id,
      'CustomerId': customer.id.toString(),
      'CustomerName': customer.name,
      'FirstName': first,
      'LastName': last,
      'MobileNo': customer.mobile,
      'Email': customer.email,
      'QuotationNo': number,
      'QuotationDate': date,
      'Date': date,
      'GrossWt': gross.toStringAsFixed(3),
      'TotalAmount': base.toStringAsFixed(2),
      'TotalStoneAmount': stoneAmount.toStringAsFixed(2),
      'TotalStoneWeight': stoneWeight.toStringAsFixed(3),
      'TotalStonePieces': '0',
      'TotalDiamondAmount': diamondAmount.toStringAsFixed(2),
      'TotalDiamondWeight': diamondWeight.toStringAsFixed(3),
      'TotalDiamondPieces': diamondPieces.toStringAsFixed(0),
      'GSTApplied': gstApplied ? '1' : '0',
      'TotalGSTAmount': gst.toStringAsFixed(2),
      'TotalNetAmount': net.toStringAsFixed(2),
      'PaymentMode': 'Cash',
      'QuotationItem': quotationItems,
      'ClientCode': clientCode,
      'CompanyId': 1,
      'BranchId': savedBranch,
      'BaseCurrency': 'INR',
      'BillType': 'sale',
      'SaleType': 'quotation',
      'Visibility': 'private',
      'QuotationStatus': 'draft',
      'FinancialYear': '${now.year}',
      'Discount': '0',
      'TDS': '0',
      'CourierCharge': '0',
      'AdditionTaxApplied': '0',
      'AdvanceAmt': '0',
      'ReceivedAmount': '0',
      'BalanceAmount': net.toStringAsFixed(2),
      'CreditAmount': '0',
      'PurchaseStatus': 'pending',
      'CategoryId': 0,
      'CounterId': 1,
      'EmployeeId': int.tryParse(AppSession.userId) ?? 0,
      'VendorId': 0,
      'DeliveryAddress': '',
      'Qty': '${items.length}',
      'QuotationCount': '${items.length}',
      'MRP': net.toStringAsFixed(2),
      'Offer': '0',
    });
    return payload;
  }

  Map<String, dynamic> _quotationItem(
    StockItem item,
    int customerId,
    int quotationId,
    String clientCode,
    int branchId,
  ) {
    String pick(List<String> keys, [String fallback = '0']) {
      for (final key in keys) {
        final value = item.extras[key];
        if (value != null && value.isNotEmpty) return value;
      }
      return fallback;
    }

    final parsedId = int.tryParse(item.extras['quotationitemid'] ?? '') ?? 0;
    final lineId = parsedId > 0 && parsedId < 1000000000 ? parsedId : 0;
    final rfid = item.rfid.trim().isNotEmpty
        ? item.rfid.trim()
        : pick(const ['rfidcode', 'rfid'], '');
    final pieces = pick(const ['pieces', 'pcs', 'quantity'], '1');
    final amount = pick(const ['itemamt', 'itemamount', 'totalitemamount', 'amount']);
    return {
      'Id': quotationId > 0 ? lineId : 0,
      'ItemCode': item.itemCode,
      'SKU': pick(const ['sku'], ''),
      'DesignName': pick(const ['designname', 'design'], item.design),
      'DesignId': pick(const ['designid']),
      'Purity': pick(const ['purity'], ''),
      'PurityId': int.tryParse(pick(const ['purityid'])) ?? 0,
      'GrossWt': pick(const ['grosswt', 'grossweight'], item.gross),
      'NetWt': pick(const ['netwt', 'netweight'], item.net),
      'TotalWt': pick(const ['totalwt', 'totalweight'], item.gross),
      'StoneWt': pick(const ['stonewt', 'stoneweight']),
      'StonePieces': pick(const ['stonepcs', 'stonepieces']),
      'StoneAmount': pick(const ['stoneamt', 'stoneamount']),
      'TotalStoneAmount': pick(const ['stoneamt', 'stoneamount']),
      'DiamondWeight': pick(const ['diamondwt', 'diamondweight']),
      'DiamondPieces': pick(const ['diamondpcs', 'diamondpieces']),
      'DiamondAmount': pick(const ['diamondamt', 'diamondamount']),
      'TotalDiamondAmount': pick(const ['diamondamt', 'diamondamount']),
      'TotalDiamondPieces': pick(const ['diamondpcs', 'diamondpieces']),
      'DiamondClarity': pick(const ['diamondclarity'], ''),
      'DiamondColour': pick(const ['diamondcolour', 'diamondcolor'], ''),
      'Pieces': pieces,
      'Quantity': pick(const ['quantity', 'pieces', 'pcs'], pieces),
      'MetalRate': pick(const ['rate', 'metalrate', 'goldrate', 'ratepergram']),
      'RatePerGram': pick(const ['ratepergram', 'rate', 'metalrate', 'goldrate']),
      'MetalAmount': pick(const ['metalamt', 'metalamount']),
      'MakingPerGram': pick(const ['makingpergram'], ''),
      'MakingPercentage': pick(const ['makingpercent', 'makingpercentage'], ''),
      'MakingFixedAmt': pick(const ['makingfixedamt', 'fixmaking'], ''),
      'MakingFixedWastage': pick(const ['makingfixedwastage', 'fixwastage'], ''),
      'MakingCharg': pick(const ['makingamt', 'makingamount', 'makingcharg']),
      'TotalItemAmount': amount,
      'Amount': amount,
      'GSTAmount': pick(const ['taxamt', 'gstamt', 'gstamount', 'taxamount'], '0'),
      'TotalItemAmountWithTax': pick(const ['totalwithtax', 'totalitemamountwithtax'], amount),
      'Description': pick(const ['description', 'productname'], item.name),
      'BillType': 'sale',
      'CategoryId': int.tryParse(pick(const ['categoryid'])) ?? 0,
      'CategoryName': pick(const ['categoryname'], ''),
      'ProductId': int.tryParse(pick(const ['productid'])) ?? 0,
      'ProductName': pick(const ['productname', 'name'], item.name),
      'CustomerId': customerId,
      'QuotationItemId': lineId,
      'Quotationid': quotationId,
      'LabelledStockId': int.tryParse(pick(const ['labelledstockid', 'labeledstockid', 'stockid'])) ?? 0,
      'TIDNumber': pick(const ['tidnumber', 'tid'], rfid),
      'RFIDCode': rfid,
      'ClientCode': clientCode,
      'BranchId': branchId,
      'CreatedOn': DateTime.now().toIso8601String(),
      'Stones': const [],
      'MRP': pick(const ['mrp'], ''),
    };
  }

  double _sum(List<StockItem> items, List<String> keys) {
    var total = 0.0;
    for (final item in items) {
      for (final key in keys) {
        final value = double.tryParse(item.extras[key] ?? '');
        if (value != null) {
          total += value;
          break;
        }
      }
    }
    return total;
  }

  Future<List<QuotationField>> loadPosFields({
    required String clientCode,
    required String userId,
    String pageName = AppConstants.quotationPageName,
  }) async {
    final requested = pageName.toLowerCase();
    final orderPage = requested == AppConstants.orderPageName;
    final mobilePage = orderPage || requested == AppConstants.grnPageName;
    final body = await _api.post(
      AppConstants.userPermissions,
      mobilePage
          ? {
              'ClientCode': clientCode,
              'PageName': pageName,
              'isMobView': true,
            }
          : {
              'ClientCode': clientCode,
              'UserId': int.tryParse(userId) ?? userId,
              'isMobView': true,
              'PageName': pageName,
              'visibility': 'Visible',
            },
    );
    final modules = _modules(body);
    final fields = <QuotationField>[];
    final seenOrderFields = <String>{};
    for (final module in modules) {
      final page = '${module['PageName'] ?? ''}'.toLowerCase();
      if (page.isNotEmpty && page != requested) continue;
      final controls = module['PageControls'];
      if (controls is! List) continue;
      for (final raw in controls) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        final visibility = '${row['visibility'] ?? ''}'.toLowerCase();
        if (visibility == 'hidden' || visibility == 'none') continue;
        final key = '${row['key'] ?? ''}'.trim();
        if (key.isEmpty) continue;
        if (orderPage) {
          final place = '${row['place'] ?? 'middle'}'.toLowerCase();
          if (!seenOrderFields.add('$place|$key')) continue;
        }
        final editable = '${row['isEditable'] ?? row['IsEditable'] ?? 'true'}'
            .toLowerCase();
        final markedReadOnly = editable == 'false' ||
            _bool(row['readOnly'] ?? row['ReadOnly'] ?? row['isReadOnly']);
        fields.add(
          QuotationField(
            key: key,
            label: '${row['label'] ?? key}',
            placeholder: '${row['placeholder'] ?? ''}',
            place: '${row['place'] ?? 'middle'}'.toLowerCase(),
            priority: _int(row['priority']),
            type: '${row['type'] ?? 'text'}',
            readOnly: orderPage
                ? markedReadOnly || visibility == 'readonly' || visibility == 'read'
                : markedReadOnly,
            suffix: _text(row, const ['suffix', 'Suffix', 'unit', 'Unit']),
          ),
        );
      }
    }
    fields.sort((a, b) => a.priority.compareTo(b.priority));
    return fields;
  }

  bool _codeHit(StockItem item, String query) {
    final needle = query.trim().toLowerCase().replaceAll(RegExp(r'[\s\-:]'), '');
    if (needle.length < 2) return false;
    final values = <String>[item.itemCode, item.rfid, ...item.extras.values];
    for (final value in values) {
      final text = value.trim().toLowerCase().replaceAll(RegExp(r'[\s\-:]'), '');
      if (text.isEmpty) continue;
      if (text == needle || (needle.length >= 4 && (text.endsWith(needle) || needle.endsWith(text)))) return true;
    }
    return false;
  }

  StockItem _quotationStockItem(Map<String, dynamic> row) {
    final item = _stockItem(row);
    final primary = _int(row['Id']);
    final lineId = primary > 0 ? primary : _int(row['QuotationItemId']);
    final extras = Map<String, String>.from(item.extras);
    if (lineId > 0) extras['quotationitemid'] = '$lineId';
    var code = item.itemCode.isNotEmpty
        ? item.itemCode
        : (item.rfid.isNotEmpty ? item.rfid : (lineId > 0 ? '$lineId' : ''));
    if (code.isEmpty) code = item.name.isNotEmpty ? item.name : item.design;
    return StockItem(
      itemCode: code,
      name: item.name,
      rfid: item.rfid,
      gross: item.gross,
      net: item.net,
      design: item.design,
      extras: extras,
    );
  }

  StockItem _stockItem(Map<String, dynamic> row) {
    final extras = <String, String>{};
    row.forEach((key, value) {
      if (value is List || value is Map) {
        final image = mapImage({key: value});
        if (image.isNotEmpty) {
          extras[_token(key)] = image;
          return;
        }
      }
      final text = '$value'.trim();
      if (text.isEmpty || text == 'null') return;
      extras[_token(key)] = text;
    });
    final itemCode = _text(row, const ['ItemCode', 'itemCode']);
    final design = _text(row, const ['DesignName', 'Design']);
    final gross = _text(row, const ['GrossWt', 'GrossWeight']);
    final net = _text(row, const ['NetWt', 'NetWeight']);
    final rfid = _text(row, const ['RFIDCode', 'TIDNumber', 'TidNumber']);
    final name = _text(row, const ['ProductName', 'DesignName', 'ItemName', 'Name']);
    extras.putIfAbsent('itemcode', () => itemCode);
    extras.putIfAbsent('designname', () => design);
    extras.putIfAbsent('grosswt', () => gross);
    extras.putIfAbsent('netwt', () => net);
    extras.putIfAbsent('rfid', () => rfid);
    extras.putIfAbsent('productname', () => name);
    final photo = mapImage(row);
    if (photo.isNotEmpty) extras['images'] = photo;
    _copyAlias(extras, 'purityname', 'purity');
    _copyAlias(extras, 'category', 'categoryname');
    _copyAlias(extras, 'pcs', 'pieces');
    _copyAlias(extras, 'quantity', 'pieces');
    _copyAlias(extras, 'totalweight', 'totalwt');
    _copyAlias(extras, 'makingpercentage', 'makingpercent');
    _copyAlias(extras, 'wastage', 'makingpercent');
    _copyAlias(extras, 'finewastagewt', 'finepluswt');
    _copyAlias(extras, 'metalrate', 'rate');
    _copyAlias(extras, 'goldrate', 'rate');
    _copyAlias(extras, 'ratepergram', 'rate');
    _copyAlias(extras, 'todaysrate', 'rate');
    _copyAlias(extras, 'metalamount', 'metalamt');
    _copyAlias(extras, 'makingcharg', 'makingamt');
    _copyAlias(extras, 'makingamount', 'makingamt');
    _copyAlias(extras, 'makingpercentage', 'makingpercent');
    _copyAlias(extras, 'totalitemamount', 'itemamt');
    _copyAlias(extras, 'totalstoneamount', 'stoneamt');
    _copyAlias(extras, 'totaldiamondamount', 'diamondamt');
    _copyAlias(extras, 'diamondsellrate', 'diamondrate');
    _copyAlias(extras, 'diamondsellamount', 'diamondamt');
    _copyAlias(extras, 'diamondweight', 'diamondwt');
    _copyAlias(extras, 'totaldiamondweight', 'diamondwt');
    _copyAlias(extras, 'diawt', 'diamondwt');
    _copyAlias(extras, 'stoneweight', 'stonewt');
    _copyAlias(extras, 'totalstoneweight', 'stonewt');
    _copyAlias(extras, 'branchid', 'branchid');
    extras.removeWhere((_, value) => value.isEmpty);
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

  void _copyAlias(Map<String, String> extras, String from, String to) {
    final value = extras[from];
    if (value != null && value.isNotEmpty) extras.putIfAbsent(to, () => value);
  }

  String _token(String value) =>
      value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  bool _bool(dynamic value) {
    final text = '$value'.toLowerCase();
    return text == 'true' || text == '1' || text == 'yes';
  }

  List<Map<String, dynamic>> _modules(dynamic body) {
    if (body is List) {
      return body.whereType<Map>().map((row) {
        final map = Map<String, dynamic>.from(row);
        final nested = map['Modules'];
        if (nested is List) {
          return nested.whereType<Map>().map(Map<String, dynamic>.from).toList();
        }
        return <Map<String, dynamic>>[map];
      }).expand((rows) => rows).toList();
    }
    if (body is Map) {
      final map = Map<String, dynamic>.from(body);
      final nested = map['Modules'] ?? map['data'] ?? map['Data'];
      if (nested != null) return _modules(nested);
    }
    return const [];
  }

  List<Map<String, dynamic>> _maps(dynamic body, [int depth = 0]) {
    if (depth > 4 || body == null) return const [];
    if (body is List) {
      return body.whereType<Map>().map(Map<String, dynamic>.from).toList();
    }
    if (body is Map) {
      final map = Map<String, dynamic>.from(body);
      for (final key in const [
        'data',
        'Data',
        'items',
        'Items',
        'result',
        'Result',
        'customers',
        'Customers',
      ]) {
        final nested = map[key];
        if (nested is List) return _maps(nested, depth + 1);
        if (nested is Map) {
          final inner = _maps(nested, depth + 1);
          if (inner.isNotEmpty) return inner;
        }
      }
    }
    throw const ServerException('Unexpected QA response');
  }

  String _text(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final value = row[key];
      if (value != null && '$value'.trim().isNotEmpty && '$value'.trim().toLowerCase() != 'null') {
        return '$value'.trim();
      }
    }
    final wanted = keys.map((key) => key.toLowerCase()).toSet();
    for (final entry in row.entries) {
      if (!wanted.contains(entry.key.toLowerCase())) continue;
      final text = '${entry.value ?? ''}'.trim();
      if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
    }
    return '';
  }

  int _positiveId(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final id = _int(_text(row, [key]));
      if (id != 0) return id;
    }
    return 0;
  }

  int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }
}
