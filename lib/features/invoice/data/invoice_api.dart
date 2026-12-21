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

  /// Ledger lines for the invoice list Accounting Impact Preview, same call as the web.
  Future<({String voucher, List<LedgerImpactLine> lines})> accountingImpact(
    Map<String, dynamic> row,
  ) async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load the accounting impact');
    }
    final source = await _impactSource(row);
    final id = _asInt(source['Id'] ?? source['InvoiceId']);
    if (id <= 0) throw const ServerException('Invoice id is missing.');
    final branchId = _impactBranch(source);
    final customer = _invoiceCustomerName(source);
    final orderNo = _impactText(source['InvoiceNo'] ?? source['VoucherNo'] ?? source['InvoiceNumber']);
    if (_isInternalSale(source)) {
      final lines = await _impactCandidates(
        branchId: branchId,
        referenceId: id,
        candidates: const [
          (voucher: 'Internal Sale', reference: 'InternalSale'),
          (voucher: 'Sales', reference: 'SalesInvoice'),
        ],
      );
      return (voucher: 'Internal Sale', lines: _namedCustomer(lines, customer, orderNo));
    }
    if (_isRepairInvoice(source)) {
      final repairId = _asInt(source['RepairId']);
      final repair = repairId > 0
          ? await _voucherLines(
              branchId: branchId,
              voucherType: 'Customer Repair',
              referenceId: repairId,
              referenceType: 'CustomerRepair',
            )
          : const <LedgerImpactLine>[];
      final invoice = await _voucherLines(
        branchId: branchId,
        voucherType: 'Repair Invoice',
        referenceId: id,
        referenceType: 'SalesInvoice',
      );
      final combined = [...repair, ...invoice];
      if (combined.isNotEmpty) {
        return (voucher: 'Repair Invoice', lines: _namedCustomer(combined, customer, orderNo));
      }
    }
    final lines = await _voucherLines(
      branchId: branchId,
      voucherType: 'Sales',
      referenceId: id,
      referenceType: 'SalesInvoice',
    );
    return (voucher: 'Sales', lines: _namedCustomer(lines, customer, orderNo));
  }

  Future<Map<String, dynamic>> _impactSource(Map<String, dynamic> row) async {
    final source = Map<String, dynamic>.from(row);
    final id = _asInt(source['Id'] ?? source['InvoiceId']);
    if (id <= 0) return source;
    try {
      final form = await byId(id);
      if (form.source.isNotEmpty) source.addAll(form.source);
      if (form.customerName.trim().isNotEmpty) source['CustomerName'] = form.customerName.trim();
      if (form.branchId > 0) source['BranchId'] = form.branchId;
      if (form.invoiceNumber.trim().isNotEmpty) source['InvoiceNo'] = form.invoiceNumber.trim();
      if (form.id > 0) source['Id'] = form.id;
    } catch (_) {}
    return source;
  }

  Future<List<LedgerImpactLine>> _impactCandidates({
    required int branchId,
    required int referenceId,
    required List<({String voucher, String reference})> candidates,
  }) async {
    ServerException? failure;
    var sawMissing = false;
    var lines = const <LedgerImpactLine>[];
    for (final candidate in candidates) {
      try {
        lines = await _voucherLines(
          branchId: branchId,
          voucherType: candidate.voucher,
          referenceId: referenceId,
          referenceType: candidate.reference,
        );
        if (lines.isNotEmpty) return lines;
      } on ServerException catch (error) {
        failure = error;
        if (error.message.contains('404')) {
          sawMissing = true;
          continue;
        }
      }
    }
    if (sawMissing && lines.isEmpty) return const [];
    if (failure != null && lines.isEmpty) throw failure;
    return lines;
  }

  Future<List<LedgerImpactLine>> _voucherLines({
    required int branchId,
    required String voucherType,
    required int referenceId,
    required String referenceType,
  }) async {
    final body = await _client.post(AppConstants.getAllVouchers, {
      'ClientCode': AppSession.clientCode,
      'BranchId': branchId,
      'VoucherType': voucherType,
      'VoucherNo': '',
      'ReferenceId': referenceId,
      'ReferenceType': referenceType,
    });
    if (body is Map && body['Success'] == false) {
      throw ServerException('${body['Message'] ?? body['message'] ?? 'Failed to load vouchers'}');
    }
    return ledgerImpactLines(body);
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
        'SearchQuery': code,
        'BranchId': branch,
        'Status': 'Active',
        'PageNumber': 1,
        'PageSize': 25,
      },
    );
    final needle = code.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    final exact = <Map<String, dynamic>>[];
    final partial = <Map<String, dynamic>>[];
    for (final row in invoiceListRows(body)) {
      final item = '${row['ItemCode'] ?? ''}'.trim().toLowerCase();
      final rfid = '${row['RFIDCode'] ?? ''}'.trim().toLowerCase();
      final tid = '${row['TIDNumber'] ?? row['TidNumber'] ?? ''}'.trim().toLowerCase();
      if (item == needle || rfid == needle || tid == needle) {
        exact.add(row);
      } else if (item.contains(needle) || rfid.contains(needle)) {
        partial.add(row);
      }
    }
    return exact.isNotEmpty ? exact : partial;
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

