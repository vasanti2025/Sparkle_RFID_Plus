import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/rfid/tray_connect_sheet.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../../../core/session/app_session.dart';
import '../../../quotation/data/catalogues.dart';
import '../../../quotation/domain/entities/customer_record.dart';
import '../../../quotation/domain/entities/quotation_detail.dart';
import '../../data/invoice_api.dart';
import '../../data/invoice_mapper.dart';
import '../../data/invoice_layout.dart';
import '../../domain/invoice_calc.dart';
import '../../domain/invoice_form.dart';
import '../../domain/invoice_tax.dart';
import '../../../products/data/product_sheet_import.dart';
import '../../invoice_lookup.dart';
import '../../invoice_models.dart';
import '../../../delivery/data/page_layout.dart';
import '../../../quotation/presentation/pages/add_customer_page.dart';
import '../invoice_fields.dart';
import 'sparkle_invoice_item_page.dart';

class SparkleInvoiceFormPage extends StatefulWidget {
  const SparkleInvoiceFormPage({super.key, this.invoiceId = 0, this.quotation});

  final int invoiceId;

  /// When set, Add Invoice opens with this quotation's customer and items.
  final QuotationDetail? quotation;

  @override
  State<SparkleInvoiceFormPage> createState() => _SparkleInvoiceFormPageState();
}

class _SparkleInvoiceFormPageState extends State<SparkleInvoiceFormPage> {
  final _api = InvoiceApi();
  final _form = InvoiceForm();
  final _customer = TextEditingController();
  final _scan = TextEditingController();
  final _discount = TextEditingController();
  final _ro = TextEditingController();
  final _courier = TextEditingController();
  final _billAdvance = TextEditingController();
  final _adjustPay = TextEditingController();
  final _creditPay = TextEditingController();
  final _mobile = TextEditingController();
  final _soldBy = TextEditingController();
  final _quotation = TextEditingController();
  final _order = TextEditingController();
  var _loading = true;
  var _saving = false;
  var _customerSuggest = false;
  var _trayBusy = false;
  var _importing = false;
  final _tray = RfidTrayScan();
  Timer? _stockTimer;
  var _stockToken = 0;
  List<Map<String, dynamic>> _stockHits = const [];
  String? _error;
  List<InvoiceBranch> _branches = const [];
  Map<int, InvoiceBranchPlace> _places = const {};
  List<Map<String, dynamic>> _taxes = const [];
  Map<String, double> _purityRates = const {};
  List<Map<String, dynamic>> _coupons = const [];
  List<Map<String, dynamic>> _offers = const [];
  CustomerIndex _customers = CustomerIndex(const []);
  Map<int, Map<String, dynamic>> _customerRows = {};
  List<PageControl> _controls = const [];
  var _gstInvoiceNo = '';
  var _plainInvoiceNo = '';

  @override
  void initState() {
    super.initState();
    _form.branchId = AppSession.branchId;
    _form.branchName = AppSession.branchName;
    _form.showTds = true;
    _boot();
  }

