import '../../../core/constants/app_constants.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/session/app_session.dart';
import '../../quotation/domain/entities/customer_record.dart';
import '../domain/invoice_calc.dart';
import '../domain/invoice_tax.dart';
import '../domain/invoice_form.dart';
import '../domain/invoice_payload.dart';
import 'invoice_mapper.dart';

class InvoiceApi {
  InvoiceApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Map<String, dynamic> get _context => {
        'ClientCode': AppSession.clientCode,
        'CompanyId': 0,
        'CounterId': 0,
        'BranchId': AppSession.branchId,
        'EmployeeId': AppSession.employeeId,
      };

  Future<List<Map<String, dynamic>>> list({int pageNumber = 1, int pageSize = 25}) async {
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
      baseUrl: AppConstants.qaBaseUrl,
    );
    if (body is Map && body['StatusType'] == false) {
      throw ServerException('${body['Message'] ?? 'Invoices could not be loaded'}');
    }
    return invoiceListRows(body);
  }

  Future<List<InvoiceBranchPlace>> branches() async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load branches');
    }
    final body = await _client.post(
      AppConstants.getAllBranchMaster,
      {'ClientCode': AppSession.clientCode},
      baseUrl: AppConstants.qaBaseUrl,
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

  Future<List<Map<String, dynamic>>> coupons() async {
    if (AppSession.token.isEmpty) {
      throw const ServerException('Sign in to load coupons');
    }
    final body = await _client.post(
      AppConstants.getAllAssignCoupons,
      {'ClientCode': AppSession.clientCode},
      baseUrl: AppConstants.qaBaseUrl,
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
      baseUrl: AppConstants.qaBaseUrl,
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
      baseUrl: AppConstants.qaBaseUrl,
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
      baseUrl: AppConstants.qaBaseUrl,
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
    final body = await _client.post(AppConstants.getInvoiceById, {
      'id': id,
      'clientCode': AppSession.clientCode,
      'ClientCode': AppSession.clientCode,
    });
    final rows = invoiceRows(body);
    final row = rows.isNotEmpty
        ? rows.first
        : (body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{});
    return invoiceFormFromApi(row);
  }

  Future<String> lastNumber({int categoryId = 0}) async {
    final categoryWise = invoiceCategoryWiseClients.contains(AppSession.clientCode);
    final path = categoryWise ? AppConstants.lastInvoiceNoNew : AppConstants.lastInvoiceNo;
    final body = await _client.post(path, {
      'ClientCode': AppSession.clientCode,
      'BranchId': AppSession.branchId,
      if (categoryWise) 'CategoryId': categoryId,
    });
    return _firstText(body, const ['InvoiceNo', 'LastInvoiceNo', 'invoiceNo', 'Data', 'data']);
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
      baseUrl: AppConstants.qaBaseUrl,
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
      baseUrl: AppConstants.qaBaseUrl,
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
      baseUrl: AppConstants.qaBaseUrl,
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
      baseUrl: AppConstants.qaBaseUrl,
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
        'BranchId': branch,
        'CategoryId': 0,
        'ClientCode': AppSession.clientCode,
        'CounterId': 0,
        'DesignId': 0,
        'FromDate': null,
        'ListType': 'ascending',
        'PageNumber': 1,
        'PageSize': 20,
        'ProductId': 0,
        'RFIDCode': code,
        'ItemCode': code,
        'SearchQuery': code,
        'SortColumn': null,
        'Status': 'Active',
        'ToDate': null,
      },
      baseUrl: AppConstants.qaBaseUrl,
    );
    final needle = code.trim().toLowerCase();
    final rows = invoiceListRows(body);
    if (needle.isEmpty) return rows;
    return [
      for (final row in rows)
        if ('${row['ItemCode']} ${row['RFIDCode']} ${row['ProductName']} ${row['SKU']} ${row['DesignName']}'.toLowerCase().contains(needle)) row,
    ];
  }

  Future<List<Map<String, dynamic>>> labelledByTids(List<String> tids) async {
    final body = await _client.post(AppConstants.labelledStockByTid, {
      ..._context,
      'TIDNumbers': tids,
    });
    return invoiceRows(body);
  }
}

String _text(Map<String, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final value = row[key];
    final text = '$value'.trim();
    if (value != null && text.isNotEmpty && text != 'null') return text;
  }
  return '';
}

String _firstText(dynamic body, List<String> keys) {
  if (body is String && body.trim().isNotEmpty) return body.trim();
  if (body is Map) {
    for (final key in keys) {
      final value = body[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      if (value is num) return '$value';
      if (value is Map) {
        final nested = _firstText(value, keys);
        if (nested.isNotEmpty) return nested;
      }
    }
  }
  return '';
}