class LedgerImpactLine {
  const LedgerImpactLine({
    required this.voucherNo,
    required this.ledgerName,
    required this.debit,
    required this.credit,
  });

  final String voucherNo;
  final String ledgerName;
  final double debit;
  final double credit;
}

/// Same voucher rows the web Accounting Impact Preview reads from GetAllVouchers.
List<LedgerImpactLine> ledgerImpactLines(dynamic body) {
  final grouped = <String, LedgerImpactLine>{};
  for (final voucher in _voucherRows(body)) {
    final nested = voucher['Voucher'];
    final header = nested is Map ? Map<String, dynamic>.from(nested) : voucher;
    final voucherNo = _impactText(header['VoucherNo'] ?? voucher['VoucherNo']);
    final details = voucher['VoucherDetails'] ??
        voucher['VoucherDetail'] ??
        voucher['Details'] ??
        header['VoucherDetails'] ??
        header['VoucherDetail'];
    if (details is! List) {
      if (voucher['LedgerName'] != null || voucher['DebitAmount'] != null || voucher['CreditAmount'] != null) {
        _addImpactLine(grouped, voucherNo, voucher);
      }
      continue;
    }
    for (final item in details) {
      if (item is! Map) continue;
      _addImpactLine(grouped, voucherNo, Map<String, dynamic>.from(item));
    }
  }
  return grouped.values.toList();
}

void _addImpactLine(Map<String, LedgerImpactLine> grouped, String voucherNo, Map<String, dynamic> line) {
  final ledger = line['Ledger'] is Map ? Map<String, dynamic>.from(line['Ledger'] as Map) : const <String, dynamic>{};
  final name = _impactText(
    line['LedgerName'] ?? line['ledgerName'] ?? line['Name'] ?? ledger['LedgerName'] ?? ledger['Name'],
  );
  final keyName = name.isNotEmpty ? name : _impactText(line['LedgerId'] ?? line['Id']);
  if (keyName.isEmpty) return;
  final debit = _impactNum(line['DebitAmount'] ?? line['Debit'] ?? line['debit']);
  final credit = _impactNum(line['CreditAmount'] ?? line['Credit'] ?? line['credit']);
  final key = '${voucherNo.isEmpty ? 'NO_VOUCHER' : voucherNo}__$keyName';
  final current = grouped[key];
  grouped[key] = LedgerImpactLine(
    voucherNo: voucherNo,
    ledgerName: name.isNotEmpty ? name : keyName,
    debit: (current?.debit ?? 0) + debit,
    credit: (current?.credit ?? 0) + credit,
  );
}

List<LedgerImpactLine> _namedCustomer(List<LedgerImpactLine> lines, String customer, String orderNo) {
  return [
    for (final line in lines)
      LedgerImpactLine(
        voucherNo: line.voucherNo.isEmpty ? orderNo : line.voucherNo,
        ledgerName: _customerLedger(line.ledgerName, customer),
        debit: line.debit,
        credit: line.credit,
      ),
  ];
}

