import 'dart:convert';

import '../../../core/constants/app_constants.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/session/app_session.dart';
import '../../quotation/domain/entities/customer_record.dart';
import '../domain/invoice_tax.dart';
import '../domain/invoice_form.dart';
import '../domain/invoice_payload.dart';
import 'invoice_mapper.dart';

class InvoiceApi {
  InvoiceApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Future<List<Map<String, dynamic>>> list({
    int pageNumber = 1,
    int pageSize = 25,
    DateTime? from,
    DateTime? to,
    int branchId = 0,
    int counterId = 0,
    String invoiceType = '',
  }) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load invoices');
    }
    final payload = <String, dynamic>{
      'ClientCode': AppSession.clientCode,
      'PageNumber': pageNumber,
      'PageSize': pageSize,
    };
    if (branchId > 0) payload['BranchId'] = branchId;
    if (counterId > 0) payload['CounterId'] = counterId;
    final fromText = _filterDay(from, end: false);
    final toText = _filterDay(to, end: true);
    if (fromText != null) payload['FromDate'] = fromText;
    if (toText != null) payload['ToDate'] = toText;
    final urd = invoiceType == 'URD Invoices';
    if (!urd && invoiceType.isNotEmpty) payload['BillType'] = invoiceType;
    final body = await _client.post(
      urd ? AppConstants.getAllUrdPurchase : AppConstants.getAllInvoice,
      payload,
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Invoices could not be loaded'}');
    }
    final rows = invoiceListRows(body);
    return urd ? [for (final row in rows) _urdListRow(row)] : rows;
  }

  /// One page of invoices for the dashboard. BranchId 0 means all branches.
  /// Pages stay small so the full invoice payload does not hit the request timeout.
  Future<List<Map<String, dynamic>>> dashboard({
    int pageNumber = 1,
    int pageSize = 20,
  }) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load invoices');
    }
    final body = await _client.post(
      AppConstants.getAllInvoice,
      {
        'ClientCode': AppSession.clientCode,
        'BranchId': 0,
        'PageNumber': pageNumber,
        'PageSize': pageSize,
      },
      timeout: const Duration(seconds: 60),
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Invoices could not be loaded'}');
    }
    return invoiceListRows(body);
  }

  Future<List<String>> invoiceTypes() async {
    final types = <String>{'URD Invoices'};
    try {
      final rows = await list(pageNumber: 1, pageSize: 100);
      for (final row in rows) {
        for (final key in const ['BillType', 'SaleType', 'OrderType', 'InvoiceType']) {
          final text = _text(row, [key]);
          if (text.isNotEmpty) types.add(text);
        }
      }
    } catch (_) {}
    final names = types.toList()..sort();
    return names;
  }

  Future<List<InvoiceBranchPlace>> branches() async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load branches');
    }
    final body = await _client.post(
      AppConstants.getAllBranchMaster,
      {'ClientCode': AppSession.clientCode},
    );
    final places = <InvoiceBranchPlace>[];
    for (final row in invoiceListRows(body)) {
      final id = int.tryParse('${row['Id'] ?? row['BranchId'] ?? 0}') ?? 0;
      final name = _text(row, const ['BranchName', 'Name']);
      if (id <= 0 || name.isEmpty) continue;
      places.add(
        InvoiceBranchPlace(
          id: id,
          name: name,
          country: _text(row, const ['Country', 'CountryName', 'BranchCountry']),
          state: _text(row, const ['State', 'BranchState', 'CurrAddState']),
        ),
      );
    }
    return places;
  }

  Future<List<({int id, String name})>> counters({int branchId = 0}) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load counters');
    }
    final body = await _client.post(
      AppConstants.getAllCounter,
      {
        'ClientCode': AppSession.clientCode,
        if (branchId > 0) 'BranchId': branchId,
      },
    );
    final counters = <({int id, String name})>[];
    for (final row in invoiceListRows(body)) {
      final id = int.tryParse('${row['Id'] ?? row['CounterId'] ?? 0}') ?? 0;
      final name = _text(row, const ['CounterName', 'Name']);
      if (id <= 0 || name.isEmpty) continue;
      counters.add((id: id, name: name));
    }
    return counters;
  }

  Future<List<Map<String, dynamic>>> coupons() async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load coupons');
    }
    final body = await _client.post(
      AppConstants.getAllAssignCoupons,
      {'ClientCode': AppSession.clientCode},
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Coupons could not be loaded'}');
    }
    return invoiceListRows(body);
  }

  Future<List<Map<String, dynamic>>> offers({required int branchId}) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load offers');
    }
    final branch = branchId > 0 ? branchId : 1;
    final body = await _client.post(
      AppConstants.getAllOffer,
      {
        'ClientCode': AppSession.clientCode,
        'BranchId': [
          {'branchId': branch},
        ],
        'IsActive': true,
      },
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Offers could not be loaded'}');
    }
    return invoiceListRows(body);
  }

  Future<List<Map<String, dynamic>>> taxMasters() async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load tax');
    }
    final body = await _client.post(
      AppConstants.getAllTaxMasterNew,
      {'ClientCode': AppSession.clientCode},
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Tax could not be loaded'}');
    }
    return invoiceListRows(body);
  }

  Future<({CustomerIndex index, Map<int, Map<String, dynamic>> rows})> customers({required int branchId}) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load customers');
    }
    final body = await _client.post(
      AppConstants.getAllCustomers,
      {
        'ClientCode': AppSession.clientCode,
        'BranchId': branchId > 0 ? branchId : 1,
      },
    );
    final records = <CustomerRecord>[];
    final rows = <int, Map<String, dynamic>>{};
    for (final row in invoiceListRows(body)) {
      final first = _text(row, const ['FirstName', 'CustomerName', 'Name']);
      final last = _text(row, const ['LastName']);
      final name = '$first $last'.trim();
      if (name.isEmpty) continue;
      final id = int.tryParse('${row['Id'] ?? row['CustomerId'] ?? 0}') ?? 0;
      records.add(
        CustomerRecord(
          id: id,
          name: name,
          mobile: _text(row, const ['Mobile', 'MobileNo', 'Phone']),
          email: _text(row, const ['Email']),
        ),
      );
      if (id > 0) rows[id] = Map<String, dynamic>.from(row);
    }
    return (index: CustomerIndex(records), rows: rows);
  }

  Future<InvoiceForm> byId(int id) async {
    final body = await _client.post(
      AppConstants.getInvoiceById,
      {
        'id': id,
        'clientCode': AppSession.clientCode,
      },
    );
    final rows = invoiceRows(body);
    final row = rows.isNotEmpty
        ? rows.first
        : (body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{});
    return invoiceFormFromApi(row);
  }

  /// Pakka bill is [gst] (`LastInvoiceTrue`). Kachcha bill is [plain] (`LastInvoiceFalse`).
  Future<({String gst, String plain})> lastNumbers({required int branchId}) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load the invoice number');
    }
    final branch = branchId > 0 ? branchId : (AppSession.branchId > 0 ? AppSession.branchId : 1);
    final body = await _client.post(
      AppConstants.lastInvoiceNo,
      {
        'ClientCode': AppSession.clientCode,
        'BranchId': branch,
      },
    );
    return (
      gst: _bestLabel(body, 'LastInvoiceTrue'),
      plain: _bestLabel(body, 'LastInvoiceFalse'),
    );
  }

  /// Pakka URD is [pakka] (`LastURDTrue`). Kachha URD is [kachha] (`LastURDFalse`).
  Future<({String pakka, String kachha})> lastUrdNumbers({required int branchId}) async {
    final branch = branchId > 0 ? branchId : (AppSession.branchId > 0 ? AppSession.branchId : 1);
    final body = await _client.post(
      AppConstants.lastUrdNo,
      {
        'ClientCode': AppSession.clientCode,
        'BranchId': branch,
      },
    );
    return (
      pakka: _labeled(body, 'LastURDTrue').replaceAll(RegExp(r'[^0-9]'), ''),
      kachha: _labeled(body, 'LastURDFalse').replaceAll(RegExp(r'[^0-9]'), ''),
    );
  }

  Future<void> save(InvoiceForm form) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to save the invoice');
    }
    final payload = invoiceSavePayload(form);
    final path = form.id > 0 ? AppConstants.updateInvoice : AppConstants.addInvoiceNew;
    final body = await _client.post(
      path,
      payload,
      timeout: const Duration(seconds: 60),
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Invoice could not be saved'}');
    }
  }

  Future<void> delete(int id) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to delete invoices');
    }
    final body = await _client.post(
      AppConstants.deleteInvoice,
      {
        'ClientCode': AppSession.clientCode,
        'Ids': [id],
      },
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Delete failed'}');
    }
  }

  Future<void> updateCustomerLedger(InvoiceForm form) async {
    if (form.customerId <= 0) return;
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to update the customer');
    }
    if (form.customerSource.isEmpty || '${form.customerSource['Id']}' != '${form.customerId}') {
      final loaded = await customers(branchId: form.branchId);
      form.customerSource = Map<String, dynamic>.from(loaded.rows[form.customerId] ?? const {});
    }
    if (form.customerSource.isEmpty) return;
    final body = await _client.post(
      AppConstants.updateCustomer,
      customerLedgerPayload(form),
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Customer could not be updated'}');
    }
  }

  Future<({List<Map<String, dynamic>> skus, List<Map<String, dynamic>> categories, List<Map<String, dynamic>> products, List<Map<String, dynamic>> designs, List<Map<String, dynamic>> purities})> productMasters() async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load products');
    }
    final rows = await Future.wait([
      _master(AppConstants.getAllSku),
      _master(AppConstants.getAllCategory),
      _master(AppConstants.getAllProductMaster),
      _master(AppConstants.getAllDesign),
      _master(AppConstants.getAllPurity),
    ]);
    return (skus: rows[0], categories: rows[1], products: rows[2], designs: rows[3], purities: rows[4]);
  }

  Future<List<Map<String, dynamic>>> _master(String path) async {
    final body = await _client.post(
      path,
      {'ClientCode': AppSession.clientCode},
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Product list could not be loaded'}');
    }
    return invoiceListRows(body);
  }

  Future<List<Map<String, dynamic>>> labelledStock(String code, {int branchId = 0}) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load stock');
    }
    final branch = branchId > 0 ? branchId : (AppSession.branchId > 0 ? AppSession.branchId : 1);
    final body = await _client.post(
      AppConstants.getAllLabeledStock,
      {
        'ClientCode': AppSession.clientCode,
        'RFIDCode': code,
        'ItemCode': code,
        'BranchId': branch,
        'Status': 'Active',
      },
    );
    final needle = code.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    return [
      for (final row in invoiceListRows(body))
        if ('${row['ItemCode'] ?? ''}'.trim().toLowerCase() == needle ||
            '${row['RFIDCode'] ?? ''}'.trim().toLowerCase() == needle)
          row,
    ];
  }

  Future<List<Map<String, dynamic>>> labelledByTids(List<String> tids, {int branchId = 0}) async {
    final branch = branchId > 0 ? branchId : (AppSession.branchId > 0 ? AppSession.branchId : 1);
    final body = await _client.post(
      AppConstants.labelledStockByTid,
      {
        'ClientCode': AppSession.clientCode,
        'BranchId': branch,
        'TIDNumbers': tids,
      },
    );
    return invoiceRows(body);
  }
}