  @override
  void dispose() {
    _customer.dispose();
    _stockTimer?.cancel();
    _tray.cancel();
    _scan.dispose();
    _discount.dispose();
    _ro.dispose();
    _courier.dispose();
    _billAdvance.dispose();
    _adjustPay.dispose();
    _creditPay.dispose();
    _mobile.dispose();
    _soldBy.dispose();
    _quotation.dispose();
    _order.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      _branches = await loadInvoiceBranches();
      if (AppSession.clientCode.isNotEmpty && AppSession.token.isNotEmpty) {
        try {
          final places = await _api.branches();
          if (places.isNotEmpty) {
            _places = {for (final place in places) place.id: place};
            _branches = [for (final place in places) (id: place.id, name: place.name)];
          }
          _taxes = await _api.taxMasters();
          try {
            _purityRates = await Injection.orders.dailyRates(AppSession.clientCode);
          } catch (_) {}
          _coupons = await _api.coupons();
        } catch (_) {}
      }
      if (_form.branchId <= 0 && _branches.isNotEmpty) {
        _form.branchId = preferredBranchId(_branches);
      }
      if (AppSession.clientCode.isNotEmpty && AppSession.token.isNotEmpty) {
        try {
          _offers = await _api.offers(branchId: _form.branchId);
        } catch (_) {}
      }
      _rememberBranch();
      if (AppSession.clientCode.isNotEmpty) {
        try {
          final loadedCustomers = await _api.customers(branchId: _form.branchId);
          _customers = loadedCustomers.index;
          _customerRows = loadedCustomers.rows;
        } catch (_) {}
      }
      if (widget.invoiceId > 0 && AppSession.clientCode.isNotEmpty) {
        final loaded = await _api.byId(widget.invoiceId);
        _copy(loaded);
        _rememberBranch();
        if (_form.customerId > 0) _rememberCustomer(_form.customerId);
      } else if (AppSession.clientCode.isNotEmpty) {
        await _loadInvoiceNumber();
      }
      _controls = await loadInvoiceControls();
    } catch (error) {
      _error = error is ServerException ? error.message : 'Invoice could not be opened';
      if (_controls.isEmpty) {
        try {
          _controls = await loadInvoiceControls();
        } catch (_) {}
      }
    }
    if (!mounted) return;
    if (widget.invoiceId <= 0) _useBranchTax();
    final quotation = widget.quotation;
    if (widget.invoiceId <= 0 && quotation != null) {
      await _applyQuotation(quotation);
      if (!mounted) return;
      _applyInvoiceNumber();
    }
    _customer.text = _form.customerName;
    _mobile.text = _form.mobile;
    _soldBy.text = _form.soldBy;
    _quotation.text = _form.quotationNo;
    _order.text = _form.orderNo;
    _discount.text = _form.discountPercent == 0 ? '' : '${_form.discountPercent}';
    _ro.text = _form.manualRODiscountAmount == 0 ? '' : money(_form.manualRODiscountAmount);
    _courier.text = _form.courierCharge == 0 ? '' : money(_form.courierCharge);
    _billAdvance.text = _form.previousAdvanceUsed == 0 ? '' : money(_form.previousAdvanceUsed);
    _form.recalculate();
    setState(() => _loading = false);
  }

  Future<void> _applyQuotation(QuotationDetail detail) async {
    final source = detail.source;
    final branchId = int.tryParse('${source['BranchId'] ?? ''}') ?? 0;
    if (branchId > 0 && branchId != _form.branchId) {
      _form.branchId = branchId;
      final branchName = '${source['BranchName'] ?? ''}'.trim();
      if (branchName.isNotEmpty && branchName.toLowerCase() != 'null') {
        _form.branchName = branchName;
      }
      _rememberBranch();
      _useBranchTax();
      if (AppSession.clientCode.isNotEmpty) {
        try {
          final loadedCustomers = await _api.customers(branchId: _form.branchId);
          _customers = loadedCustomers.index;
          _customerRows = loadedCustomers.rows;
        } catch (_) {}
      }
    }
    _form.customerId = detail.customer.id;
    _form.customerName = detail.customer.name.trim();
    _form.mobile = detail.customer.mobile.trim();
    if (_form.customerId > 0) _rememberCustomer(_form.customerId);
    if (_form.customerName.isEmpty || _form.mobile.isEmpty) {
      for (final customer in _customers.records) {
        if (customer.id != _form.customerId || _form.customerId <= 0) continue;
        if (_form.customerName.isEmpty) _form.customerName = customer.name;
        if (_form.mobile.isEmpty) _form.mobile = customer.mobile;
        break;
      }
    }
    _form.quotationId = detail.id;
    _form.quotationNo = detail.number.trim();
    _form.gstCheckbox = detail.gstApplied;
    _form.gstCheckboxConfirm = detail.gstApplied;
    final discount = double.tryParse('${source['Discount'] ?? ''}'.replaceAll(',', '')) ?? 0;
    if (discount != 0) _form.manualRODiscountAmount = discount;
    final courier = double.tryParse('${source['CourierCharge'] ?? ''}'.replaceAll(',', '')) ?? 0;
    if (courier != 0) _form.courierCharge = courier;
    final rows = quotationItemRows(source);
    _form.skus
      ..clear()
      ..addAll([
        for (final row in rows) skuFromQuotationItem(row),
      ]);
    if (_form.skus.isEmpty) {
      for (final item in detail.items) {
        final row = <String, dynamic>{
          for (final entry in item.extras.entries) entry.key: entry.value,
          'ItemCode': item.itemCode,
          'ProductName': item.name,
          'RFIDCode': item.rfid,
          'GrossWt': item.gross,
          'NetWt': item.net,
          'DesignName': item.design,
          'QuotationItemId': item.extras['quotationitemid'] ?? '',
        };
        _form.skus.add(skuFromQuotationItem(row));
      }
    }
    for (final sku in _form.skus) {
      calculateSku(sku, isGstOnItem: _form.isGstOnItem, taxPercent: _form.gstCheckbox ? _form.taxPercent : 0);
    }
  }

  Future<void> _loadInvoiceNumber() async {
    if (widget.invoiceId > 0 || AppSession.clientCode.isEmpty) return;
    try {
      final numbers = await _api.lastNumbers(branchId: _form.branchId);
      _gstInvoiceNo = numbers.gst;
      _plainInvoiceNo = numbers.plain;
      _applyInvoiceNumber();
    } catch (_) {}
  }

  void _applyInvoiceNumber() {
    if (widget.invoiceId > 0) return;
    final gst = _form.gstCheckbox && _form.gstCheckboxConfirm;
    final raw = gst ? _gstInvoiceNo : _plainInvoiceNo;
    _form.invoiceNumber = _nextInvoiceNumber(raw, gst: gst);
  }

  String _nextInvoiceNumber(String raw, {required bool gst}) {
    final text = raw.trim();
    final slash = text.indexOf('/');
    final head = slash >= 0 ? text.substring(0, slash) : text;
    final tail = slash >= 0 ? text.substring(slash) : '';
    final current = int.tryParse(head.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final next = current + 1;
    if (!gst) return '$next';
    if (tail.isNotEmpty) return '$next$tail';
    return '$next/${_financialYear(_form.invoiceDate)}';
  }

  String _financialYear(DateTime date) {
    final start = date.month >= 4 ? date.year : date.year - 1;
    return '$start-${start + 1}';
  }

  void _copy(InvoiceForm loaded) {
    _form
      ..id = loaded.id
      ..invoiceNumber = loaded.invoiceNumber
      ..customerId = loaded.customerId
      ..customerName = loaded.customerName
      ..mobile = loaded.mobile
      ..customerPan = loaded.customerPan
      ..branchId = loaded.branchId == 0 ? _form.branchId : loaded.branchId
      ..gstCheckbox = loaded.gstCheckbox
      ..gstCheckboxConfirm = loaded.gstCheckboxConfirm
      ..taxPercent = loaded.taxPercent
      ..courierCharge = loaded.courierCharge
      ..gstDiscout = loaded.gstDiscout
      ..discountPercent = loaded.discountPercent
      ..manualRODiscountAmount = loaded.manualRODiscountAmount
      ..advanceamount = loaded.advanceamount
      ..totalFineGold = loaded.totalFineGold
      ..previousAdvanceUsed = loaded.previousAdvanceUsed
      ..source = loaded.source
      ..soldBy = loaded.soldBy;
    _form.skus
      ..clear()
      ..addAll(loaded.skus);
    _form.payments
      ..clear()
      ..addAll(loaded.payments);
  }

  Future<void> _scanItem() async {
    final code = _scan.text.trim();
    if (code.isEmpty) return;
    if (_form.customerName.trim().isEmpty) {
      _toast('Select a customer before adding items');
      return;
    }
    try {
      final rows = await _api.labelledStock(code, branchId: _form.branchId);
      if (!mounted) return;
      Map<String, dynamic>? match;
      for (final row in rows) {
        final item = '${row['ItemCode'] ?? ''}'.trim().toLowerCase();
        final rfid = '${row['RFIDCode'] ?? ''}'.trim().toLowerCase();
        if (item == code.toLowerCase() || rfid == code.toLowerCase()) {
          match = row;
          break;
        }
      }
      match ??= rows.length == 1 ? rows.first : null;
      if (match == null) {
        if (rows.isNotEmpty) {
          setState(() => _stockHits = rows.take(8).toList());
          return;
        }
        _toast('No labelled stock for $code');
        return;
      }
      _addStock(match);
    } catch (error) {
      _toast(error is ServerException ? error.message : 'Stock lookup failed');
    }
  }

  void _queueStock(String value) {
    _stockTimer?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() => _stockHits = const []);
      return;
    }
    _stockTimer = Timer(const Duration(milliseconds: 300), () => _suggestStock(query));
  }

  Future<void> _suggestStock(String query) async {
    final token = ++_stockToken;
    try {
      final rows = await _api.labelledStock(query, branchId: _form.branchId);
      if (!mounted || token != _stockToken || _scan.text.trim() != query) return;
      setState(() => _stockHits = rows.take(8).toList());
    } catch (_) {
      if (!mounted || token != _stockToken) return;
      setState(() => _stockHits = const []);
    }
  }

  void _addStock(Map<String, dynamic> row) {
    if (_form.customerName.trim().isEmpty) {
      _toast('Select a customer before adding items');
      return;
    }
    setState(() {
      if (_takeStock(row)) _form.recalculate();
    });
  }

  bool _takeStock(Map<String, dynamic> row, {bool clearScan = true}) {
    final sku = skuFromStock(row, metalRate: _stockRate(row));
    final code = sku.itemCode.trim().toLowerCase();
    final rfid = sku.rfidCode.trim().toLowerCase();
    final exists = _form.skus.any((current) {
      final item = current.itemCode.trim().toLowerCase();
      final tag = current.rfidCode.trim().toLowerCase();
      return (code.isNotEmpty && item == code) || (rfid.isNotEmpty && tag == rfid && tag.isNotEmpty);
    });
    if (exists) return false;
    calculateSku(sku, isGstOnItem: _form.isGstOnItem, taxPercent: _form.gstCheckbox ? _form.taxPercent : 0);
    _form.skus.add(sku);
    if (clearScan) {
      _scan.clear();
      _stockHits = const [];
    }
    return true;
  }

  void _resetScan() {
    _stockTimer?.cancel();
    _scan.clear();
    setState(() => _stockHits = const []);
  }

  Future<void> _importExcel() async {
    if (_importing) return;
    if (_form.customerName.trim().isEmpty) {
      _toast('Select a customer before adding items');
      return;
    }
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'xls'],
      withData: true,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final bytes = file.bytes ?? (file.path == null ? null : await File(file.path!).readAsBytes());
    if (bytes == null || bytes.isEmpty) {
      _toast('Could not read the Excel file');
      return;
    }
    setState(() => _importing = true);
    final table = await parseExcelTableAsync(bytes);
    if (!mounted) return;
    if (table.rows.isEmpty) {
      setState(() => _importing = false);
      _toast('The Excel file has no item rows');
      return;
    }
    var added = 0;
    for (final row in table.rows) {
      final code = _excelCode(row, table.headers);
      if (code.isEmpty) continue;
      try {
        final stock = await _matchStock(code);
        if (stock != null && _takeStock(stock, clearScan: false)) added++;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _importing = false;
      if (added > 0) _form.recalculate();
    });
    _toast(added == 0 ? 'No matching stock in the Excel file' : '$added items added');
  }

  String _excelCode(Map<String, String> row, List<String> headers) {
    String? item;
    String? rfid;
    for (final header in headers) {
      final key = header.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      final value = (row[header] ?? '').trim();
      if (value.isEmpty) continue;
      if (key.contains('itemcode') || key == 'item') item ??= value;
      if (key.contains('rfid')) rfid ??= value;
    }
    if (item != null) return item;
    if (rfid != null) return rfid;
    for (final value in row.values) {
      final text = value.trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Future<Map<String, dynamic>?> _matchStock(String code) async {
    final rows = await _api.labelledStock(code, branchId: _form.branchId);
    final needle = code.toLowerCase();
    for (final row in rows) {
      final item = '${row['ItemCode'] ?? ''}'.trim().toLowerCase();
      final rfid = '${row['RFIDCode'] ?? ''}'.trim().toLowerCase();
      if (item == needle || rfid == needle) return row;
    }
    return null;
  }

  Future<void> _trayScan() async {
    if (_trayBusy) return;
    if (_form.customerName.trim().isEmpty) {
      _toast('Select a customer before adding items');
      return;
    }
    if (!RfidService.instance.isSupported) {
      _toast('Bluetooth tray runs on Android.');
      return;
    }
    setState(() => _trayBusy = true);
    final blocked = await RfidService.instance.init(preferTray: true);
    if (!mounted) return;
    if (!RfidService.instance.trayConnected || _needsTray(blocked)) {
      setState(() => _trayBusy = false);
      final connected = await showTrayConnectSheet(context);
      if (!connected || !mounted) return;
      setState(() => _trayBusy = true);
    }
    var read = await _tray.collect(preferTray: true, inventoryBank: kEpcInventoryMode);
    if (!mounted) return;
    if (_needsTray(read.error)) {
      setState(() => _trayBusy = false);
      final connected = await showTrayConnectSheet(context);
      if (!connected || !mounted) return;
      setState(() => _trayBusy = true);
      read = await _tray.collect(preferTray: true, inventoryBank: kEpcInventoryMode);
      if (!mounted) return;
    }
    if (read.error != null || read.codes.isEmpty) {
      setState(() => _trayBusy = false);
      _toast(read.error ?? 'No tag found');
      return;
    }
    final rows = await _stockForTray(read.codes);
    if (!mounted) return;
    var added = 0;
    for (final row in rows) {
      if (_takeStock(row, clearScan: false)) added++;
    }
    setState(() {
      _trayBusy = false;
      if (added > 0) _form.recalculate();
    });
    _toast(added == 0 ? 'Tags scanned but items were not found in stock.' : '$added items added');
  }

  bool _needsTray(String? error) {
    if (error == null) return false;
    final text = error.toLowerCase();
    return text.contains('rfid init') || text.contains('bluetooth') || text.contains('tray');
  }

  Future<List<Map<String, dynamic>>> _stockForTray(List<String> codes) async {
    final rows = <String, Map<String, dynamic>>{};
    void keep(Map<String, dynamic> row) {
      final code = '${row['ItemCode'] ?? row['RFIDCode'] ?? row['Id'] ?? ''}'.trim().toLowerCase();
      if (code.isEmpty) return;
      rows[code] = row;
    }

    try {
      final tidRows = await _api.labelledByTids(codes, branchId: _form.branchId);
      final trusted = tidRows.length <= codes.length;
      for (final row in tidRows) {
        if (trusted || _rowMatchesScan(row, codes)) keep(row);
      }
    } catch (_) {}
    final queries = <String>[];
    final seen = <String>{};
    for (final code in codes) {
      for (final key in scanLookupKeys(code)) {
        final text = key.trim();
        if (text.isEmpty || !seen.add(text.toLowerCase())) continue;
        queries.add(text);
        if (queries.length >= 24) break;
      }
      if (queries.length >= 24) break;
    }
    for (final query in queries) {
      try {
        for (final row in await _api.labelledStock(query, branchId: _form.branchId)) {
          keep(row);
        }
      } catch (_) {}
    }
    return rows.values.toList();
  }

  bool _rowMatchesScan(Map<String, dynamic> row, List<String> codes) {
    final values = [
      '${row['ItemCode'] ?? ''}',
      '${row['RFIDCode'] ?? ''}',
      '${row['TIDNumber'] ?? row['TidNumber'] ?? ''}',
    ].map((value) => value.trim().toLowerCase()).where((value) => value.isNotEmpty);
    for (final code in codes) {
      for (final key in scanLookupKeys(code)) {
        final needle = key.trim().toLowerCase();
        if (needle.isEmpty) continue;
        for (final value in values) {
          if (value == needle || (needle.length >= 4 && (value.endsWith(needle) || needle.endsWith(value)))) return true;
        }
      }
    }
    return false;
  }

  Future<void> _addManual({bool urd = false}) async {
    if (_form.customerName.trim().isEmpty) {
      _toast('Select a customer before adding items');
      return;
    }
    final sku = InvoiceSku()..oldGoldPurchase = urd;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SparkleInvoiceItemPage(
          sku: sku,
          isGstOnItem: _form.isGstOnItem,
          taxPercent: _form.gstCheckbox ? _form.taxPercent : 0,
          controls: invoiceControlsIn(_controls, 'item'),
          allowUrd: urd || _form.skus.any((line) => !line.oldGoldPurchase),
        ),
      ),
    );
    if (saved == true) {
      setState(() {
        _form.skus.add(sku);
        _form.recalculate();
      });
    }
  }

  Future<void> _editSku(int index) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SparkleInvoiceItemPage(
          sku: _form.skus[index],
          isGstOnItem: _form.isGstOnItem,
          taxPercent: _form.gstCheckbox ? _form.taxPercent : 0,
          controls: invoiceControlsIn(_controls, 'item'),
          allowUrd: false,
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() => _form.recalculate());
    }
  }

  Future<void> _addPayment() async {
    final payment = InvoicePayment();
    final saved = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Add payment',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, _) => _PaymentDialog(
        payment: payment,
        gst: _form.gstCheckbox,
        customerAdvance: _form.advanceamount,
        loyaltyPoints: _customerNumber(_form.customerSource, const ['LoyaltyPoints', 'AvailableLoyaltyPoints', 'AvlLoyaltyPoints', 'LoyaltyBalance']),
      ),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(scale: Tween<double>(begin: 0.94, end: 1).animate(curved), child: child),
        );
      },
    );
    if (saved == true) {
      setState(() {
        _form.payments.add(payment);
        _form.recalculate();
      });
    }
  }

  Future<void> _save() async {
    _applyHeader();
    for (final control in _controls) {
      if (!invoiceFieldRequired(control)) continue;
      if (_missing(control)) {
        _toast('${control.label} is required');
        return;
      }
    }
    var errors = _form.validate();
    if (errors.contains('PAN_REQUIRED')) {
      final pan = await _askPan();
      if (pan == null || pan.isEmpty) return;
      _form.customerPan = pan;
      _form.panAccepted = true;
      errors = _form.validate();
    }
    final blocking = errors.where((error) => error != 'PAN_REQUIRED').toList();
    if (blocking.isNotEmpty) {
      _toast(blocking.first);
      return;
    }
    if (AppSession.clientCode.isEmpty) {
      _toast('Sign in to save the invoice');
      return;
    }
    setState(() => _saving = true);
    try {
      await _stampUrdNumbers();
      await _api.save(_form);
      try {
        await _api.updateCustomerLedger(_form);
      } catch (_) {}
      if (!mounted) return;
      AppHaptics.success();
      _toast(_form.id > 0 ? 'Invoice updated' : 'Invoice saved');
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppHaptics.error();
      _toast(error is ServerException ? error.message : 'Invoice could not be saved');
    }
  }

  Future<void> _stampUrdNumbers() async {
    final lines = _form.skus.where((sku) => sku.oldGoldPurchase && sku.urdNo.trim().isEmpty).toList();
    if (lines.isEmpty || widget.invoiceId > 0) return;
    final numbers = await _api.lastUrdNumbers(branchId: _form.branchId);
    final pakka = _form.gstCheckboxConfirm;
    var next = int.tryParse(pakka ? numbers.pakka : numbers.kachha) ?? 0;
    for (final sku in lines) {
      next += 1;
      sku.urdNo = pakka ? 'P$next' : '$next';
    }
  }

  Future<String?> _askPan() async {
    final field = TextEditingController();
    final pan = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('PAN required'),
        content: TextField(
          controller: field,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'ABCDE1234F'),
        ),
        actions: [
          TextButton(onPressed: AppHaptics.press(() => Navigator.pop(context)), child: const Text('Cancel')),
          TextButton(
            onPressed: AppHaptics.press(() => Navigator.pop(context, field.text.trim().toUpperCase())),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    field.dispose();
    return pan;
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return PopScope(
      canPop: !_saving,
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: InvoiceColors.page,
            appBar: AppBar(
              backgroundColor: InvoiceColors.primary,
              foregroundColor: Colors.white,
              title: Text(
                widget.invoiceId > 0 ? 'Edit Invoice Entry' : 'Add Invoice Entry',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              actions: [
                if (_saveControl() != null)
                  TextButton(
                    onPressed: AppHaptics.press(_saving ? null : _save),
                    child: Text(
                      _saving ? 'Saving' : _saveControl()!.label,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                    ),
                  ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: _fields(),
            ),
          ),
          if (_saving) ...[
            const ModalBarrier(dismissible: false, color: Color(0xB3FFFFFF)),
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: InvoiceColors.title),
                  SizedBox(height: 16),
                  Text('Saving invoice', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: InvoiceColors.ink)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _fields() {
    final lookup = invoiceControlsIn(_controls, 'lookup');
    final scan = lookup.where((control) => control.key == 'ItemCode').toList();
    final urd = lookup.where((control) => control.key == 'urd').toList();
    final payButton = invoiceControlsIn(_controls, 'payment').where((control) => control.key == 'addPayment').toList();
    return [
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(_error!, style: const TextStyle(color: InvoiceColors.danger)),
        ),
      _section(
        'Order Details',
        'Invoice number, branch, date and customer',
        _topFields(),
      ),
      _section('Items', 'Swipe the table sideways to see every column', [
        if (scan.isNotEmpty)
          _input(
            scan.first,
            controller: _scan,
            onChanged: _queueStock,
            onSubmitted: (_) => _scanItem(),
            suffix: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _blackIcon(Icons.upload_file_outlined, 'Import Excel', _importing ? null : _importExcel),
                  _blackIcon(Icons.bluetooth, 'Tray scan', _trayBusy ? null : _trayScan),
                  _blackIcon(Icons.restart_alt, 'Reset', _resetScan),
                  _blackIcon(Icons.add, 'Add Unlabelled stock', () => _addManual()),
                ],
              ),
            ),
          ),
          if (_stockHits.isNotEmpty)
            Material(
              color: const Color(0xFFF6F5F2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: InvoiceColors.card),
              ),
              child: Column(
                children: [
                  for (final row in _stockHits)
                    ListTile(
                      dense: true,
                      title: Text(
                        '${row['ItemCode'] ?? row['RFIDCode'] ?? 'Item'}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: InvoiceColors.ink),
                      ),
                      subtitle: Text(
                        '${row['ProductName'] ?? row['SKU'] ?? row['DesignName'] ?? ''}'.trim(),
                        style: const TextStyle(fontSize: 12, color: InvoiceColors.muted),
                      ),
                      onTap: AppHaptics.press(() => _addStock(row)),
                    ),
                ],
              ),
            ),
        if (urd.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              style: invoiceOutlineButton(),
              onPressed: AppHaptics.press(
                _form.skus.any((line) => !line.oldGoldPurchase) ? () => _addManual(urd: true) : null,
              ),
              child: Text(urd.first.label),
            ),
          ),
        _itemList(),
      ]),
      _section('Amount Summary', 'Payments, discount and balance settle', [
        ..._deals(),
        for (final control in invoiceControlsIn(_controls, 'paymentsummary'))
          if (!control.readOnly) _summaryInput(control),
        _summaryTotals(),
        Row(
          children: [
            const Text('Payments', style: TextStyle(fontWeight: FontWeight.w800)),
            const Spacer(),
            if (payButton.isNotEmpty)
              TextButton(onPressed: AppHaptics.press(_addPayment), child: Text(payButton.first.label)),
          ],
        ),
        if (_form.payments.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('No payments', style: TextStyle(color: InvoiceColors.hint)),
          )
        else
          Padding(padding: const EdgeInsets.only(bottom: 8), child: _paymentTable()),
        if (_form.totals.totalBalanceAmount < 0) _balanceSettle(),
      ]),
    ];
  }

  Widget _section(String title, String subtitle, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE6E8EC)),
        boxShadow: const [BoxShadow(color: Color(0x101B1714), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: InvoiceColors.ink)),
          const SizedBox(height: 2),
          Text(subtitle, style: const TextStyle(fontSize: 12, color: InvoiceColors.muted)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  List<Widget> _topFields() {
    final controls = [
      for (final control in invoiceControlsIn(_controls, 'top'))
        if (control.key != 'addCustomer') control,
    ];
    PageControl? find(String key) {
      for (final control in controls) {
        if (control.key == key) return control;
      }
      return null;
    }

    const placed = {'invoiceNumber', 'Branch', 'invoiceDate', 'customerName', 'Mobile', 'gstCheckbox', 'Quotation', 'Order', 'SoldBy'};
    final rows = <Widget>[_invoiceNoLabel(find('invoiceNumber'), find('gstCheckbox'))];
    final branch = find('Branch');
    final date = find('invoiceDate');
    if (branch != null || date != null) {
      rows.add(_halfRow(
        branch == null ? const SizedBox.shrink() : _header(branch),
        date == null ? const SizedBox.shrink() : _header(date),
      ));
    }
    final name = find('customerName');
    final mobile = find('Mobile');
    if (name != null || mobile != null) {
      rows.add(_halfRow(
        name == null ? const SizedBox.shrink() : _header(name),
        mobile == null ? const SizedBox.shrink() : _header(mobile),
      ));
    }
    if (_showCustomerLedger) rows.add(_ledgerRow());

    Widget? pending;
    void take(Widget field) {
      if (pending == null) {
        pending = field;
        return;
      }
      rows.add(_halfRow(pending!, field));
      pending = null;
    }

    for (final control in controls) {
      if (placed.contains(control.key)) continue;
      take(_header(control));
    }
    if (pending != null) rows.add(_halfRow(pending!, const SizedBox.shrink()));
    return rows;
  }

  Widget _invoiceNoLabel(PageControl? control, PageControl? gst) {
    final title = control?.label.trim().isNotEmpty == true ? control!.label.trim() : 'Invoice No';
    final number = _form.invoiceNumber.trim();
    final gstLabel = gst == null
        ? 'GST'
        : (_form.taxName.trim().isEmpty ? gst.label : _form.taxName);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$title  ${number.isEmpty ? '-' : number}',
              style: const TextStyle(color: Color(0xFF1565C0), fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          if (gst != null) ...[
            Text(gstLabel, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: InvoiceColors.ink)),
            Switch(
              value: _form.gstCheckbox,
              activeThumbColor: Colors.white,
              activeTrackColor: InvoiceColors.title,
              onChanged: gst.readOnly
                  ? null
                  : (value) => setState(() {
                      _form.gstCheckbox = value;
                      _form.gstCheckboxConfirm = value;
                      _applyInvoiceNumber();
                      _form.recalculate();
                    }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _ledgerRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: InvoiceBox(label: 'Fine Gold', value: _form.totalFineGold.toStringAsFixed(3), readOnly: true)),
        const SizedBox(width: 8),
        Expanded(child: InvoiceBox(label: 'Advance Amount', value: _form.advanceamount.toStringAsFixed(3), readOnly: true)),
        const SizedBox(width: 8),
        Expanded(child: InvoiceBox(label: 'Balance Amount', value: _form.balanceamount.toStringAsFixed(3), readOnly: true)),
      ],
    );
  }

  Widget _halfRow(Widget left, Widget right) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 8),
        Expanded(child: right),
      ],
    );
  }

  Widget _header(PageControl control) {
    switch (control.key) {
      case 'Branch':
        return InvoiceSelect<int>(
          label: control.label,
          required: invoiceFieldRequired(control),
          hint: control.placeholder,
          value: _branches.any((branch) => branch.id == _form.branchId) ? _form.branchId : null,
          options: [for (final branch in _branches) (value: branch.id, label: branch.name)],
          onChanged: control.readOnly
              ? null
              : (value) async {
                  setState(() {
                    _form.branchId = value ?? 0;
                    _rememberBranch();
                    _useBranchTax();
                  });
                  await _loadCustomers();
                  await _loadOffers();
                  await _loadInvoiceNumber();
                  if (mounted) setState(() {});
                },
        );
      case 'customerName':
        final matches = _customerSuggest ? _customers.search(_customer.text, limit: 8) : const <CustomerRecord>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _input(
              control,
              controller: _customer,
              onChanged: (value) {
                _form.customerName = value;
                _form.customerId = 0;
                setState(() => _customerSuggest = value.trim().isNotEmpty);
              },
              suffix: _showAddCustomer
                  ? Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _blackIcon(
                        Icons.add,
                        _addCustomerControl?.label ?? 'Add customer',
                        control.readOnly ? null : _addCustomer,
                      ),
                    )
                  : null,
            ),
            if (matches.isNotEmpty)
              Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: InvoiceColors.card),
                ),
                child: Column(
                  children: [
                    for (final customer in matches)
                      ListTile(
                        dense: true,
                        title: Text(customer.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: InvoiceColors.ink)),
                        subtitle: Text(customer.mobile.isEmpty ? 'No mobile' : customer.mobile, style: const TextStyle(fontSize: 12, color: InvoiceColors.muted)),
                        onTap: AppHaptics.press(() => setState(() {
                          _customer.text = customer.name;
                          _form.customerName = customer.name;
                          _form.customerId = customer.id;
                          _form.mobile = customer.mobile;
                          _mobile.text = customer.mobile;
                          _rememberCustomer(customer.id);
                          _customerSuggest = false;
                        })),
                      ),
                  ],
                ),
              ),
          ],
        );
      case 'gstCheckbox':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            _form.taxName.trim().isEmpty ? control.label : _form.taxName,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: InvoiceColors.ink),
          ),
          value: _form.gstCheckbox,
          activeThumbColor: Colors.white,
          activeTrackColor: InvoiceColors.title,
          onChanged: control.readOnly
              ? null
              : (value) => setState(() {
                  _form.gstCheckbox = value;
                  _form.gstCheckboxConfirm = value;
                  _applyInvoiceNumber();
                  _form.recalculate();
                }),
        );
      case 'invoiceDate':
        return InvoiceBox(
          label: control.label,
          required: invoiceFieldRequired(control),
          value: formatInvoiceDate(_form.invoiceDate),
          onTap: control.readOnly
              ? null
              : () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _form.invoiceDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => _form.invoiceDate = picked);
                },
        );
      case 'invoiceNumber':
        return InvoiceBox(label: control.label, value: _form.invoiceNumber.isEmpty ? '-' : _form.invoiceNumber, readOnly: true);
      case 'Mobile':
        return _input(control, controller: _mobile, onChanged: (value) => _form.mobile = value);
      case 'SoldBy':
        return _input(control, controller: _soldBy, onChanged: (value) => _form.soldBy = value);
      case 'Quotation':
        return _input(control, controller: _quotation, onChanged: (value) => _form.quotationNo = value);
      case 'Order':
        return _input(control, controller: _order, onChanged: (value) => _form.orderNo = value);
      default:
        return InvoiceBox(label: control.label, value: invoiceControlText(_form, control.key), readOnly: true);
    }
  }

  Widget _input(
    PageControl control, {
    TextEditingController? controller,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
    Widget? suffix,
  }) {
    final number = control.kind.contains('number');
    return InvoiceBox(
      label: control.label,
      required: invoiceFieldRequired(control),
      hint: control.placeholder,
      controller: controller,
      readOnly: control.readOnly,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      suffix: suffix,
    );
  }

  Widget _blackIcon(IconData icon, String tip, VoidCallback? onPressed) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          backgroundColor: InvoiceColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFB7B3AC),
          fixedSize: const Size(32, 32),
          minimumSize: const Size(32, 32),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: AppHaptics.press(onPressed),
        icon: Icon(icon, size: 18),
      ),
    );
  }

  Widget _summaryInput(PageControl control) {
    final controller = switch (control.key) {
      'discountPercent' => _discount,
      'ManualRODiscountAmount' => _ro,
      'CourierCharge' => _courier,
      _ => null,
    };
    if (controller == null) {
      return InvoiceBox(label: control.label, value: invoiceControlText(_form, control.key), readOnly: true);
    }
    return _input(control, controller: controller, onChanged: (_) => setState(_syncMoney));
  }

  Widget _paymentTable() {
    Widget cell(String text, {double width = 72, bool header = false}) {
      return SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: header ? FontWeight.w800 : FontWeight.w600, color: header ? Colors.white : InvoiceColors.ink),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE6E8EC)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(
            children: [
              ColoredBox(
                color: const Color(0xFF6B7280),
                child: Row(
                  children: [
                    cell('Sr.No.', width: 52, header: true),
                    cell('Mode', width: 88, header: true),
                    cell('Amount', width: 72, header: true),
                    cell('Gold', width: 64, header: true),
                    cell('Silver', width: 64, header: true),
                    cell('Platinum', width: 72, header: true),
                    cell('Description', width: 110, header: true),
                    cell('Remove', width: 64, header: true),
                  ],
                ),
              ),
              for (var index = 0; index < _form.payments.length; index++)
                Row(
                  children: [
                    cell('${index + 1}', width: 52),
                    cell(_form.payments[index].mode, width: 88),
                    cell(_whole(_form.payments[index].amount), width: 72),
                    cell(_form.payments[index].gold == 0 ? '' : grams(_form.payments[index].gold), width: 64),
                    cell(_form.payments[index].silver == 0 ? '' : grams(_form.payments[index].silver), width: 64),
                    cell(_form.payments[index].platinum == 0 ? '' : grams(_form.payments[index].platinum), width: 72),
                    cell(_form.payments[index].description, width: 110),
                    SizedBox(
                      width: 64,
                      child: IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: AppHaptics.press(() => setState(() {
                          _form.payments.removeAt(index);
                          _form.recalculate();
                        })),
                        icon: const Icon(Icons.delete_outline, size: 18),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _balanceSettle() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('BALANCE SETTLE', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: InvoiceColors.muted)),
        ),
        Row(
          children: [
            Expanded(
              child: _settleChoice(
                label: 'Adjust in Bill/Order',
                checked: _form.settleAdjust,
                controller: _adjustPay,
                onChecked: (on) => _toggleSettle(adjust: true, on: on),
                onAmount: (value) => _form.adjustInBillOrderBalanceAmount = value,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _settleChoice(
                label: 'Credit',
                checked: _form.settleCredit,
                controller: _creditPay,
                onChecked: (on) => _toggleSettle(adjust: false, on: on),
                onAmount: (value) => _form.creditBalanceAmount = value,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _settleChoice({
    required String label,
    required bool checked,
    required TextEditingController controller,
    required ValueChanged<bool> onChecked,
    required ValueChanged<double> onAmount,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(2, 2, 8, 2),
      decoration: BoxDecoration(
        color: checked ? const Color(0xFFF3F7FC) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: checked ? const Color(0xFF1565C0) : const Color(0xFFE6E8EC)),
      ),
      child: Row(
        children: [
          Checkbox(
            value: checked,
            visualDensity: VisualDensity.compact,
            activeColor: const Color(0xFF1565C0),
            onChanged: (value) {
              AppHaptics.click();
              onChecked(value ?? false);
            },
          ),
          Expanded(
            child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          if (checked)
            SizedBox(
              width: 72,
              child: TextField(
                controller: controller,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => onAmount(readNum(value)),
              ),
            ),
        ],
      ),
    );
  }

  void _toggleSettle({required bool adjust, required bool on}) {
    setState(() {
      if (adjust) {
        _form.settleAdjust = on;
        if (!on) {
          _form.adjustInBillOrderBalanceAmount = 0;
          _adjustPay.clear();
        } else if (_form.adjustInBillOrderBalanceAmount == 0) {
          final seed = _form.settleCredit ? 0.0 : _settleSeed();
          _form.adjustInBillOrderBalanceAmount = seed;
          _adjustPay.text = seed.toStringAsFixed(3);
        }
      } else {
        _form.settleCredit = on;
        if (!on) {
          _form.creditBalanceAmount = 0;
          _creditPay.clear();
        } else if (_form.creditBalanceAmount == 0) {
          final seed = _form.settleAdjust ? 0.0 : _settleSeed();
          _form.creditBalanceAmount = seed;
          _creditPay.text = seed.toStringAsFixed(3);
        }
      }
    });
  }

  double _settleSeed() {
    final due = _form.totals.totalBalanceAmount;
    if (due < 0) return due.abs();
    if (_form.payments.isEmpty) return 0;
    return _form.payments.last.amount;
  }

  Widget _itemList() {
    if (_form.skus.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('No items', style: TextStyle(color: InvoiceColors.hint)),
      );
    }
    final rows = _form.skus;
    final totals = _itemTotals(rows);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: InvoiceColors.card),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: const TableBorder(horizontalInside: BorderSide(color: Color(0xFFE6E8EC))),
            children: [
              TableRow(
                decoration: const BoxDecoration(color: Color(0xFFF6F5F2)),
                children: [
                  for (final label in _itemHeaders) _itemCell(label, header: true, width: label == 'Item Details' ? 220 : 76),
                ],
              ),
              for (var index = 0; index < rows.length; index++)
                TableRow(
                  children: [
                    _itemCell('${index + 1}', width: 52),
                    _itemDetail(index),
                    for (final value in _itemValues(rows[index])) _itemCell(value),
                  ],
                ),
              TableRow(
                decoration: const BoxDecoration(color: Color(0xFFF6F5F2)),
                children: [
                  _itemCell('', width: 52, strong: true),
                  _itemCell('Total', width: 220, strong: true),
                  for (final value in totals) _itemCell(value, strong: true),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _itemHeaders = [
    'Sr.No.',
    'Item Details',
    'T Wt',
    'Gr Wt',
    'St Wt',
    'Nt Wt',
    'Fine %',
    'Wastage %',
    'F+W Wt',
    'Rate/Gm',
    'St Amt',
    'Dia Amt',
    'Qty',
    'Pieces',
    'Stn Pcs',
    'Dia Pcs',
    'Hallmark Amt',
    'GST',
    'T Item Amt',
    'Packing Wt',
    'Dia Wt',
    'MRP',
    'Box Name',
    'Branch',
    'Counter',
    'URD Amount',
    'Sold By',
    'Making Amount',
    'Discount/gm',
  ];

  List<String> _itemValues(InvoiceSku sku) {
    final totalWt = sku.totalWt > 0 ? sku.totalWt : sku.grossWt + sku.packingWeight;
    return [
      grams(totalWt),
      grams(sku.grossWt),
      grams(sku.stoneWt),
      grams(sku.netWt),
      _whole(sku.finePercent),
      _whole(sku.makingPercent),
      grams(sku.fineWastageWt),
      money(sku.metalRate),
      money(sku.stoneAmount),
      money(sku.diamondAmount),
      _whole(sku.qty),
      '${sku.pieces}',
      '${sku.stonePieces}',
      '${sku.diamondPieces}',
      money(sku.hallmarkAmount),
      money(sku.itemGSTAmount),
      money(sku.oldGoldPurchase ? sku.amount : sku.totalItemAmount),
      grams(sku.packingWeight),
      '${grams(sku.diamondWeight)} ct',
      money(sku.mrp),
      sku.boxName,
      _form.branchName,
      '',
      money(sku.oldGoldPurchase ? sku.amount : 0),
      sku.soldBy,
      money(sku.totalMakingAmount),
      money(sku.discountPerGm),
    ];
  }

  List<String> _itemTotals(List<InvoiceSku> rows) {
    double sum(double Function(InvoiceSku sku) pick) => rows.fold(0, (total, sku) => total + pick(sku));
    int count(int Function(InvoiceSku sku) pick) => rows.fold(0, (total, sku) => total + pick(sku));
    return [
      grams(sum((sku) => sku.totalWt > 0 ? sku.totalWt : sku.grossWt + sku.packingWeight)),
      grams(sum((sku) => sku.grossWt)),
      grams(sum((sku) => sku.stoneWt)),
      grams(sum((sku) => sku.netWt)),
      '',
      '',
      grams(sum((sku) => sku.fineWastageWt)),
      '',
      money(sum((sku) => sku.stoneAmount)),
      money(sum((sku) => sku.diamondAmount)),
      _whole(sum((sku) => sku.qty)),
      '${count((sku) => sku.pieces)}',
      '${count((sku) => sku.stonePieces)}',
      '${count((sku) => sku.diamondPieces)}',
      money(sum((sku) => sku.hallmarkAmount)),
      money(sum((sku) => sku.itemGSTAmount)),
      money(sum((sku) => sku.oldGoldPurchase ? sku.amount : sku.totalItemAmount)),
      grams(sum((sku) => sku.packingWeight)),
      grams(sum((sku) => sku.diamondWeight)),
      money(sum((sku) => sku.mrp)),
      '',
      '',
      '',
      money(sum((sku) => sku.oldGoldPurchase ? sku.amount : 0)),
      '',
      money(sum((sku) => sku.totalMakingAmount)),
      '',
    ];
  }

  Widget _itemDetail(int index) {
    final sku = _form.skus[index];
    final code = sku.itemCode.trim().isEmpty ? '--' : sku.itemCode.trim();
    final name = [sku.categoryName, sku.productName, sku.purityName].where((part) => part.trim().isNotEmpty).join(' - ');
    return SizedBox(
      width: 220,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          children: [
            const Icon(Icons.inventory_2_outlined, size: 16, color: InvoiceColors.muted),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                name.isEmpty ? code : '$code  $name',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: InvoiceColors.ink),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: AppHaptics.press(() => _editSku(index)),
              icon: const Icon(Icons.edit_outlined, size: 16),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: AppHaptics.press(() => setState(() {
                _form.skus.removeAt(index);
                _form.recalculate();
              })),
              icon: const Icon(Icons.delete_outline, size: 16),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemCell(String text, {bool header = false, bool strong = false, double width = 76}) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: header ? 11 : 12,
            fontWeight: header || strong ? FontWeight.w800 : FontWeight.w600,
            color: header ? InvoiceColors.muted : InvoiceColors.ink,
          ),
        ),
      ),
    );
  }

  String _whole(num value) => value == value.roundToDouble() ? '${value.round()}' : '$value';

  PageControl? _saveControl() {
    for (final control in invoiceControlsIn(_controls, 'button')) {
      if (control.key == 'save') return control;
    }
    return null;
  }

  double _stockRate(Map<String, dynamic> row) {
    final purityId = '${row['PurityId'] ?? ''}'.trim();
    if (purityId.isNotEmpty && purityId != '0') {
      final byId = _purityRates['id:$purityId'] ?? 0;
      if (byId > 0) return byId;
    }
    final purity = '${row['PurityName'] ?? row['Purity'] ?? ''}'.trim().toLowerCase();
    if (purity.isNotEmpty) {
      final byName = _purityRates[purity] ?? 0;
      if (byName > 0) return byName;
    }
    return 0;
  }

  void _rememberBranch() {
    final place = _places[_form.branchId];
    if (place == null) return;
    _form.branchName = place.name;
    _form.branchCountry = place.country;
    _form.branchState = place.state;
  }

  void _useBranchTax() {
    final place = _places[_form.branchId];
    final choice = invoiceTaxForBranch(
      rows: _taxes,
      country: place?.country ?? _form.branchCountry,
      branchId: _form.branchId,
    );
    if (choice == null) return;
    _form.taxName = choice.name;
    _form.taxPercent = choice.percent > 0 ? choice.percent : (choice.india ? 3 : _form.taxPercent);
    _form.applyIndianRules = choice.india;
    if ((place == null || place.country.isEmpty) && choice.country.isNotEmpty) {
      _form.branchCountry = choice.country;
    }
    for (final sku in _form.skus) {
      calculateSku(sku, isGstOnItem: _form.isGstOnItem, taxPercent: _form.gstCheckbox ? _form.taxPercent : 0);
    }
    _form.recalculate();
  }

  Future<void> _addCustomer() async {
    final created = await Navigator.of(context).push<CustomerRecord>(
      MaterialPageRoute(builder: (_) => const AddCustomerPage()),
    );
    if (created == null || !mounted) return;
    setState(() {
      _customers = _customers.add(created);
      _rememberCustomer(created.id);
      _customer.text = created.name;
      _form.customerName = created.name;
      _form.customerId = created.id;
      _form.mobile = created.mobile;
      _mobile.text = created.mobile;
      _customerSuggest = false;
    });
  }

  Future<void> _loadOffers() async {
    if (AppSession.clientCode.isEmpty || AppSession.token.isEmpty) return;
    try {
      final offers = await _api.offers(branchId: _form.branchId);
      if (!mounted) return;
      setState(() => _offers = offers);
    } catch (_) {}
  }

  List<Widget> _deals() {
    final deals = invoiceControlsIn(_controls, 'deal');
    if (deals.isEmpty) return [_offerSelect(null), _couponSelect(null)];
    return [
      for (final control in deals)
        if (control.key == 'Offer') _offerSelect(control) else if (control.key == 'Coupon') _couponSelect(control),
    ];
  }

  PageControl? get _addCustomerControl {
    for (final control in _controls) {
      if (control.key == 'addCustomer') return control;
    }
    return null;
  }

  bool get _showAddCustomer => _addCustomerControl != null || !_controls.any((control) => control.key == 'addCustomer');

  Widget _offerSelect(PageControl? control) {
    return InvoiceSelect<String>(
      label: control?.label ?? 'Offer',
      hint: control?.placeholder.isNotEmpty == true ? control!.placeholder : 'Select offer',
      value: _known(_offers, _form.offerName, const ['OfferName', 'Name', 'Offer']) ? _form.offerName : null,
      options: [
        for (final row in _offers)
          if (_choice(row, const ['OfferName', 'Name', 'Offer']).isNotEmpty)
            (value: _choice(row, const ['OfferName', 'Name', 'Offer']), label: _choice(row, const ['OfferName', 'Name', 'Offer'])),
      ],
      onChanged: control?.readOnly == true
          ? null
          : (value) => setState(() {
              _form.offerName = value ?? '';
              final offer = _rowFor(_offers, _form.offerName, const ['OfferName', 'Name', 'Offer']);
              _form.offerId = int.tryParse('${offer?['Id'] ?? offer?['OfferId'] ?? 0}') ?? 0;
              _applyDeal(offer);
            }),
    );
  }

  Widget _couponSelect(PageControl? control) {
    return InvoiceSelect<String>(
      label: control?.label ?? 'Coupon',
      hint: control?.placeholder.isNotEmpty == true ? control!.placeholder : 'Select coupon',
      value: _known(_coupons, _form.selectedCouponCode, const ['CouponCode', 'Code', 'CouponName', 'Name']) ? _form.selectedCouponCode : null,
      options: [
        for (final row in _coupons)
          if (_choice(row, const ['CouponCode', 'Code', 'CouponName', 'Name']).isNotEmpty)
            (
              value: _choice(row, const ['CouponCode', 'Code', 'CouponName', 'Name']),
              label: _choice(row, const ['CouponCode', 'Code', 'CouponName', 'Name']),
            ),
      ],
      onChanged: control?.readOnly == true
          ? null
          : (value) => setState(() {
              _form.selectedCouponCode = value ?? '';
              final coupon = _rowFor(_coupons, _form.selectedCouponCode, const ['CouponCode', 'Code', 'CouponName', 'Name']);
              _form.couponId = int.tryParse('${coupon?['Id'] ?? coupon?['CouponId'] ?? 0}') ?? 0;
              _applyDeal(coupon);
            }),
    );
  }

  bool _known(List<Map<String, dynamic>> rows, String selected, List<String> keys) {
    if (selected.isEmpty) return false;
    return _rowFor(rows, selected, keys) != null;
  }

  Map<String, dynamic>? _rowFor(List<Map<String, dynamic>> rows, String selected, List<String> keys) {
    for (final row in rows) {
      if (_choice(row, keys) == selected) return row;
    }
    return null;
  }

  String _choice(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final text = '${row[key] ?? ''}'.trim();
      if (text.isNotEmpty && text != 'null') return text;
    }
    return '';
  }

  void _applyDeal(Map<String, dynamic>? row) {
    if (row == null) {
      _form.recalculate();
      return;
    }
    final percent = _dealNumber(row, const ['DiscountPercent', 'OfferPercent', 'CouponPercent', 'Percent']);
    final amount = _dealNumber(row, const ['DiscountAmount', 'OfferAmount', 'CouponAmount', 'Amount']);
    if (percent != null) {
      _form.discountPercent = percent;
      _discount.text = percent == 0 ? '' : '$percent';
    }
    if (amount != null) _form.gstDiscout = amount;
    _form.recalculate();
  }

  double? _dealNumber(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      if (!row.containsKey(key) || row[key] == null) continue;
      return double.tryParse('${row[key]}'.trim()) ?? 0;
    }
    return null;
  }

  static const _fineKeys = ['FineGold', 'TotalFineGold', 'FineGoldWt'];
  static const _advanceKeys = ['AdvanceAmount', 'AdvanceAmt', 'TotalAdvanceAmount'];
  static const _balanceKeys = ['BalanceAmount', 'BalanceAmt'];

  bool get _showCustomerLedger {
    if (_form.customerId <= 0) return false;
    final row = _form.customerSource;
    return _customerHas(row, _fineKeys) || _customerHas(row, _advanceKeys) || _customerHas(row, _balanceKeys);
  }

  void _rememberCustomer(int id) {
    final row = _customerRows[id];
    if (row == null) return;
    _form.customerSource = Map<String, dynamic>.from(row);
    _form.customerPan = '${row['PanNo'] ?? ''}'.trim();
    _form.customerState = '${row['CurrAddState'] ?? row['PerAddState'] ?? ''}'.trim();
    _form.balanceamount = _customerNumber(row, _balanceKeys);
    _form.advanceamount = _customerNumber(row, _advanceKeys);
    _form.totalFineGold = _customerNumber(row, _fineKeys);
  }

  bool _customerHas(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      if (!row.containsKey(key) || row[key] == null) continue;
      final text = '${row[key]}'.trim();
      if (text.isNotEmpty && text != 'null') return true;
    }
    return false;
  }

  double _customerNumber(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      if (!row.containsKey(key) || row[key] == null) continue;
      final text = '${row[key]}'.trim().replaceAll(',', '');
      if (text.isEmpty || text == 'null') continue;
      return double.tryParse(text) ?? 0;
    }
    return 0;
  }

  Future<void> _loadCustomers() async {
    if (AppSession.clientCode.isEmpty) return;
    try {
      final customers = await _api.customers(branchId: _form.branchId);
      if (!mounted) return;
      setState(() {
        _customers = customers.index;
        _customerRows = customers.rows;
        if (_form.customerId > 0) _rememberCustomer(_form.customerId);
      });
    } catch (_) {}
  }

  void _applyHeader() {
    _form.customerName = _customer.text.trim();
    _form.mobile = _mobile.text.trim();
    _form.soldBy = _soldBy.text.trim();
    _form.quotationNo = _quotation.text.trim();
    _form.orderNo = _order.text.trim();
    _form.discountPercent = readNum(_discount.text);
    _form.manualRODiscountAmount = readNum(_ro.text);
    _form.courierCharge = readNum(_courier.text);
    _form.previousAdvanceUsed = readNum(_billAdvance.text);
    _form.recalculate();
  }

  Widget _summaryTotals() {
    final totals = _form.totals;
    final gstLabel = 'GST ${_whole(_form.taxPercent)}%';
    return Column(
      children: [
        _moneyPair('Fine Metal', grams(totals.totalFineMetal), 'Taxable Amount', money(totals.totalTaxableAmount)),
        _moneyPair('Paid Metal', grams(totals.totalPaidMetal), gstLabel, money(totals.totalGst)),
        _moneyPair('Balance Metal', grams(totals.totalBalanceMetal), 'TDS (0.1%)', money(totals.tds)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: InvoiceBox(
                label: 'Advance Amount',
                controller: _billAdvance,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(_syncMoney),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: InvoiceBox(label: 'Paid Amount', value: money(totals.totalPaidAmount), readOnly: true)),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('TDS (0.1%)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          value: _form.showTds,
          activeThumbColor: Colors.white,
          activeTrackColor: InvoiceColors.title,
          onChanged: (value) => setState(() {
            _form.showTds = value;
            _form.recalculate();
          }),
        ),
        _moneyPair('Total Amount', money(totals.totalBillAmount), 'Balance Amount', money(totals.totalBalanceAmount)),
      ],
    );
  }

  Widget _moneyPair(String leftLabel, String leftValue, String rightLabel, String rightValue) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: InvoiceBox(label: leftLabel, value: leftValue, readOnly: true)),
        const SizedBox(width: 8),
        Expanded(child: InvoiceBox(label: rightLabel, value: rightValue, readOnly: true)),
      ],
    );
  }

  bool _missing(PageControl control) {
    if (control.place == 'payment' || control.place == 'item') return false;
    switch (control.key) {
      case 'Branch':
        return _form.branchId <= 0;
      case 'customerName':
        return _customer.text.trim().isEmpty;
      case 'invoiceDate':
        return false;
      case 'Mobile':
        return _mobile.text.trim().isEmpty;
      case 'SoldBy':
        return _soldBy.text.trim().isEmpty;
      case 'GrossWt':
        return false;
      default:
        return invoiceControlText(_form, control.key).trim().isEmpty;
    }
  }

  void _syncMoney() {
    _form.discountPercent = readNum(_discount.text);
    _form.manualRODiscountAmount = readNum(_ro.text);
    _form.courierCharge = readNum(_courier.text);
    _form.previousAdvanceUsed = readNum(_billAdvance.text);
    _form.recalculate();
  }
}

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({
    required this.payment,
    required this.gst,
    required this.customerAdvance,
    required this.loyaltyPoints,
  });

  final InvoicePayment payment;
  final bool gst;
  final double customerAdvance;
  final double loyaltyPoints;

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  late String _mode;
  late String _status;
  final _amount = TextEditingController(text: '0');
  final _note = TextEditingController();
  final _purity = TextEditingController();
  final _fine = TextEditingController();
  final _rate = TextEditingController();
  final _urd = TextEditingController();
  final _credit = TextEditingController();
  final _bank = TextEditingController();
  final _commission = TextEditingController();
  final _points = TextEditingController();
  final _multiplier = TextEditingController();
  late DateTime _paidOn;

  @override
  void initState() {
    super.initState();
    _mode = widget.payment.mode;
    _status = widget.payment.status;
    _paidOn = widget.payment.paidOn ?? DateTime.now();
    _bank.text = widget.payment.bankName;
    _commission.text = widget.payment.cardCommission == 0 ? '' : '${widget.payment.cardCommission}';
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _purity.dispose();
    _fine.dispose();
    _rate.dispose();
    _urd.dispose();
    _credit.dispose();
    _bank.dispose();
    _commission.dispose();
    _points.dispose();
    _multiplier.dispose();
    super.dispose();
  }

  double get _finalAmount {
    final amount = readNum(_amount.text);
    return amount + amount * readNum(_commission.text) / 100;
  }

  List<String> get _modes {
    final modes = <String>[...invoiceCashModes];
    if (!widget.gst) modes.addAll(invoiceMetalModes);
    if (_status != 'paid') modes.addAll(invoiceReceiveOnlyModes);
    if (const {'LS000482', 'LS000093', 'LS000531'}.contains(AppSession.clientCode)) {
      modes.add('Square Payment');
    }
    return modes;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottom = media.viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, media.padding.top + 12, 16, bottom + 12),
      child: Align(
        alignment: Alignment.center,
        child: Material(
          color: Colors.white,
          elevation: 8,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 520, maxHeight: media.size.height - media.padding.top - bottom - 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Add payment', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: InvoiceColors.ink)),
                      ),
                      IconButton(onPressed: AppHaptics.press(() => Navigator.pop(context)), icon: const Icon(Icons.close)),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Column(
                      children: [
                        InvoiceSelect<String>(
                          label: 'Payment Mode',
                          required: true,
                          value: _modes.contains(_mode) ? _mode : null,
                          options: [for (final mode in _modes) (value: mode, label: mode)],
                          onChanged: (value) => setState(() {
                            _mode = value ?? 'Cash';
                            if (invoiceReceiveOnlyModes.contains(_mode)) _status = 'received';
                          }),
                        ),
                        ..._modeFields(),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: invoicePrimaryButton(),
                          onPressed: AppHaptics.press(_save),
                          icon: const Icon(Icons.add),
                          label: const Text('Add'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        style: IconButton.styleFrom(backgroundColor: const Color(0xFF1565C0), foregroundColor: Colors.white),
                        onPressed: AppHaptics.press(_reset),
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Reset',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _modeFields() {
    final metal = invoiceMetalModes.contains(_mode);
    switch (_mode) {
      case 'Cash':
        return [_amountBox('Amount'), _noteBox('Description')];
      case 'UPI':
      case 'RTGS':
      case 'Square Payment':
        return [_amountBox('Amount'), _noteBox('Description'), _dateBox(), _bankBox()];
      case 'Card':
        return [
          _amountBox('Amount'),
          _noteBox('Description'),
          _dateBox(),
          _bankBox(),
          InvoiceBox(
            label: 'Card Commission (%)',
            controller: _commission,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          InvoiceBox(label: 'Final Amount', value: money(_finalAmount), readOnly: true),
        ];
      case 'Cheque':
        return [_amountBox('Amount'), _noteBox('Ref No/ Desc'), _dateBox(), _bankBox()];
      case 'Advance Used':
        final used = readNum(_amount.text);
        return [
          InvoiceBox(label: 'Total Advance Amt', value: money(widget.customerAdvance), readOnly: true),
          _amountBox('Advance Amt Used'),
          InvoiceBox(label: 'Balance Advance Amt', value: money(widget.customerAdvance - used), readOnly: true),
        ];
      case 'Credit Note Used':
        return [
          InvoiceBox(label: 'Credit Note No', controller: _credit, hint: 'Select'),
          InvoiceBox(label: 'Credit Note Amt', value: money(0), readOnly: true),
          _amountBox('Credit Note Amt Used'),
        ];
      case 'Loyalty Points':
        final used = readNum(_points.text);
        return [
          InvoiceBox(label: 'Avl Loyalty Points', value: money(widget.loyaltyPoints), readOnly: true),
          InvoiceBox(
            label: 'Loyalty Point Used',
            controller: _points,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          InvoiceBox(
            label: 'Multiplier',
            controller: _multiplier,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          InvoiceBox(label: 'Amount', value: money(used * readNum(_multiplier.text)), readOnly: true),
          InvoiceBox(label: 'Balance', value: money(widget.loyaltyPoints - used), readOnly: true),
        ];
      case 'URD Adjust':
        const sources = ['Credit', 'Adjust in Bill/Order'];
        return [
          _amountBox('Amount'),
          InvoiceSelect<String>(
            label: 'Adjust from',
            value: sources.contains(_urd.text) ? _urd.text : null,
            options: [for (final source in sources) (value: source, label: source)],
            onChanged: (value) => setState(() => _urd.text = value ?? ''),
          ),
        ];
      case 'Gold Scheme':
        return [_amountBox('Amount'), _noteBox('Description')];
      default:
        if (!metal) return [_amountBox('Amount'), _noteBox('Description')];
        return [
          _amountBox('Amount'),
          _noteBox('Description'),
          InvoiceBox(label: 'Metal Purity', controller: _purity),
          InvoiceBox(label: 'Fine Paid', controller: _fine, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
          InvoiceBox(label: 'Rate / Gm', controller: _rate, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        ];
    }
  }

  Widget _amountBox(String label) {
    return InvoiceBox(
      label: label,
      required: true,
      controller: _amount,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _noteBox(String label) => InvoiceBox(label: label, controller: _note);

  Widget _bankBox() => InvoiceBox(label: 'Bank', controller: _bank);

  Widget _dateBox() {
    return InvoiceBox(
      label: 'Date',
      value: formatInvoiceDate(_paidOn),
      readOnly: true,
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: _paidOn,
          firstDate: DateTime(2020),
          lastDate: DateTime(2100),
        );
        if (picked != null) setState(() => _paidOn = picked);
      },
    );
  }

  void _reset() {
    setState(() {
      _amount.text = '0';
      _note.clear();
      _bank.clear();
      _commission.clear();
      _credit.clear();
      _points.clear();
      _multiplier.clear();
      _urd.clear();
      _purity.clear();
      _fine.clear();
      _rate.clear();
      _paidOn = DateTime.now();
    });
  }

  void _save() {
    final loyalty = _mode == 'Loyalty Points';
    final amount = loyalty ? readNum(_points.text) * readNum(_multiplier.text) : readNum(_amount.text);
    widget.payment
      ..mode = _mode
      ..status = _status
      ..amount = amount
      ..description = _note.text.trim()
      ..advanceFrom = _urd.text.trim()
      ..creditNoteNo = _credit.text.trim()
      ..metalPurity = _purity.text.trim()
      ..metalFinePaid = readNum(_fine.text)
      ..metalCashRatePerGram = readNum(_rate.text)
      ..metalCashTotalAmount = _mode == 'Card' ? _finalAmount : amount
      ..paidOn = _paidOn
      ..bankName = _bank.text.trim()
      ..cardCommission = _mode == 'Card' ? readNum(_commission.text) : 0
      ..loyaltyPointsUsed = loyalty ? readNum(_points.text) : 0
      ..paymentSource = 'Sale Bill';
    Navigator.pop(context, true);
  }
}
