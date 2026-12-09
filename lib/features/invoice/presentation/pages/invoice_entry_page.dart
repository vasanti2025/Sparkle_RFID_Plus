import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../quotation/domain/entities/customer_record.dart';
import '../../invoice_lookup.dart';
import '../../invoice_models.dart';
import '../invoice_fields.dart';
import 'invoice_browse_pages.dart';
import 'invoice_customer_page.dart';
import '../../../../core/theme/app_haptics.dart';

class InvoiceEntryPage extends StatefulWidget {
  const InvoiceEntryPage({super.key});

  @override
  State<InvoiceEntryPage> createState() => _InvoiceEntryPageState();
}

class _InvoiceEntryPageState extends State<InvoiceEntryPage> {
  final _customerName = TextEditingController();
  final _mobile = TextEditingController();
  final _fineGold = TextEditingController();
  final _advance = TextEditingController();
  final _roDiscount = TextEditingController();
  final _discountPct = TextEditingController();
  final _courier = TextEditingController();
  final _payAmount = TextEditingController();
  final _payGold = TextEditingController();
  final _paySilver = TextEditingController();
  final _payPlatinum = TextEditingController();
  final _payNote = TextEditingController();
  final _paymentSearch = TextEditingController();

  final List<_Line> _lines = [];
  final List<_Payment> _payments = [];
  List<InvoiceBranch> _branches = const [(id: 1, name: 'B1-Noida')];
  CustomerIndex _customers = CustomerIndex(const []);
  int? _branchId = 1;
  late DateTime _date;
  late String _invoiceNo;
  String? _payMode;
  String _coupon = '';
  var _gst = true;
  var _receivedTab = false;
  var _adjust = false;
  var _credit = false;
  var _mute = false;
  var _showCustomers = false;

