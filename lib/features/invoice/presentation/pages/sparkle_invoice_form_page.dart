import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/session/app_session.dart';
import '../../../quotation/domain/entities/customer_record.dart';
import '../../data/invoice_api.dart';
import '../../data/invoice_mapper.dart';
import '../../data/invoice_layout.dart';
import '../../domain/invoice_calc.dart';
import '../../domain/invoice_form.dart';
import '../../domain/invoice_tax.dart';
import '../../invoice_lookup.dart';
import '../../invoice_models.dart';
import '../../../delivery/data/page_layout.dart';
import '../../../../core/theme/sheet_inset.dart';
import '../../../quotation/presentation/pages/add_customer_page.dart';
import '../invoice_fields.dart';
import 'sparkle_invoice_item_page.dart';

class SparkleInvoiceFormPage extends StatefulWidget {
  const SparkleInvoiceFormPage({super.key, this.invoiceId = 0});

  final int invoiceId;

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
  final _mobile = TextEditingController();
  final _soldBy = TextEditingController();
  final _quotation = TextEditingController();
  final _sheetKey = GlobalKey();
  var _sheetHidden = 0.0;
  var _sheetHeight = 0.0;
  var _sheetDrag = false;
  final _order = TextEditingController();
  var _loading = true;
  var _saving = false;
  var _customerSuggest = false;
  Timer? _stockTimer;
  var _stockToken = 0;
  List<Map<String, dynamic>> _stockHits = const [];
  String? _error;
  List<InvoiceBranch> _branches = const [];
  Map<int, InvoiceBranchPlace> _places = const {};
  List<Map<String, dynamic>> _taxes = const [];
  List<Map<String, dynamic>> _coupons = const [];
  List<Map<String, dynamic>> _offers = const [];
  CustomerIndex _customers = CustomerIndex(const []);
  Map<int, Map<String, dynamic>> _customerRows = {};
  List<PageControl> _controls = const [];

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
    _scan.dispose();
    _discount.dispose();
    _ro.dispose();
    _courier.dispose();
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
      } else if (AppSession.clientCode.isNotEmpty) {
        _form.invoiceNumber = await _api.lastNumber();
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
    _customer.text = _form.customerName;
    _mobile.text = _form.mobile;
    _soldBy.text = _form.soldBy;
    _quotation.text = _form.quotationNo;
    _order.text = _form.orderNo;
    _discount.text = _form.discountPercent == 0 ? '' : '${_form.discountPercent}';
    _ro.text = _form.manualRODiscountAmount == 0 ? '' : money(_form.manualRODiscountAmount);
    _courier.text = _form.courierCharge == 0 ? '' : money(_form.courierCharge);
    if (widget.invoiceId <= 0) _useBranchTax();
    _form.recalculate();
    setState(() => _loading = false);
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
      final rows = await _api.labelledStock(code);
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
      match ??= rows.isEmpty ? null : rows.first;
      if (match == null) {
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
    final sku = skuFromStock(row);
    calculateSku(sku, isGstOnItem: _form.isGstOnItem, taxPercent: _form.taxPercent);
    setState(() {
      _form.skus.add(sku);
      _form.recalculate();
      _scan.clear();
      _stockHits = const [];
    });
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
          taxPercent: _form.taxPercent,
          controls: invoiceControlsIn(_controls, 'item'),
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
          taxPercent: _form.taxPercent,
          controls: invoiceControlsIn(_controls, 'item'),
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() => _form.recalculate());
    }
  }

  Future<void> _addPayment() async {
    final payment = InvoicePayment();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SheetInset(child: _PaymentSheet(
        payment: payment,
        gst: _form.gstCheckbox,
        controls: invoiceControlsIn(_controls, 'payment'),
      )),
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
      await _api.save(_form);
      try {
        await _api.updateCustomerLedger(_form);
      } catch (_) {}
      if (!mounted) return;
      _toast(_form.id > 0 ? 'Invoice updated' : 'Invoice saved');
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(error is ServerException ? error.message : 'Invoice could not be saved');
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
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, field.text.trim().toUpperCase()),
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _sheetKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final safe = MediaQuery.paddingOf(context).bottom;
      final maxHide = (box.size.height - 56 - safe).clamp(0.0, double.infinity);
      if ((box.size.height - _sheetHeight).abs() < 0.5 && _sheetHidden <= maxHide) return;
      setState(() {
        _sheetHeight = box.size.height;
        if (_sheetHidden > maxHide) _sheetHidden = maxHide;
      });
    });
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      appBar: AppBar(
        backgroundColor: InvoiceColors.primary,
        foregroundColor: Colors.white,
        title: Text(
          widget.invoiceId > 0 ? 'Edit Invoice' : 'Create Invoice',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          if (_saveControl() != null)
            TextButton(
              onPressed: _saving ? null : _save,
              child: Text(
                _saving ? 'Saving' : _saveControl()!.label,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
              ),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final safe = MediaQuery.paddingOf(context).bottom;
          const peek = 56.0;
          final maxHide = (_sheetHeight - peek - safe).clamp(0.0, constraints.maxHeight);
          final visible = _sheetHeight <= 0 ? 220.0 : (_sheetHeight - _sheetHidden).clamp(peek, _sheetHeight);
          return Stack(
            children: [
              ListView(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + visible),
                children: _fields(),
              ),
              AnimatedPositioned(
                duration: _sheetDrag ? Duration.zero : const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                bottom: -_sheetHidden,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (details) {
                    setState(() {
                      _sheetDrag = true;
                      _sheetHidden = (_sheetHidden + details.delta.dy).clamp(0.0, maxHide);
                    });
                  },
                  onVerticalDragEnd: (details) {
                    final velocity = details.primaryVelocity ?? 0;
                    final collapse = velocity > 350 || (velocity > -350 && _sheetHidden > maxHide * 0.28);
                    setState(() {
                      _sheetDrag = false;
                      _sheetHidden = collapse ? maxHide : 0;
                    });
                  },
                  onVerticalDragCancel: () => setState(() => _sheetDrag = false),
                  child: Material(
                    key: _sheetKey,
                    color: Colors.white,
                    elevation: 12,
                    shadowColor: const Color(0x331B1714),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + safe),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 42,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: InvoiceColors.card,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          for (final control in _summaryBar())
                            _sumRow(control.label, invoiceControlText(_form, control.key)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _fields() {
    final lookup = invoiceControlsIn(_controls, 'lookup');
    final scan = lookup.where((control) => control.key == 'ItemCode').toList();
    final scanButton = lookup.where((control) => control.key == 'scan').toList();
    final manual = lookup.where((control) => control.key == 'manual').toList();
    final urd = lookup.where((control) => control.key == 'urd').toList();
    final listColumns = invoiceControlsIn(_controls, 'list');
    final payButton = invoiceControlsIn(_controls, 'payment').where((control) => control.key == 'addPayment').toList();
    return [
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(_error!, style: const TextStyle(color: InvoiceColors.danger)),
        ),
      for (final control in invoiceControlsIn(_controls, 'top'))
        if (control.key != 'addCustomer') _header(control),
      if (scan.isNotEmpty) ...[
        Row(
          children: [
            Expanded(
              child: _input(
                scan.first,
                controller: _scan,
                onChanged: _queueStock,
              ),
            ),
            if (scanButton.isNotEmpty) ...[
              const SizedBox(width: 8),
              FilledButton(style: invoicePrimaryButton(), onPressed: _scanItem, child: Text(scanButton.first.label)),
            ],
          ],
        ),
        if (_stockHits.isNotEmpty)
          Material(
            color: Colors.white,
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
                    onTap: () => _addStock(row),
                  ),
              ],
            ),
          ),
      ],
      if (manual.isNotEmpty || urd.isNotEmpty)
        Row(
          children: [
            if (manual.isNotEmpty)
              Expanded(child: OutlinedButton(style: invoiceOutlineButton(), onPressed: () => _addManual(), child: Text(manual.first.label))),
            if (manual.isNotEmpty && urd.isNotEmpty) const SizedBox(width: 8),
            if (urd.isNotEmpty)
              Expanded(child: OutlinedButton(style: invoiceOutlineButton(), onPressed: () => _addManual(urd: true), child: Text(urd.first.label))),
          ],
        ),
      const SizedBox(height: 4),
      const Text('Items', style: TextStyle(fontWeight: FontWeight.w800, color: InvoiceColors.title)),
      const Text('Tap an item to edit', style: TextStyle(fontSize: 11, color: InvoiceColors.hint)),
      const SizedBox(height: 8),
      _itemList(listColumns),
      ..._deals(),
      for (final control in invoiceControlsIn(_controls, 'paymentsummary'))
        if (!control.readOnly) _summaryInput(control),
      Row(
        children: [
          const Text('Payments', style: TextStyle(fontWeight: FontWeight.w800)),
          const Spacer(),
          if (payButton.isNotEmpty)
            TextButton(onPressed: _addPayment, child: Text(payButton.first.label)),
        ],
      ),
      if (_form.payments.isEmpty)
        const Text('No payments', style: TextStyle(color: InvoiceColors.hint))
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _form.payments.length; i++)
              InputChip(
                label: Text('${_form.payments[i].mode} ${money(_form.payments[i].amount)}'),
                onDeleted: () => setState(() {
                  _form.payments.removeAt(i);
                  _form.recalculate();
                }),
              ),
          ],
        ),
      if (_form.totals.totalBalanceAmount < 0 && invoiceControlsIn(_controls, 'balancesettle').isNotEmpty) ...[
        const SizedBox(height: 8),
        const Text('Balance Settle', style: TextStyle(fontWeight: FontWeight.w800)),
        for (final control in invoiceControlsIn(_controls, 'balancesettle')) _settle(control),
      ],
    ];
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
                },
        );
      case 'customerName':
        final matches = _customerSuggest ? _customers.search(_customer.text, limit: 8) : const <CustomerRecord>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: _input(
                    control,
                    controller: _customer,
                    onChanged: (value) {
                      _form.customerName = value;
                      _form.customerId = 0;
                      setState(() => _customerSuggest = value.trim().isNotEmpty);
                    },
                  ),
                ),
                if (_showAddCustomer)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 10),
                    child: IconButton.filled(
                      tooltip: _addCustomerControl?.label ?? 'Add customer',
                      style: IconButton.styleFrom(
                        backgroundColor: InvoiceColors.primary,
                        foregroundColor: Colors.white,
                        fixedSize: const Size(48, 48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: control.readOnly ? null : _addCustomer,
                      icon: const Icon(Icons.add),
                    ),
                  ),
              ],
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
                        onTap: () => setState(() {
                          _customer.text = customer.name;
                          _form.customerName = customer.name;
                          _form.customerId = customer.id;
                          _form.mobile = customer.mobile;
                          _mobile.text = customer.mobile;
                          _rememberCustomer(customer.id);
                          _customerSuggest = false;
                        }),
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

  Widget _input(PageControl control, {TextEditingController? controller, ValueChanged<String>? onChanged}) {
    final number = control.kind.contains('number');
    return InvoiceBox(
      label: control.label,
      required: invoiceFieldRequired(control),
      hint: control.placeholder,
      controller: controller,
      readOnly: control.readOnly,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      onChanged: onChanged,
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

  Widget _settle(PageControl control) {
    if (control.key == 'settleAdjust' || control.key == 'settleCredit') {
      final adjust = control.key == 'settleAdjust';
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(control.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        activeColor: InvoiceColors.title,
        value: adjust ? _form.settleAdjust : _form.settleCredit,
        onChanged: control.readOnly
            ? null
            : (value) => setState(() {
                if (adjust) {
                  _form.settleAdjust = value ?? false;
                } else {
                  _form.settleCredit = value ?? false;
                }
                _fillSettle();
              }),
      );
    }
    return InvoiceBox(label: control.label, value: invoiceControlText(_form, control.key), readOnly: true);
  }

  Widget _itemList(List<PageControl> columns) {
    if (_form.skus.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('No items', style: TextStyle(color: InvoiceColors.hint)),
      );
    }
    return Column(
      children: [
        for (var index = 0; index < _form.skus.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          _itemRow(index, columns),
        ],
      ],
    );
  }

  Widget _itemRow(int index, List<PageControl> columns) {
    final sku = _form.skus[index];
    final title = sku.itemCode.isEmpty ? (sku.oldGoldPurchase ? 'URD' : 'Unlabelled') : sku.itemCode;
    final details = [
      for (final column in columns)
        if (column.key != 'ItemCode' && column.key != 'TotalItemAmount' && column.key != 'Amount')
          (label: column.label, value: skuControlText(sku, column.key)),
    ];
    final amount = columns.any((column) => column.key == 'TotalItemAmount')
        ? skuControlText(sku, 'TotalItemAmount')
        : columns.any((column) => column.key == 'Amount')
            ? skuControlText(sku, 'Amount')
            : money(sku.oldGoldPurchase ? sku.amount : sku.totalItemAmount);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: InvoiceColors.card),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _editSku(index),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, color: InvoiceColors.title),
                    ),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          for (final detail in details)
                            Text(
                              '${detail.label}  ${detail.value}',
                              style: const TextStyle(fontSize: 12, color: InvoiceColors.muted),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(amount, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: InvoiceColors.title)),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  _form.skus.removeAt(index);
                  _form.recalculate();
                }),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<PageControl> _summaryBar() {
    final rows = invoiceControlsIn(_controls, 'paymentsummary').where((control) => control.readOnly).toList();
    return rows;
  }

  PageControl? _saveControl() {
    for (final control in invoiceControlsIn(_controls, 'button')) {
      if (control.key == 'save') return control;
    }
    return null;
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
      calculateSku(sku, isGstOnItem: _form.isGstOnItem, taxPercent: _form.taxPercent);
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

  void _rememberCustomer(int id) {
    final row = _customerRows[id];
    if (row == null) return;
    _form.customerSource = Map<String, dynamic>.from(row);
    _form.customerPan = '${row['PanNo'] ?? ''}'.trim();
    _form.customerState = '${row['CurrAddState'] ?? row['PerAddState'] ?? ''}'.trim();
    _form.balanceamount = double.tryParse('${row['BalanceAmount'] ?? ''}'.trim()) ?? 0;
    _form.advanceamount = double.tryParse('${row['AdvanceAmount'] ?? ''}'.trim()) ?? 0;
    _form.totalFineGold = double.tryParse('${row['FineGold'] ?? ''}'.trim()) ?? 0;
  }

  Future<void> _loadCustomers() async {
    if (AppSession.clientCode.isEmpty) return;
    try {
      final customers = await _api.customers(branchId: _form.branchId);
      if (!mounted) return;
      setState(() {
        _customers = customers.index;
        _customerRows = customers.rows;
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
    _form.recalculate();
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

  void _fillSettle() {
    final due = _form.totals.totalBalanceAmount.abs();
    if (_form.settleAdjust && !_form.settleCredit) {
      _form.adjustInBillOrderBalanceAmount = due;
      _form.creditBalanceAmount = 0;
    } else if (_form.settleCredit && !_form.settleAdjust) {
      _form.creditBalanceAmount = due;
      _form.adjustInBillOrderBalanceAmount = 0;
    } else if (!_form.settleAdjust && !_form.settleCredit) {
      _form.adjustInBillOrderBalanceAmount = 0;
      _form.creditBalanceAmount = 0;
    }
  }

  void _syncMoney() {
    _form.discountPercent = readNum(_discount.text);
    _form.manualRODiscountAmount = readNum(_ro.text);
    _form.courierCharge = readNum(_courier.text);
    _form.recalculate();
  }

  Widget _sumRow(String label, String value) {
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: InvoiceColors.muted))),
        Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
      ],
    );
  }
}