String _customerLedger(String ledger, String customer) {
  final name = ledger.trim();
  if (customer.isEmpty) return name;
  if (name.toLowerCase() == 'customer') return customer;
  return name;
}

String _invoiceCustomerName(Map<String, dynamic> row) {
  for (final key in const ['CustomerName', 'customerName']) {
    final text = _impactText(row[key]);
    if (text.isNotEmpty && int.tryParse(text) == null) return text;
  }
  final customer = row['Customer'];
  if (customer is Map) {
    final parts = [
      _impactText(customer['FirstName']),
      _impactText(customer['MiddleName']),
      _impactText(customer['LastName']),
    ].where((part) => part.isNotEmpty);
    final joined = parts.join(' ');
    if (joined.isNotEmpty) return joined;
    final named = _impactText(customer['CustomerName'] ?? customer['Name']);
    if (named.isNotEmpty) return named;
  } else {
    final text = _impactText(customer);
    if (text.isNotEmpty && int.tryParse(text) == null) return text;
  }
  return '';
}

List<Map<String, dynamic>> _voucherRows(dynamic body) {
  final found = <Map<String, dynamic>>[];
  _collectVouchers(body, found, 0);
  return found;
}

void _collectVouchers(dynamic body, List<Map<String, dynamic>> found, int depth) {
  if (body == null || depth > 5) return;
  if (body is List) {
    final maps = [for (final row in body) if (row is Map) Map<String, dynamic>.from(row)];
    if (maps.any(_looksLikeVoucher)) {
      found.addAll(maps.where(_looksLikeVoucher));
      return;
    }
    for (final row in body) {
      _collectVouchers(row, found, depth + 1);
    }
    return;
  }
  if (body is Map) {
    final map = Map<String, dynamic>.from(body);
    if (_looksLikeVoucher(map)) {
      found.add(map);
      return;
    }
    for (final key in const ['Data', 'data', 'Result', 'result', 'Items', 'items', 'Vouchers', 'vouchers']) {
      if (map.containsKey(key)) _collectVouchers(map[key], found, depth + 1);
      if (found.isNotEmpty) return;
    }
  }
}

bool _looksLikeVoucher(Map<String, dynamic> row) {
  if (row['VoucherDetails'] is List || row['VoucherDetail'] is List || row['Details'] is List) return true;
  final nested = row['Voucher'];
  if (nested is Map && (nested['VoucherDetails'] is List || nested['VoucherDetail'] is List)) return true;
  return row['LedgerName'] != null || row['DebitAmount'] != null || row['CreditAmount'] != null;
}

int _impactBranch(Map<String, dynamic> row) {
  final branch = row['Branch'];
  final values = <Object?>[
    row['BranchId'],
    row['branchId'],
    if (branch is Map) branch['Id'],
    if (branch is Map) branch['value'],
    if (branch is Map) branch['BranchId'],
  ];
  for (final value in values) {
    final id = _asInt(value);
    if (id > 0) return id;
  }
  if (AppSession.branchId > 0) return AppSession.branchId;
  return 1;
}

bool _isInternalSale(Map<String, dynamic> row) {
  final status = '${row['Status'] ?? row['InvoiceStatus'] ?? ''}'.toLowerCase();
  final bill = '${row['BillType'] ?? row['billType'] ?? ''}'.toLowerCase();
  return status.contains('internal') || bill.contains('internal');
}

bool _isRepairInvoice(Map<String, dynamic> row) {
  if (_asInt(row['RepairId']) > 0) return true;
  return '${row['BillType'] ?? row['billType'] ?? ''}'.trim().toLowerCase() == 'repair';
}

int _asInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}'.trim()) ?? 0;
}

double _impactNum(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;
}

String _impactText(Object? value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty || text.toLowerCase() == 'null') return '';
  return text;
}