Map<String, dynamic> _urdListRow(Map<String, dynamic> row) {
  final copy = Map<String, dynamic>.from(row);
  copy['InvoiceNo'] ??= row['UrdNo'] ?? row['PurchaseInvoiceNo'];
  copy['InvoiceDate'] ??= row['Date'] ?? row['CreatedOn'];
  copy['InvoiceAmount'] ??= row['TotalBillAmt'] ?? row['TotalAmount'] ?? row['UrdAmt'];
  copy['CustomerName'] ??= row['CustomerName'];
  return copy;
}

String? _filterDay(DateTime? date, {required bool end}) {
  if (date == null) return null;
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  final clock = end ? 'T23:59:59' : 'T00:00:00';
  return '${date.year}-$month-$day$clock';
}

String _text(Map<String, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final value = row[key];
    final text = '$value'.trim();
    if (value != null && text.isNotEmpty && text != 'null') return text;
  }
  return '';
}

String _bestLabel(dynamic body, String key) {
  final found = <String>[];
  _collectLabels(body, key, found);
  for (final value in found) {
    if (value != '0' && value != '0.0' && value != '0.00') return value;
  }
  return found.isEmpty ? '' : found.first;
}

void _collectLabels(dynamic body, String key, List<String> found) {
  if (body is String) {
    final text = body.trim();
    if (text.startsWith('{') || text.startsWith('[')) {
      try {
        _collectLabels(jsonDecode(text), key, found);
      } catch (_) {}
    }
    return;
  }
  if (body is Map) {
    for (final entry in body.entries) {
      if ('${entry.key}'.toLowerCase() == key.toLowerCase()) {
        final text = '${entry.value}'.trim();
        if (entry.value != null && text.isNotEmpty && text != 'null' && !text.startsWith('{') && !text.startsWith('[')) {
          found.add(text);
        }
      }
      _collectLabels(entry.value, key, found);
    }
  } else if (body is List) {
    for (final value in body) {
      _collectLabels(value, key, found);
    }
  }
}

String _labeled(dynamic body, String key) {
  if (body is Map) {
    for (final entry in body.entries) {
      if ('${entry.key}'.toLowerCase() == key.toLowerCase()) {
        final text = '${entry.value}'.trim();
        if (entry.value != null && text.isNotEmpty && text != 'null') return text;
      }
    }
    for (final value in body.values) {
      final nested = _labeled(value, key);
      if (nested.isNotEmpty) return nested;
    }
  }
  if (body is List) {
    for (final value in body) {
      final nested = _labeled(value, key);
      if (nested.isNotEmpty) return nested;
    }
  }
  return '';
}
