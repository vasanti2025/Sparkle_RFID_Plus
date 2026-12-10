import 'dart:convert';

import '../../../core/constants/app_constants.dart';
import '../../../core/widgets/item_thumb.dart';
import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_host.dart';
import '../../quotation/domain/entities/stock_item.dart';

class GrnVendor {
  const GrnVendor({
    required this.id,
    required this.name,
    this.firm = '',
    this.source = const {},
  });

  final int id;
  final String name;
  final String firm;
  final Map<String, dynamic> source;
}

class GrnOption {
  const GrnOption({
    required this.id,
    required this.name,
    this.categoryId = 0,
    this.productId = 0,
    this.designId = 0,
    this.purityId = 0,
    this.category = '',
    this.product = '',
    this.design = '',
    this.purity = '',
  });

  final int id;
  final String name;
  final int categoryId;
  final int productId;
  final int designId;
  final int purityId;
  final String category;
  final String product;
  final String design;
  final String purity;
}

class GrnListRow {
  const GrnListRow({required this.id, required this.values});

  final int id;
  final Map<String, String> values;

  String field(String key) {
    final direct = _pick(key);
    if (direct.isNotEmpty) return direct;
    for (final name in _aliases[key] ?? const <String>[]) {
      final value = _pick(name);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String _pick(String key) {
    final direct = values[key];
    if (direct != null && direct.isNotEmpty) return direct;
    final wanted = key.toLowerCase();
    for (final entry in values.entries) {
      if (entry.key.toLowerCase() == wanted && entry.value.isNotEmpty) return entry.value;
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

  Future<Map<String, List<GrnOption>>> masters(String clientCode) async {
    Future<List<GrnOption>> load(String path, List<String> nameKeys) async {
      try {
        final body = await _api.post(path, {'ClientCode': clientCode});
        final options = <GrnOption>[];
        final seen = <String>{};
        for (final row in _masterRows(body)) {
          final name = _text(row, nameKeys);
          if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
          options.add(
            GrnOption(
              id: _int(row, const ['Id', 'SKUId', 'CategoryId', 'ProductId', 'DesignId', 'PurityId']),
              name: name,
              categoryId: _int(row, const ['CategoryId']),
              productId: _int(row, const ['ProductId']),
              designId: _int(row, const ['DesignId']),
              purityId: _int(row, const ['PurityId']),
              category: _text(row, const ['CategoryName', 'Category']),
              product: _text(row, const ['ProductName', 'Product']),
              design: _text(row, const ['DesignName', 'Design']),
              purity: _text(row, const ['PurityName', 'Purity']),
            ),
          );
        }
        options.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return options;
      } catch (_) {
        return const [];
      }
    }

    final loaded = await Future.wait([
      load(AppConstants.getAllSku, const ['SKU', 'Sku', 'SKUName', 'SkuName', 'StockKeepingUnit', 'Name']),
      load(AppConstants.getAllCategory, const ['CategoryName', 'Name']),
      load(AppConstants.getAllProductMaster, const ['ProductName', 'Name']),
      load(AppConstants.getAllDesign, const ['DesignName', 'Name']),
      load(AppConstants.getAllPurity, const ['PurityName', 'Name']),
    ]);
    return {
      'sku': loaded[0],
      'category': loaded[1],
      'product': loaded[2],
      'design': loaded[3],
      'purity': loaded[4],
    };
  }

  Future<Map<String, List<String>>> choiceLists(String clientCode) async {
    final loaded = await masters(clientCode);
    return {
      for (final entry in loaded.entries) entry.key: [for (final option in entry.value) option.name],
    };
  }

  Future<Map<String, ({String category, String product})>> skuLinks(String clientCode) async {
    try {
      final body = await _api.post(AppConstants.getAllSku, {'ClientCode': clientCode});
      final links = <String, ({String category, String product})>{};
      for (final row in _rows(body)) {
        final name = _text(row, const ['SKU', 'Sku', 'StockKeepingUnit', 'Name']);
        if (name.isEmpty) continue;
        links[name.toLowerCase()] = (
          category: _text(row, const ['CategoryName', 'Category']),
          product: _text(row, const ['ProductName', 'Product']),
        );
      }
      return links;
    } catch (_) {
      return const {};
    }
  }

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
        source: row,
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
    required String branchName,
  }) async {
    final streetText = street.trim();
    final cityText = city.trim();
    final stateText = state.trim();
    final countryText = country.trim();
    final pin = pincode.trim();
    final address = [streetText, cityText, stateText, pin].where((part) => part.isNotEmpty).join(', ');
    final firmName = firm.trim().isEmpty ? name.trim() : firm.trim();
    final body = await _api.post(AppConstants.addPartyDetails, {
      'ClientCode': clientCode,
      'BranchId': branchId,
      'BranchName': branchName,
      'VendorCode': '0',
      'VendorName': name.trim(),
      'VendorPanNo': pan,
      'ContactNo': mobile,
      'AlternateMobile': '',
      'CountryCode': countryText.toLowerCase() == 'india' ? '91' : '',
      'Email': email,
      'AadharNumber': aadhar,
      'Address': address,
      'State': stateText,
      'Area': '',
      'City': cityText,
      'Country': countryText,
      'FirmName': firmName,
      'GstType': '',
      'GSTNo': gst,
      'ShortName': '',
      'Street': streetText,
      'Town': cityText,
      'CustomerCreditPeriod': '',
      'RateOfInterestId': 0,
      'RateOfInterest': '',
      'Pincode': pin,
      'Remarks': '',
      'VendorType': type,
      'OnlineStatus': 'Active',
      'BalanceAmt': '0',
      'FineSilver': '0',
      'FineGold': '0',
      'InwardNo': '0',
      'AdvanceAmt': '0',
      'InwardGold': '0',
      'InwardSilver': '0',
      'CustomerId': 0,
      'AddToCustomer': false,
      'Addresses': [
        {
          'Street': streetText,
          'Area': '',
          'Town': cityText,
          'City': cityText,
          'State': stateText,
          'Country': countryText,
          'Pincode': pin,
          'AddressLabel': 'Office',
          'IsDefault': true,
        },
      ],
      'Nationality': '',
      'LegalBusinessStructure': '',
      'DateOfIncorporation': null,
      'CountryOfIncorporation': countryText,
      'NumberOfEmployees': null,
      'Website': '',
      'CompanyRegNo': '',
      'BusinessLicenceNo': '',
      'BusinessVatGst': '',
      'BusinessPhoneNo': '',
      'AuthSignatoryName': '',
      'AuthSignatoryDesignation': '',
      'BankAccountNo': '',
      'BankName': '',
      'BankBranch': '',
      'BankRoutingCode': '',
      'PreferredCurrency': '',
      'ImportExportCode': '',
    });
    _failIfRejected(body);
    final row = _partyRow(body);
    if (row != null) {
      final createdId = _int(row, const ['Id', 'VendorId', 'PartyId']);
      if (createdId > 0) {
        final savedName = _text(row, const ['VendorName', 'FirmName', 'Name']);
        return GrnVendor(
          id: createdId,
          name: savedName.isEmpty ? name.trim() : savedName,
          firm: _text(row, const ['FirmName']).isEmpty ? firmName : _text(row, const ['FirmName']),
          source: row,
        );
      }
    }
    final all = await vendors(clientCode);
    for (final vendor in all) {
      if (vendor.name.toLowerCase() == name.trim().toLowerCase()) return vendor;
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
        if (value is List || value is Map) {
          final image = mapImage({key: value});
          if (image.isNotEmpty) values[key] = image;
          return;
        }
        if (value == null) return;
        final text = '$value'.trim();
        if (text.isEmpty || text == 'null') return;
        values[key] = text;
      });
      return GrnListRow(
        id: _int(row, const [
          'Id',
          'PurchaseId',
          'RDPurchaseId',
          'RdPurchaseId',
          'PurchaseID',
        ]),
        values: values,
      );
    }).where((row) => row.id > 0).toList();
    rows.sort((a, b) {
      final ad = a.field('PurchaseDate');
      final bd = b.field('PurchaseDate');
      if (ad.isNotEmpty && bd.isNotEmpty && ad != bd) return bd.compareTo(ad);
      return b.id.compareTo(a.id);
    });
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
    return last > 0 ? '$last' : '1';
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
    final items = _rows(itemBody).map(_stock).where((item) {
      if (item.identity.isNotEmpty) return true;
      return (item.extras['grnlineid'] ?? '').isNotEmpty;
    }).toList();
    return (header: header, items: items);
  }

  Future<void> delete({
    required String clientCode,
    required int id,
  }) async {
    final body = await _api.post(AppConstants.hardDeleteRdPurchase, {
      'ClientCode': clientCode,
      'Id': id,
      'PurchaseId': id,
    });
    _failIfRejected(body);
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
    required String userId,
    required String branchName,
    required List<StockItem> items,
    Map<String, dynamic> vendor = const {},
    Map<String, dynamic>? existing,
    Map<String, String> extraHeader = const {},
  }) async {
    final editing = id > 0;
    final tax = await _tax(clientCode);
    var lot = lotNo;
    if (!editing) {
      try {
        lot = await nextLot(clientCode, branchId);
      } catch (_) {}
    }
    final gross = _sum(items, const ['grosswt', 'grossweight'], (item) => item.gross);
    final net = _sum(items, const ['netwt', 'netweight'], (item) => item.net);
    final totalWt = _sum(items, const ['totalwt', 'totalweight']);
    final stone = _sum(items, const ['totalstoneweight', 'stonewt', 'stoneweight']);
    final diamond = _sum(items, const ['diamondweight', 'diamondwt', 'totaldiamondweight']);
    final fine = _sum(items, const ['finewastagewt', 'totalfinewithwstagewt']);
    final fineWt = _sum(items, const ['finewt']);
    final amount = _sum(items, const ['itemamt', 'totalitemamt', 'totalitemamount']);
    final making = _sum(items, const ['totalmakingamount', 'makingamt', 'makingamount']);
    final metal = _sum(items, const ['metalamt', 'metalamount']);
    final stoneAmount = _sum(items, const ['stoneamount', 'stoneamt', 'totalstoneamount']);
    final diamondAmount = _sum(items, const ['diamondamount', 'diamondamt', 'totaldiamondamount']);
    final pieces = _sum(items, const ['pieces', 'qty']);
    final stonePieces = _sum(items, const ['stonepcs', 'totalstonepieces']);
    final diamondPieces = _sum(items, const ['diamondpieces', 'totaldiamondqty']);
    final hallmark = _sum(items, const ['hallmarkamount', 'hallmarkamt', 'huidamount']);
    final tag = _sum(items, const ['tagwt', 'tagweight']);
    final finding = _sum(items, const ['findingwt', 'findingweight']);
    final lanyard = _sum(items, const ['lanyardwt', 'lanyardweight']);
    final userNumber = int.tryParse(userId) ?? 0;
    final categoryName = _firstText(items, const ['categoryname', 'category']);
    final categoryId = int.tryParse(_firstText(items, const ['categoryid']).split('.').first) ?? 0;
    final sku = _firstText(items, const ['sku', 'stockkeepingunit']);
    final finePercent = _firstText(items, const ['finepercent', 'finepercentage']);
    final wastagePercent = _firstText(items, const ['wastagepercent', 'wastagepercentage']);
    final header = <String, dynamic>{};
    existing?.forEach((key, value) {
      if (value == null || value is Map || value is List) return;
      header[key] = value;
    });
    header.addAll({
      'ClientCode': clientCode,
      'CompanyId': 0,
      'VendorId': vendorId,
      'VendorName': vendorName,
      'Branch': branchName,
      'BranchId': branchId,
      'EmployeeId': employeeId,
      'UserId': userNumber,
      'CreatedBy': userNumber,
      'InvoiceNo': invoiceNo,
      'InwardNo': _inward(vendor),
      'PurchaseDate': date,
      'PurchaseOrderNo': orderNo,
      'PurchaseOrderId': 0,
      'PurchaseStatus': 'GRN',
      'PurchaseType': 'Purchase',
      'PurchaseTransactionAmtType': 'Credit',
      'IsHallMark': hallmarked,
      'IsApproved': false,
      'CategoryId': categoryId,
      'CategoryName': categoryName,
      'StockKeepingUnit': sku,
      'StockKeepingUnitName': sku,
      'RateCutNumber': extraHeader['RateCutNo'] ?? '',
      'RateCutNumberId': 0,
      'FinePercent': finePercent.isEmpty ? '0.00' : _plain(finePercent, digits: 2),
      'WastagePercent': wastagePercent.isEmpty ? '0.00' : _plain(wastagePercent, digits: 2),
      'WastagePercentage': '',
      'MetalType': '',
      'TaxName': 'GST',
      'TaxAmount': '0',
      'CGST': '0',
      'SGST': '0',
      'GSTApplied': 'false',
      'AdditionTaxApplied': 'false',
      'Discount': '0.00',
      'CourierCharge': '0.00',
      'RoundOffAmount': 0,
      'Remark': '',
      'Quantity': pieces.toStringAsFixed(0),
      'TotalGrossWt': _wt(gross),
      'TotalNetWt': _wt(net),
      'TotalWt': _wt(totalWt > 0 ? totalWt : gross),
      'TotalStoneWeight': _wt(stone),
      'TotalStoneAmount': _amt(stoneAmount),
      'TotalStonePieces': stonePieces.toStringAsFixed(0),
      'TotalDiamondWeight': _wt(diamond),
      'TotalDiamondNetWt': diamond == 0 ? '0' : _wt(diamond),
      'TotalDiamondAmount': _amt(diamondAmount),
      'TotalDiamondPieces': diamondPieces.toStringAsFixed(0),
      'TotalFineWithWstageWt': _wt(fine),
      'TotalWtReceive': fineWt == 0 ? '0' : _wt(fineWt),
      'TotalFineGold': _plain(extraHeader['FineGold'] ?? '', digits: 3),
      'TotalFineSilver': _plain(extraHeader['FineSilver'] ?? '', digits: 3),
      'TotalFineOtherMetal': '0',
      'TotalFineWastePct': '0.00',
      'BalanceGold': _plain(extraHeader['FineGold'] ?? '', digits: 3),
      'BalanceSilver': _plain(extraHeader['FineSilver'] ?? '', digits: 3),
      'BalanceAmount': _plain(extraHeader['BalanceAmount'] ?? '', digits: 3),
      'BalanceMetal': '0.000',
      'BalanceOtherMetal': '0',
      'PaidMetal': '0.00',
      'DebitAmount': '0',
      'DebitGold': '0',
      'DebitSilver': '0',
      'DebitOtherMetal': '0',
      'PurchaseAmount': _amt(amount),
      'TotalPurchaseAmount': _amt(amount),
      'TotalAmount': _amt(amount),
      'TotalNetAmount': '0.00',
      'TotalGSTAmount': '0.00',
      'TotalPaidAmt': '0.00',
      'TotalMakingAmount': making.toStringAsFixed(3),
      'TotalMetalAmount': metal.toStringAsFixed(3),
      'TotalHallmarkAmount': hallmark == 0 ? '0' : _amt(hallmark),
      'TotalTagWeight': tag == 0 ? '0' : _wt(tag),
      'TotalFindingWeight': finding == 0 ? '0' : _wt(finding),
      'TotalLanyardWeight': lanyard == 0 ? '0' : _wt(lanyard),
      'AssignedGoldWeight': '0',
      'AssignedSilverWeight': '0',
      'AssignedOtherMetalWeight': '0',
      'AssignedDiamondWeight': '0',
      'UnlabelledGoldWeight': '0',
      'UnlabelledSilverWeight': '0',
      'UnlabelledOtherMetalWeight': '0',
    });
    if (editing) {
      header['Id'] = id;
      header['LotNumber'] = lot.isEmpty ? '${existing?['LotNumber'] ?? ''}' : lot;
      header['directAddStock'] = null;
      header.remove('PurchaseId');
    }
    final posted = await _api.postResult(
      editing ? AppConstants.updateRdPurchaseOnly : AppConstants.addRdPurchaseOnly,
      header,
    );
    final purchaseId = editing ? id : _id(posted.body);
    final accepted = posted.status >= 200 && posted.status < 300;
    if (accepted) _failIfRejected(posted.body);
    if (!accepted && purchaseId <= 0) {
      throw ServerException(_outcome(posted.status, posted.body));
    }
    if (purchaseId <= 0) {
      throw const ServerException('GRN was saved, but the entry number was missing.');
    }
    final updates = <Map<String, dynamic>>[];
    final adds = <Map<String, dynamic>>[];
    final roleId = int.tryParse('${existing?['RoleId'] ?? ''}'.split('.').first) ?? 0;
    final counterId = int.tryParse('${existing?['CounterId'] ?? ''}'.split('.').first) ?? 0;
    final counterName = '${existing?['CounterName'] ?? ''}'.trim();
    for (final item in items) {
      final row = _item(
        item,
        purchaseId: purchaseId,
        clientCode: clientCode,
        vendorId: vendorId,
        vendorName: vendorName,
        branchId: branchId,
        employeeId: employeeId,
        taxId: tax.id,
        taxPercent: tax.percent,
        lotNo: lot,
        userNumber: userNumber,
        roleId: roleId,
        counterId: counterId,
        counterName: counterName,
        hallmarked: hallmarked,
      );
      if (editing && row.containsKey('Id')) {
        updates.add(row);
      } else {
        adds.add(row);
      }
    }
    if (updates.isNotEmpty) {
      await _postLines(AppConstants.updateRdPurchaseItem, updates, wrapped: true);
    }
    if (adds.isNotEmpty) {
      await _postLines(AppConstants.addRdPurchaseItem, adds);
    }
    await _syncVendor(clientCode, vendor, extraHeader);
    await _activity(
      clientCode: clientCode,
      employeeId: employeeId,
      userId: userId,
      branchId: branchId,
      editing: editing,
      invoiceNo: invoiceNo,
    );
    return purchaseId;
  }

  Future<void> _postLines(String path, List<Map<String, dynamic>> rows, {bool wrapped = false}) async {
    try {
      final posted = await _api.postResult(path, wrapped ? {'Items': rows} : rows);
      if (posted.status >= 200 && posted.status < 300) {
        _failIfRejected(posted.body);
        return;
      }
      for (final row in rows) {
        final one = await _api.postResult(path, wrapped ? {'Items': [row]} : row);
        if (one.status >= 200 && one.status < 300) _failIfRejected(one.body);
      }
    } catch (_) {}
  }

  String _outcome(int status, dynamic body) {
    if (body is Map) {
      final message = '${body['Message'] ?? body['message'] ?? ''}'.trim();
      if (message.isNotEmpty) return message;
    }
    if (body is String && body.trim().isNotEmpty && !body.trim().startsWith('<') && body.trim().length <= 280) {
      return body.trim();
    }
    final host = ApiHost.base.toLowerCase();
    final name = host.contains('rrgold')
        ? 'rrgold'
        : host.contains('qa-rfid-api.sparklerfid.net')
            ? 'QA'
            : 'Server';
    return '$name API $status';
  }

  Future<({int id, String percent})> _tax(String clientCode) async {
    try {
      final body = await _api.post(AppConstants.getAllTaxMasterNew, {
        'ClientCode': clientCode,
      });
      final rows = _rows(body);
      if (rows.isEmpty) return (id: 0, percent: '');
      return (
        id: _int(rows.first, const ['Id', 'TaxId']),
        percent: _text(rows.first, const ['TaxPercentage', 'TaxPercent']),
      );
    } catch (_) {
      return (id: 0, percent: '');
    }
  }

  Future<void> _syncVendor(
    String clientCode,
    Map<String, dynamic> vendor,
    Map<String, String> extraHeader,
  ) async {
    if (vendor.isEmpty) return;
    try {
      final next = Map<String, dynamic>.from(vendor);
      next['ClientCode'] = clientCode;
      next['FineGold'] = _plain(extraHeader['FineGold'] ?? '${vendor['FineGold'] ?? ''}', digits: 3);
      next['FineSilver'] = _plain(extraHeader['FineSilver'] ?? '${vendor['FineSilver'] ?? ''}', digits: 3);
      next['AdvanceAmt'] = _plain(extraHeader['AdvanceAmount'] ?? '${vendor['AdvanceAmt'] ?? ''}', digits: 3);
      next['BalanceAmt'] = _plain(extraHeader['BalanceAmount'] ?? '${vendor['BalanceAmt'] ?? ''}', digits: 3);
      await _api.post(AppConstants.updatePartyDetails, next);
    } catch (_) {}
  }

  String _firstText(List<StockItem> items, List<String> keys) {
    for (final item in items) {
      for (final key in keys) {
        if (key == 'sku' && item.itemCode.trim().isNotEmpty && !item.itemCode.startsWith('line-')) {
          return item.itemCode.trim();
        }
        final value = item.extras[key];
        if (value != null && value.trim().isNotEmpty && value.trim().toLowerCase() != 'null') {
          return value.trim();
        }
      }
    }
    return '';
  }

  String _inward(Map<String, dynamic> vendor) {
    final current = int.tryParse('${vendor['InwardNo'] ?? ''}'.split('.').first) ?? 0;
    return '${current + 1}';
  }

  Future<void> _activity({
    required String clientCode,
    required int employeeId,
    required String userId,
    required int branchId,
    required bool editing,
    required String invoiceNo,
  }) async {
    try {
      await _api.post(AppConstants.addProductActivity, {
        'ClientCode': clientCode,
        'EmployeeId': employeeId,
        'UserId': userId,
        'BranchId': branchId,
        'PageName': 'purchase_grn_new',
        'Activity': editing ? 'Update GRN' : 'Add GRN',
        'Description': invoiceNo,
      });
    } catch (_) {}
  }

  Map<String, dynamic> _item(
    StockItem item, {
    required int purchaseId,
    required String clientCode,
    required int vendorId,
    required String vendorName,
    required int branchId,
    required int employeeId,
    required int taxId,
    required String taxPercent,
    required String lotNo,
    required int userNumber,
    required int roleId,
    required int counterId,
    required String counterName,
    required bool hallmarked,
  }) {
    String pick(List<String> keys) {
      for (final key in keys) {
        final value = item.extras[key];
        if (value != null && value.trim().isNotEmpty) return value.trim();
      }
      return '';
    }

    String weight(List<String> keys, [String fallback = '']) {
      final raw = pick(keys);
      return _plain(raw.isEmpty ? fallback : raw, digits: 3);
    }

    String money(List<String> keys, [String fallback = '']) {
      final raw = pick(keys);
      return _plain(raw.isEmpty ? fallback : raw, digits: 2);
    }

    final lineId = _lineId(pick);
    var code = item.itemCode.trim();
    if (code.startsWith('line-') || code.startsWith('grn-')) code = '';
    if (code.isEmpty) code = pick(const ['itemcode']);
    final sku = pick(const ['sku', 'stockkeepingunit']);
    final shownSku = sku.isEmpty ? code : sku;
    int idOf(List<String> keys) => int.tryParse(pick(keys).split('.').first) ?? 0;
    final categoryId = idOf(const ['categoryid']);
    final grossText = weight(const ['grosswt', 'grossweight'], item.gross);
    final netText = weight(const ['netwt', 'netweight'], item.net);
    final storedTotal = pick(const ['totalwt', 'totalweight']);
    final storedTotalNumber = double.tryParse(storedTotal.replaceAll(',', '')) ?? 0;
    final totalText = storedTotalNumber > 0 ? _plain(storedTotal, digits: 3) : grossText;
    final categoryName = pick(const ['categoryname', 'category']);
    final metal = categoryName.toLowerCase();
    final updating = lineId > 0;
    return {
      if (lineId > 0) 'Id': lineId,
      if (lineId > 0) 'id': lineId,
      if (lineId > 0) 'RDPurchaseItemId': lineId,
      'ClientCode': clientCode,
      'RDPurchaseId': purchaseId,
      if (!updating) 'PurchaseId': purchaseId,
      'VendorId': vendorId,
      'VendorName': vendorName,
      'BranchId': branchId,
      'CompanyId': 0,
      if (counterId > 0) 'CounterId': counterId,
      if (counterName.isNotEmpty) 'CounterName': counterName,
      'EmployeeId': employeeId,
      'UserId': userNumber,
      if (roleId > 0) 'RoleId': roleId,
      'LotNumber': lotNo,
      'PurchaseStatus': updating ? 'PurchaseBill' : 'GRN',
      'ItemCode': updating && code.startsWith('grn-') ? '' : code,
      'SKU': shownSku,
      'StockKeepingUnit': shownSku,
      'StockKeepingUnitName': shownSku,
      if (item.rfid.trim().isNotEmpty && !item.rfid.startsWith('line-')) 'RFIDCode': item.rfid.trim(),
      'CategoryId': categoryId,
      'ProductId': idOf(const ['productid']),
      'DesignId': idOf(const ['designid']),
      'PurityId': idOf(const ['purityid']),
      'SKUId': idOf(const ['skuid']),
      'MetalId': categoryId,
      'CategoryName': categoryName,
      'ProductName': item.name.trim().isEmpty ? pick(const ['productname', 'product']) : item.name,
      'DesignName': item.design,
      'PurityName': pick(const ['purityname', 'purity']),
      'Pieces': pick(const ['pieces']).isEmpty ? (updating ? '' : '1') : pick(const ['pieces']),
      'Quantity': pick(const ['qty', 'quantity', 'pieces']).isEmpty ? (updating ? '0' : '1') : pick(const ['qty', 'quantity', 'pieces']),
      'TotalWt': totalText,
      'TotalWeight': totalText,
      'PackingWeight': weight(const ['packingweight', 'packingwt']),
      'GrossWt': grossText,
      'NetWt': netText,
      'AvailableGrossWeight': grossText,
      'AvailableNetWeight': netText,
      'FinePure': false,
      'ConvertAmount': false,
      'AddToUnlabelled': 'false',
      'IsHallMark': hallmarked,
      'UnlabelledGoldWeight': metal.contains('gold') ? netText : '0',
      'UnlabelledSilverWeight': metal.contains('silver') ? netText : '0',
      'UnlabelledOtherMetalWeight': !metal.contains('gold') && !metal.contains('silver') && netText != '0.000' ? netText : '0',
      'StoneWt': weight(const ['stonewt', 'stoneweight', 'totalstoneweight']),
      'StoneWeight': weight(const ['stonewt', 'stoneweight', 'totalstoneweight']),
      'TotalStoneWeight': weight(const ['totalstoneweight', 'stonewt', 'stoneweight']),
      'DiamondWeight': weight(const ['diamondweight', 'diamondwt', 'totaldiamondweight']),
      'TotalDiamondWeight': weight(const ['totaldiamondweight', 'diamondweight', 'diamondwt']),
      'FinePercent': money(const ['finepercent', 'finepercentage'], '0'),
      'WastagePercent': money(const ['wastagepercent', 'wastagepercentage'], '0'),
      'FineWt': weight(const ['finewt', 'fineweight']),
      'WastageWt': weight(const ['wastagewt', 'wastageweight']),
      'FineWastageWt': weight(const ['finewastagewt', 'totalfinewithwstagewt', 'finewastageweight']),
      'MetalRate': money(const ['metalrate', 'ratepergram', 'rate'], '0'),
      'MakingPerGram': money(const ['makingpergram'], '0'),
      'MakingPercentage': money(const ['makingpercentage', 'makingpercent'], '0'),
      'MakingFixedAmt': money(const ['makingfixedamt', 'fixedmaking'], '0'),
      'MakingFixedWastage': weight(const ['makingfixedwastage', 'fixedwastage', 'fixwastage']),
      'StoneAmount': money(const ['stoneamount', 'stoneamt'], '0'),
      'DiamondAmount': money(const ['diamondamount', 'diamondamt'], '0'),
      'MetalAmount': money(const ['metalamt', 'metalamount'], '0'),
      'ItemMakingAmount': money(const ['totalmakingamount', 'makingamt', 'makingamount'], '0'),
      'TotalItemAmt': money(const ['itemamt', 'totalitemamt', 'totalitemamount'], '0'),
      'HallmarkAmt': money(const ['hallmarkamount', 'huidamount'], '0'),
      'TagWeight': weight(const ['tagwt', 'tagweight']),
      'FindingWeight': weight(const ['findingwt']),
      'LanyardWeight': weight(const ['lanyardwt']),
      'PouchWeight': weight(const ['pouchwt', 'pouchweight']),
      'ClipQuantity': pick(const ['clipqty']).isEmpty ? '0' : pick(const ['clipqty']),
      'ClipWeight': weight(const ['clipwt']),
      'Testing': '0',
      'MRP': '0',
      'TaxId': taxId,
      'TaxPercentage': taxPercent.trim().isEmpty ? '0' : taxPercent.trim(),
      'Stones': const <Map<String, dynamic>>[],
      'Diamonds': const <Map<String, dynamic>>[],
      if (!updating) 'Payments': const <Map<String, dynamic>>[],
    };
  }

  int _lineId(String Function(List<String> keys) pick) {
    final number = int.tryParse(pick(const ['grnlineid']).split('.').first);
    if (number != null && number > 0) return number;
    return 0;
  }

  StockItem _stock(Map<String, dynamic> row) {
    final extras = <String, String>{};
    row.forEach((key, value) {
      final text = '$value'.trim();
      if (text.isEmpty || text == 'null') return;
      extras[_token(key)] = text;
    });
    final lineId = _int(row, const ['Id', 'RDPurchaseItemId', 'RdPurchaseItemId', 'PurchaseItemId']);
    if (lineId > 0) extras['grnlineid'] = '$lineId';
    final sku = _text(row, const ['StockKeepingUnit', 'SKU', 'Sku']);
    if (sku.isNotEmpty) extras['sku'] = sku;
    final itemCode = _text(row, const ['ItemCode', 'itemCode']);
    final design = _text(row, const ['DesignName', 'Design']);
    final gross = _text(row, const ['GrossWt', 'GrossWeight']);
    final net = _text(row, const ['NetWt', 'NetWeight']);
    final rfid = _text(row, const ['RFIDCode', 'TIDNumber']);
    final name = _text(row, const ['ProductName', 'DesignName', 'ItemName', 'Name']);
    final identity = itemCode.isNotEmpty
        ? itemCode
        : sku.isNotEmpty
            ? sku
            : (lineId > 0 ? 'grn-$lineId' : name);
    return StockItem(
      itemCode: identity,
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

  String _wt(double value) => value.toStringAsFixed(3);

  String _amt(double value) => value.toStringAsFixed(2);

  String _plain(String raw, {required int digits}) {
    final number = double.tryParse(raw.replaceAll(',', '').trim());
    if (number == null || number.isNaN) return digits == 2 ? '0.00' : '0.000';
    return number.toStringAsFixed(digits);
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

  List<Map<String, dynamic>> _masterRows(dynamic body) {
    final direct = _rows(body);
    if (direct.length > 1) return direct;
    final walked = _walkRows(body, 0);
    if (walked.length > direct.length) return walked;
    return direct;
  }

  List<Map<String, dynamic>> _walkRows(dynamic body, int depth) {
    if (depth > 4) return const [];
    if (body is String) {
      final text = body.trim();
      if (text.startsWith('[') || text.startsWith('{')) {
        try {
          return _walkRows(jsonDecode(text), depth + 1);
        } catch (_) {}
      }
      return const [];
    }
    if (body is List) {
      final rows = body.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
      if (rows.isNotEmpty) return rows;
      for (final item in body) {
        final found = _walkRows(item, depth + 1);
        if (found.isNotEmpty) return found;
      }
      return const [];
    }
    if (body is Map) {
      var best = const <Map<String, dynamic>>[];
      for (final value in body.values) {
        final found = _walkRows(value, depth + 1);
        if (found.length > best.length) best = found;
      }
      return best;
    }
    return const [];
  }

  List<Map<String, dynamic>> _rows(dynamic body) {
    if (body is String) {
      final text = body.trim();
      if (text.startsWith('[') || text.startsWith('{')) {
        try {
          return _rows(jsonDecode(text));
        } catch (_) {}
      }
      return const [];
    }
    if (body is List) {
      return body.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
    }
    if (body is Map) {
      final map = Map<String, dynamic>.from(body);
      if (map.containsKey('InvoiceNo') ||
          map.containsKey('VendorName') ||
          map.containsKey('RDPurchaseId')) {
        return [map];
      }
      final nested = _nestedRows(map);
      if (nested.isNotEmpty) return nested;
      if (map.containsKey('Id')) return [map];
    }
    return const [];
  }

  List<Map<String, dynamic>> _nestedRows(Map<String, dynamic> body) {
    for (final key in const [
      'Data',
      'data',
      'Items',
      'items',
      'Result',
      'result',
      'RDPurchase',
      'rdPurchase',
      'RDPurchaseList',
      'rdPurchaseList',
      'PurchaseList',
      'purchaseList',
      'Table',
      'table',
      'Table1',
    ]) {
      if (!body.containsKey(key)) continue;
      final found = _rows(body[key]);
      if (found.isNotEmpty) return found;
    }
    return const [];
  }

  Map<String, dynamic>? _partyRow(dynamic body) {
    if (body is! Map) return null;
    final row = Map<String, dynamic>.from(body);
    final nested = row['Data'] ?? row['data'] ?? row['Result'] ?? row['result'];
    if (nested is Map && _int(Map<String, dynamic>.from(nested), const ['Id', 'VendorId', 'PartyId']) > 0) {
      return Map<String, dynamic>.from(nested);
    }
    if (_int(row, const ['Id', 'VendorId', 'PartyId']) > 0) return row;
    return null;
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