class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({required this.payment, required this.gst, required this.controls});

  final InvoicePayment payment;
  final bool gst;
  final List<PageControl> controls;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  late String _mode;
  late String _status;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _purity = TextEditingController();
  final _fine = TextEditingController();
  final _rate = TextEditingController();
  final _urd = TextEditingController();
  final _credit = TextEditingController();

  @override
  void initState() {
    super.initState();
    _mode = widget.payment.mode;
    _status = widget.payment.status;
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
    super.dispose();
  }

  List<String> get _modes {
    final source = [...invoiceCashModes, ...invoiceMetalModes, ...invoiceReceiveOnlyModes];
    if (!widget.gst) return source;
    return [for (final mode in source) if (!invoiceMetalModes.contains(mode)) mode];
  }

  PageControl? _control(String key) {
    for (final control in widget.controls) {
      if (control.key == key) return control;
    }
    return null;
  }

  bool _show(String key) => widget.controls.isEmpty || _control(key) != null;

  String _label(String key, String fallback) => _control(key)?.label ?? fallback;

  @override
  Widget build(BuildContext context) {
    final metal = invoiceMetalModes.contains(_mode);
    const statuses = ['received', 'paid'];
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_show('mode'))
              InvoiceSelect<String>(
                label: _label('mode', 'Payment mode'),
                required: true,
                value: _modes.contains(_mode) ? _mode : null,
                options: [for (final mode in _modes) (value: mode, label: mode)],
                onChanged: (value) => setState(() {
                  _mode = value ?? 'Cash';
                  if (invoiceReceiveOnlyModes.contains(_mode)) _status = 'received';
                }),
              ),
            if (_show('status'))
              InvoiceSelect<String>(
                label: _label('status', 'status'),
                value: statuses.contains(_status) ? _status : null,
                options: [for (final status in statuses) (value: status, label: status)],
                onChanged: invoiceReceiveOnlyModes.contains(_mode) ? null : (value) => setState(() => _status = value ?? 'received'),
              ),
            if (_show('amount'))
              InvoiceBox(
                label: _label('amount', 'amount'),
                required: true,
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
            if (_show('description')) InvoiceBox(label: _label('description', 'description'), controller: _note),
            if (_mode == 'URD Adjust' && _show('advanceFrom'))
              InvoiceBox(label: _label('advanceFrom', 'URD bill'), controller: _urd),
            if (_mode == 'Credit Note Used' && _show('creditNoteNo'))
              InvoiceBox(label: _label('creditNoteNo', 'Credit Note'), controller: _credit),
            if (metal && _show('MetalPurity')) InvoiceBox(label: _label('MetalPurity', 'MetalPurity'), controller: _purity),
            if (metal && _show('MetalFinePaid'))
              InvoiceBox(label: _label('MetalFinePaid', 'MetalFinePaid'), controller: _fine, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            if (metal && _show('MetalCashRatePerGram'))
              InvoiceBox(label: _label('MetalCashRatePerGram', 'Rate / Gm'), controller: _rate, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: invoicePrimaryButton(),
                onPressed: () {
                  widget.payment
                    ..mode = _mode
                    ..status = _status
                    ..amount = readNum(_amount.text)
                    ..description = _note.text.trim()
                    ..advanceFrom = _urd.text.trim()
                    ..creditNoteNo = _credit.text.trim()
                    ..metalPurity = _purity.text.trim()
                    ..metalFinePaid = readNum(_fine.text)
                    ..metalCashRatePerGram = readNum(_rate.text)
                    ..paymentSource = 'Sale Bill';
                  Navigator.pop(context, true);
                },
                child: const Text('Add'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