  static final _decimal = FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'));

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _date = DateTime(today.year, today.month, today.day);
    _invoiceNo = nextInvoiceNo(_date);
    _addLine(listen: true);
    for (final controller in [_advance, _roDiscount, _discountPct, _courier]) {
      controller.addListener(_retotal);
    }
    _loadLookups();
  }

  @override
  void dispose() {
    for (final controller in [
      _customerName,
      _mobile,
      _fineGold,
      _advance,
      _roDiscount,
      _discountPct,
      _courier,
      _payAmount,
      _payGold,
      _paySilver,
      _payPlatinum,
      _payNote,
      _paymentSearch,
    ]) {
      controller.removeListener(_retotal);
      controller.dispose();
    }
    for (final line in _lines) {
      line.silence(_retotal);
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _loadLookups() async {
    final branches = await loadInvoiceBranches();
    final customers = await loadInvoiceCustomers();
    if (!mounted) return;
    setState(() {
      _branches = branches;
      _branchId = preferredBranchId(branches);
      _customers = customers;
    });
  }

  void _retotal() {
    if (_mute || !mounted) return;
    setState(() {});
  }

  void _addLine({bool listen = false}) {
    final line = _Line(branch: _branchName);
    if (listen) line.listen(_retotal);
    _lines.add(line);
  }

  void _removeLine(int index) {
    final line = _lines.removeAt(index);
    line.silence(_retotal);
    line.dispose();
    setState(() {});
  }

  String get _branchName {
    for (final branch in _branches) {
      if (branch.id == _branchId) return branch.name;
    }
    return '';
  }

  double _lineAmount(_Line line) {
    final qty = line.number('qty');
    return line.number('mrp') * qty +
        line.number('making') +
        line.number('hallmark') +
        line.number('diaAmt') +
        line.number('stAmt') +
        line.number('gst') -
        line.number('discount');
  }

  double get _taxable => _lines.fold(0, (sum, line) => sum + _lineAmount(line));
  double get _gstAmount => _gst ? _taxable * 0.03 : 0;
  double get _percentOff => _taxable * readNum(_discountPct.text) / 100;
  double get _total =>
      _taxable +
      _gstAmount +
      readNum(_courier.text) -
      readNum(_roDiscount.text) -
      _percentOff;
  double get _paid => _payments.fold(0, (sum, payment) => sum + payment.amount);
  double get _balance => _total - _paid - readNum(_advance.text);
  double get _fine => _lines.fold(
    0,
    (sum, line) => sum + line.number('grWt') * line.number('fine') / 100,
  );
  double get _paidMetal =>
      _payments.fold(0, (sum, payment) => sum + payment.gold);
  double get _savedOffer => _coupon == 'URD Offer' ? _gstAmount : 0;

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() => _date = DateTime(picked.year, picked.month, picked.day));
  }

  Future<void> _addCustomer() async {
    final created = await Navigator.of(context).push<InvoiceCustomer>(
      MaterialPageRoute(builder: (_) => const InvoiceCustomerPage()),
    );
    if (!mounted || created == null) return;
    setState(() {
      _customerName.text = created.name;
      _mobile.text = created.mobile;
      _showCustomers = false;
    });
  }

  void _addPayment() {
    if (_payMode == null) {
      _toast('Select a payment mode');
      return;
    }
    final amount = readNum(_payAmount.text);
    final gold = readNum(_payGold.text);
    final silver = readNum(_paySilver.text);
    final platinum = readNum(_payPlatinum.text);
    if (amount <= 0 && gold <= 0 && silver <= 0 && platinum <= 0) {
      _toast('Enter an amount or metal weight');
      return;
    }
    setState(() {
      _payments.add(
        _Payment(
          code: '${_payments.length + 1}',
          mode: _payMode!,
          amount: amount,
          gold: gold,
          silver: silver,
          platinum: platinum,
          description: _payNote.text.trim(),
          received: _receivedTab,
        ),
      );
      _payAmount.clear();
      _payGold.clear();
      _paySilver.clear();
      _payPlatinum.clear();
      _payNote.clear();
    });
  }

  void _settle() {
    if (_balance <= 0.009) {
      _toast('Balance is already settled');
      return;
    }
    setState(() {
      _payments.add(
        _Payment(
          code: '${_payments.length + 1}',
          mode: _payMode ?? 'Cash',
          amount: _balance,
          gold: 0,
          silver: 0,
          platinum: 0,
          description: 'Balance settle',
          received: _receivedTab,
        ),
      );
    });
  }

  void _save() {
    final customer = _customerName.text.trim();
    if (customer.isEmpty) {
      _toast('Enter a customer name');
      return;
    }
    final namedItems = _lines
        .where((line) => line.details.text.trim().isNotEmpty)
        .length;
    InvoiceMemory.add(
      SavedInvoice(
        number: _invoiceNo,
        customer: customer,
        mobile: _mobile.text.trim(),
        branch: _branchName,
        dateLabel: formatInvoiceDate(_date),
        total: _total,
        paid: _paid,
        balance: _balance,
        fine: _fine,
        items: namedItems == 0 ? _lines.length : namedItems,
        adjustInBill: _adjust,
        credit: _credit,
      ),
    );
    _toast('Invoice $_invoiceNo saved');
    _reset(newNumber: true);
  }

  void _reset({bool newNumber = false}) {
    _mute = true;
    for (final line in _lines) {
      line.silence(_retotal);
      line.dispose();
    }
    _lines.clear();
    _payments.clear();
    _customerName.clear();
    _mobile.clear();
    _fineGold.clear();
    _advance.clear();
    _roDiscount.clear();
    _discountPct.clear();
    _courier.clear();
    _payAmount.clear();
    _payGold.clear();
    _paySilver.clear();
    _payPlatinum.clear();
    _payNote.clear();
    _paymentSearch.clear();
    _addLine(listen: true);
    _mute = false;
    setState(() {
      _gst = true;
      _adjust = false;
      _credit = false;
      _receivedTab = false;
      _payMode = null;
      _coupon = '';
      _showCustomers = false;
      if (newNumber) _invoiceNo = nextInvoiceNo(_date);
    });
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: InvoiceColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.white,
        title: const Text(
          'ADD INVOICE ENTRY',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: InvoiceColors.line),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
        children: [
          _orderDetails(width),
          const SizedBox(height: 12),
          _items(),
          const SizedBox(height: 12),
          _summary(width),
        ],
      ),
      bottomNavigationBar: _actions(),
    );
  }

  Widget _orderDetails(double width) {
    final pair = width < 360 ? 1 : 2;
    return InvoiceSection(
      icon: Icons.receipt_outlined,
      title: 'Order Details',
      subtitle: 'Select customer, products, date and customer information',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: 'Invoice No.  ',
              style: const TextStyle(
                color: InvoiceColors.muted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              children: [
                TextSpan(
                  text: _invoiceNo,
                  style: const TextStyle(
                    color: InvoiceColors.ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          invoiceGrid(context, [
            InvoiceSelect<int>(
              label: 'Branch',
              required: true,
              value: _branchId,
              options: [
                for (final branch in _branches)
                  (value: branch.id, label: branch.name),
              ],
              onChanged: (value) => setState(() => _branchId = value),
            ),
            InvoiceBox(
              label: 'Date',
              value: formatInvoiceDate(_date),
              onTap: _pickDate,
              suffix: const Icon(
                Icons.calendar_today,
                size: 16,
                color: InvoiceColors.muted,
              ),
            ),
          ], columns: pair),
          const SizedBox(height: 10),
          InvoiceBox(
            label: 'Customer Name',
            controller: _customerName,
            hint: 'Search or enter customer name',
            textCapitalization: TextCapitalization.words,
            suffix: const Icon(
              Icons.search,
              size: 18,
              color: InvoiceColors.muted,
            ),
            onChanged: (value) =>
                setState(() => _showCustomers = value.trim().isNotEmpty),
          ),
          if (_showCustomers) _customerMatches(),
          const SizedBox(height: 10),
          invoiceGrid(context, [
            InvoiceBox(
              label: 'Mobile',
              controller: _mobile,
              hint: 'Mobile',
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(15),
              ],
            ),
            InvoiceBox(
              label: 'Fine Gold',
              controller: _fineGold,
              hint: 'Fine Gold',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_decimal],
            ),
            InvoiceBox(
              label: 'Advance Amount',
              controller: _advance,
              hint: 'Advance Amount',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_decimal],
            ),
            InvoiceBox(label: 'Balance Amount', value: money(_balance)),
          ], columns: width >= 720 ? 4 : pair),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 180),
              child: OutlinedButton.icon(
                onPressed: AppHaptics.press(_addCustomer),
                style: invoiceOutlineButton(),
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: const Text('Add Customer'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _customerMatches() {
    final matches = _customers.search(_customerName.text, limit: 6);
    if (matches.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: const BorderSide(color: InvoiceColors.line),
        ),
        child: Column(
          children: [
            for (final customer in matches)
              ListTile(
                dense: true,
                title: Text(
                  customer.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  customer.mobile.isEmpty ? 'No mobile' : customer.mobile,
                ),
                onTap: AppHaptics.press(() {
                  _customerName.text = customer.name;
                  if (customer.mobile.isNotEmpty) {
                    _mobile.text = customer.mobile;
                  }
                  setState(() => _showCustomers = false);
                }),
              ),
          ],
        ),
      ),
    );
  }

  Widget _items() {
    final screen = MediaQuery.sizeOf(context).width;
    final cardWidth = (screen * 0.78).clamp(260.0, 420.0);
    final count = _lines.isEmpty ? 1 : _lines.length + 1;
    return InvoiceSection(
      icon: Icons.inventory_2_outlined,
      title: 'Items',
      subtitle: 'Swipe sideways for the next item',
      trailing: TextButton.icon(
        onPressed: AppHaptics.press(() => setState(() => _addLine(listen: true))),
        icon: const Icon(Icons.add, size: 16),
        label: const Text('Add'),
        style: TextButton.styleFrom(foregroundColor: AppColors.goldText),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 360,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: count,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                if (_lines.isEmpty || index == _lines.length) {
                  return _addItemCard(cardWidth);
                }
                return SizedBox(width: cardWidth, child: _lineCard(index));
              },
            ),
          ),
          const SizedBox(height: 10),
          _itemsTotalBar(),
        ],
      ),
    );
  }

  Widget _lineCard(int index) {
    final line = _lines[index];
    final title = line.details.text.trim().isEmpty
        ? 'Item ${index + 1}'
        : line.details.text.trim();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.goldText,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  onPressed: AppHaptics.press(() => _clearOrRemove(index)),
                  icon: const Icon(
                    Icons.close,
                    size: 18,
                    color: InvoiceColors.muted,
                  ),
                ),
              ],
            ),
            const Text(
              'Item Details',
              style: TextStyle(
                fontSize: 10,
                color: InvoiceColors.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
            _sheetField(
              controller: line.details,
              hint: 'Item or Product Code / RFID',
              align: TextAlign.left,
            ),
            const SizedBox(height: 6),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  children: [
                    for (final field in _metricFields)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 96,
                              child: Text(
                                field.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: InvoiceColors.muted,
                                ),
                              ),
                            ),
                            Expanded(
                              child: _sheetField(
                                controller: line.values[field.key],
                                numeric: !field.text,
                                digits: field.digits,
                                align: TextAlign.right,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Text(
                  'Total',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.goldText,
                  ),
                ),
                const Spacer(),
                Text(
                  '₹ ${money(_lineAmount(line))}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.goldText,
                  ),
                ),
              ],
            ),
            const Text(
              'Swipe for next',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: AppColors.goldText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addItemCard(double width) {
    return SizedBox(
      width: width,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE5E7EB)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: AppHaptics.press(() => setState(() => _addLine(listen: true))),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.add_circle_outline,
                color: AppColors.goldText,
                size: 28,
              ),
              SizedBox(height: 6),
              Text(
                'Add item',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.goldText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemsTotalBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.goldText.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.goldText.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          const Text(
            'TOTAL AMT',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppColors.goldText,
            ),
          ),
          const Spacer(),
          Text(
            '₹ ${money(_taxable)}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.goldText,
            ),
          ),
        ],
      ),
    );
  }

  void _clearOrRemove(int index) {
    if (_lines.length == 1) {
      _mute = true;
      _lines.first.details.clear();
      for (final controller in _lines.first.values.values) {
        controller.clear();
      }
      if (_branchName.isNotEmpty) {
        _lines.first.values['branch']!.text = _branchName;
      }
      _mute = false;
      setState(() {});
      return;
    }
    _removeLine(index);
  }

  Widget _sheetField({
    TextEditingController? controller,
    String hint = '',
    bool numeric = false,
    bool digits = false,
    TextAlign align = TextAlign.center,
  }) {
    return TextField(
      controller: controller,
      textAlign: align,
      keyboardType: numeric
          ? TextInputType.numberWithOptions(decimal: !digits)
          : TextInputType.text,
      textCapitalization: numeric
          ? TextCapitalization.none
          : TextCapitalization.words,
      inputFormatters: numeric
          ? [digits ? FilteringTextInputFormatter.digitsOnly : _decimal]
          : null,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: InvoiceColors.ink,
      ),
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: const TextStyle(
          fontSize: 11,
          color: InvoiceColors.hint,
          fontWeight: FontWeight.w400,
        ),
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  Widget _summary(double width) {
    final stacked = width < 900;
    final panels = [_paymentsPanel(), _finePanel(), _billPanel()];
    return InvoiceSection(
      icon: Icons.account_balance_wallet_outlined,
      title: 'Amount Summary',
      subtitle: 'Payments, taxes, settlement and bill totals',
      child: Column(
        children: [
          if (stacked)
            for (var i = 0; i < panels.length; i++) ...[
              panels[i],
              if (i != panels.length - 1) const SizedBox(height: 12),
            ]
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < panels.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: panels[i]),
                ],
              ],
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: AppHaptics.press(_settle),
              style: invoiceOutlineButton(),
              child: const Text(
                'BALANCE SETTLE',
                style: TextStyle(letterSpacing: 0.5, fontSize: 12),
              ),
            ),
          ),
          const SizedBox(height: 4),
          if (width >= 640)
            Row(
              children: [
                Expanded(
                  child: _check(
                    'Adjust in Bill Order',
                    _adjust,
                    (value) => _adjust = value,
                  ),
                ),
                Expanded(
                  child: _check('Credit', _credit, (value) => _credit = value),
                ),
              ],
            )
          else ...[
            _check('Adjust in Bill Order', _adjust, (value) => _adjust = value),
            _check('Credit', _credit, (value) => _credit = value),
          ],
        ],
      ),
    );
  }

  Widget _paymentsPanel() {
    final query = _paymentSearch.text.trim().toLowerCase();
    final visible = [
      for (final payment in _payments)
        if (query.isEmpty ||
            payment.mode.toLowerCase().contains(query) ||
            payment.description.toLowerCase().contains(query) ||
            payment.code.contains(query))
          payment,
    ];
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: InvoiceColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: InvoiceColors.paid,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                _payTab('Paid', !_receivedTab),
                _payTab('Received', _receivedTab),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _paymentSearch,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 13),
            decoration: invoiceDecoration(hint: 'Select customer...'),
          ),
          const SizedBox(height: 8),
          InvoiceSelect<String>(
            label: 'Payment Mode',
            value: _payMode,
            hint: 'Select',
            options: [for (final mode in _payModes) (value: mode, label: mode)],
            onChanged: (value) => setState(() => _payMode = value),
          ),
          const SizedBox(height: 8),
          invoiceGrid(context, [
            InvoiceBox(
              label: 'Amount',
              controller: _payAmount,
              hint: '0',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_decimal],
            ),
            InvoiceBox(
              label: 'Description',
              controller: _payNote,
              hint: 'Description',
            ),
          ], columns: 1),
          const SizedBox(height: 8),
          invoiceGrid(context, [
            InvoiceBox(
              label: 'Gold',
              controller: _payGold,
              hint: '0.000',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_decimal],
            ),
            InvoiceBox(
              label: 'Silver',
              controller: _paySilver,
              hint: '0.000',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_decimal],
            ),
            InvoiceBox(
              label: 'Platinum',
              controller: _payPlatinum,
              hint: '0.000',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_decimal],
            ),
          ], columns: 3),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: AppHaptics.press(_addPayment),
              style: invoicePrimaryButton(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add payment'),
            ),
          ),
          const SizedBox(height: 8),
          if (visible.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: InvoiceColors.line),
              ),
              child: const Text(
                'No payments added',
                style: TextStyle(color: InvoiceColors.hint, fontSize: 12),
              ),
            )
          else
            for (final payment in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _paymentTile(payment),
              ),
        ],
      ),
    );
  }

  Widget _payTab(String label, bool selected) {
    return Expanded(
      child: InkWell(
        onTap: AppHaptics.press(() => setState(() => _receivedTab = label == 'Received')),
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _paymentTile(_Payment payment) {
    final metals = [
      if (payment.gold > 0) 'Gold ${grams(payment.gold)}',
      if (payment.silver > 0) 'Silver ${grams(payment.silver)}',
      if (payment.platinum > 0) 'Platinum ${grams(payment.platinum)}',
      if (payment.description.isNotEmpty) payment.description,
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: InvoiceColors.soft,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: InvoiceColors.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${payment.code}  ${payment.mode}  ${money(payment.amount)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  '${payment.received ? 'Received' : 'Paid'}${metals.isEmpty ? '' : ' · $metals'}',
                  style: const TextStyle(
                    color: InvoiceColors.muted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: AppHaptics.press(() => setState(() => _payments.remove(payment))),
            icon: const Icon(Icons.close, size: 18),
            color: InvoiceColors.danger,
          ),
        ],
      ),
    );
  }

  Widget _finePanel() {
    return _panel(
      title: 'Fine Metal',
      children: [
        InvoiceBox(label: 'Paid Metal', value: grams(_paidMetal)),
        const SizedBox(height: 8),
        InvoiceBox(label: 'Balance Metal', value: grams(_fine - _paidMetal)),
      ],
    );
  }

  Widget _billPanel() {
    return _panel(
      title: 'Bill',
      children: [
        InvoiceBox(label: 'Taxable Amount', value: money(_taxable)),
        const SizedBox(height: 4),
        _check('GST 3%', _gst, (value) => _gst = value),
        InvoiceBox(label: 'Total (3%)', value: money(_gstAmount)),
        const SizedBox(height: 8),
        invoiceGrid(context, [
          InvoiceBox(
            label: 'R.O. Discount',
            controller: _roDiscount,
            hint: '0.00',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimal],
          ),
          InvoiceBox(
            label: 'Discount %',
            controller: _discountPct,
            hint: '%',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimal],
          ),
        ], columns: 2),
        const SizedBox(height: 8),
        InvoiceBox(label: 'Discount amt', value: money(_percentOff)),
        const SizedBox(height: 8),
        InvoiceBox(
          label: 'Advance Amount',
          value: money(readNum(_advance.text)),
        ),
        const SizedBox(height: 8),
        InvoiceBox(
          label: 'Courier Charge',
          controller: _courier,
          hint: '0.00',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [_decimal],
        ),
        const SizedBox(height: 8),
        InvoiceSelect<String>(
          label: 'Coupon Apply',
          value: _coupon.isEmpty ? null : _coupon,
          hint: 'Select Coupon',
          options: const [
            (value: 'URD Offer', label: 'URD Offer'),
            (value: 'Festival Offer', label: 'Festival Offer'),
          ],
          onChanged: (value) => setState(() => _coupon = value ?? ''),
        ),
        const SizedBox(height: 8),
        invoiceGrid(context, [
          InvoiceBox(label: 'URD Offer', value: money(_savedOffer)),
          InvoiceBox(label: 'Saved GST/Offer', value: money(_savedOffer)),
        ], columns: 2),
        const SizedBox(height: 8),
        InvoiceBox(label: 'Paid Amount', value: money(_paid)),
        const SizedBox(height: 8),
        InvoiceBox(label: 'Total Amount', value: money(_total)),
        const SizedBox(height: 8),
        InvoiceBox(label: 'Balance Amount', value: money(_balance)),
      ],
    );
  }

  Widget _panel({required String title, required List<Widget> children}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: InvoiceColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: InvoiceColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _check(String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      children: [
        Checkbox(
          value: value,
          activeColor: InvoiceColors.primary,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: (next) => setState(() => onChanged(next ?? false)),
        ),
        Expanded(
          child: GestureDetector(
            onTap: AppHaptics.press(() => setState(() => onChanged(!value))),
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
  }

  Widget _actions() {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    return Material(
      color: Colors.white,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: AppHaptics.press(_save),
                      style: invoicePrimaryButton(),
                      icon: const Icon(Icons.check, size: 16),
                      label: const Text('Save'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: AppHaptics.press(() => _reset()),
                      style: invoiceOutlineButton(),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Reset'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: AppHaptics.press(() => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const InvoiceListPage(),
                        ),
                      )),
                      style: invoiceOutlineButton(),
                      icon: const Icon(Icons.list_alt, size: 16),
                      label: const Text(
                        'Invoice List',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: AppHaptics.press(() => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const InvoiceDashboardPage(),
                        ),
                      )),
                      style: invoiceOutlineButton(),
                      icon: const Icon(Icons.dashboard_outlined, size: 16),
                      label: const Text(
                        'Dashboard',
                        overflow: TextOverflow.ellipsis,
                      ),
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
}

class _Line {
  _Line({String branch = ''}) {
    for (final field in _metricFields) {
      values[field.key] = TextEditingController();
    }
    if (branch.isNotEmpty) values['branch']!.text = branch;
  }

  final details = TextEditingController();
  final values = <String, TextEditingController>{};

  double number(String key) => readNum(values[key]?.text ?? '');

  void listen(VoidCallback onChange) {
    details.addListener(onChange);
    for (final controller in values.values) {
      controller.addListener(onChange);
    }
  }

  void silence(VoidCallback onChange) {
    details.removeListener(onChange);
    for (final controller in values.values) {
      controller.removeListener(onChange);
    }
  }

  void dispose() {
    details.dispose();
    for (final controller in values.values) {
      controller.dispose();
    }
  }
}

class _Metric {
  const _Metric(this.key, this.label, {this.digits = false, this.text = false});

  final String key;
  final String label;
  final bool digits;
  final bool text;
}

const _metricFields = <_Metric>[
  _Metric('tWt', 'T Wt'),
  _Metric('grWt', 'Gr Wt'),
  _Metric('stWt', 'St Wt'),
  _Metric('fine', 'Fine %'),
  _Metric('wastage', 'Wastage %'),
  _Metric('fwWt', 'F+W Wt'),
  _Metric('rate', 'Rate/Gm'),
  _Metric('stAmt', 'St Amt'),
  _Metric('diaAmt', 'Dia Amt'),
  _Metric('qty', 'Qty', digits: true),
  _Metric('pieces', 'Pieces', digits: true),
  _Metric('stnPcs', 'Stn Pcs', digits: true),
  _Metric('diaPcs', 'Dia Pcs', digits: true),
  _Metric('hallmark', 'Hallmark Amt'),
  _Metric('gst', 'GST'),
  _Metric('tItem', 'T Item Amt'),
  _Metric('packingWt', 'Packing Wt'),
  _Metric('diaWt', 'Dia Wt'),
  _Metric('mrp', 'MRP'),
  _Metric('box', 'Box Name', text: true),
  _Metric('branch', 'Branch', text: true),
  _Metric('counter', 'Counter', text: true),
  _Metric('urd', 'URD Amount'),
  _Metric('soldBy', 'Sold By', text: true),
  _Metric('making', 'Making Amount'),
  _Metric('discount', 'Discount/gm'),
];

const _payModes = [
  'Cash',
  'Card',
  'UPI',
  'Cheque',
  'Gold',
  'Silver',
  'Platinum',
  'Bank',
];

class _Payment {
  const _Payment({
    required this.code,
    required this.mode,
    required this.amount,
    required this.gold,
    required this.silver,
    required this.platinum,
    required this.description,
    required this.received,
  });

  final String code;
  final String mode;
  final double amount;
  final double gold;
  final double silver;
  final double platinum;
  final String description;
  final bool received;
}
