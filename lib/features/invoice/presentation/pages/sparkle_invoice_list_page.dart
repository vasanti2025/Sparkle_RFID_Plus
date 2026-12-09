import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../../../core/widgets/skeleton_list.dart';
import '../../../../core/theme/sheet_inset.dart';
import '../../../../core/session/app_session.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../delivery/data/page_layout.dart';
import '../../data/invoice_api.dart';
import '../../data/invoice_layout.dart';
import '../../domain/invoice_form.dart';
import '../../domain/invoice_tax.dart';
import '../../invoice_models.dart';
import '../invoice_fields.dart';
import 'sparkle_invoice_detail_page.dart';
import 'sparkle_invoice_form_page.dart';

class SparkleInvoiceListPage extends StatefulWidget {
  const SparkleInvoiceListPage({super.key});

  @override
  State<SparkleInvoiceListPage> createState() => _SparkleInvoiceListPageState();
}

class _SparkleInvoiceListPageState extends State<SparkleInvoiceListPage> {
  final _api = InvoiceApi();
  final _query = TextEditingController();
  _InvoiceFilter _filter = const _InvoiceFilter();
  static const _pageSize = 25;
  var _loading = true;
  var _loadingMore = false;
  var _page = 1;
  var _hasMore = false;
  int? _deletingId;
  int? _printingId;
  String? _error;
  List<Map<String, dynamic>> _rows = const [];
  List<PageControl> _controls = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _layout();
  }

  Future<void> _layout() async {
    try {
      final controls = await loadInvoiceControls();
      if (!mounted) return;
      setState(() => _controls = controls);
    } catch (_) {}
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (AppSession.clientCode.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Sign in to load invoices';
      });
      return;
    }
    setState(() {
      if (!silent) _loading = true;
      _error = null;
    });
    try {
      final rows = await _firstPage();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _page = 1;
        _hasMore = rows.length >= _pageSize;
        _loading = false;
      });
    } catch (error) {
      var failure = error;
      if (error is ServerException && error.message.contains('login token')) {
        final refreshed = await _refreshLogin();
        if (refreshed && mounted) {
          try {
            final rows = await _firstPage();
            if (!mounted) return;
            setState(() {
              _rows = rows;
              _page = 1;
              _hasMore = rows.length >= _pageSize;
              _loading = false;
              _error = null;
            });
            return;
          } catch (again) {
            failure = again;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = failure is ServerException ? failure.message : 'Invoices could not be loaded';
      });
    }
  }

  Future<List<Map<String, dynamic>>> _firstPage() {
    return _api.list(
      pageNumber: 1,
      pageSize: _pageSize,
      from: _filter.from,
      to: _filter.to,
      branchId: _filter.officeId,
      counterId: _filter.counterId,
      invoiceType: _filter.type,
    );
  }

  Future<bool> _refreshLogin() async {
    if (!Injection.ready) return false;
    try {
      final user = await Injection.restoreSession.refresh();
      if (user == null || user.token.isEmpty) return false;
      final staff = user is UserModel ? user : null;
      AppSession.apply(
        clientCode: user.clientCode,
        userId: user.id,
        token: user.token,
        branchId: user.branchId,
        branchName: user.branchName,
        branchNo: staff?.branchNumber,
        employeeId: staff?.staffId,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _more() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final next = _page + 1;
    try {
      final rows = await _api.list(
        pageNumber: next,
        pageSize: _pageSize,
        from: _filter.from,
        to: _filter.to,
        branchId: _filter.officeId,
        counterId: _filter.counterId,
        invoiceType: _filter.type,
      );
      if (!mounted) return;
      final seen = {for (final row in _rows) _id(row)};
      final fresh = [for (final row in rows) if (!seen.contains(_id(row)) || _id(row) == 0) row];
      setState(() {
        _rows = [..._rows, ...fresh];
        _page = next;
        _hasMore = rows.length >= _pageSize && fresh.isNotEmpty;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is ServerException ? error.message : 'Invoices could not be loaded')),
      );
    }
  }

  int _id(Map<String, dynamic> row) => int.tryParse('${row['Id'] ?? row['InvoiceId'] ?? 0}') ?? 0;

  List<Map<String, dynamic>> get _visible {
    final needle = _query.text.trim().toLowerCase();
    if (needle.isEmpty) return _rows;
    return [
      for (final row in _rows)
        if ('${row['InvoiceNo'] ?? ''} ${_person(row['CustomerName'])} ${_person(row['Customer'])}'.toLowerCase().contains(needle)) row,
    ];
  }

  Future<void> _openFilter() async {
    final next = await showModalBottomSheet<_InvoiceFilter>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) => SheetInset(child: _InvoiceFilterSheet(api: _api, initial: _filter)),
    );
    if (next == null || !mounted) return;
    setState(() => _filter = next);
    await _load();
  }

  Future<void> _clearFilter() async {
    if (!_filter.active) return;
    setState(() => _filter = const _InvoiceFilter());
    await _load();
  }

  Future<void> _impact(int id) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _AccountingImpactDialog(load: () => _api.byId(id)),
    );
  }

  Future<void> _details(int id) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SparkleInvoiceDetailPage(invoiceId: id)),
    );
    if (changed == true) _load();
  }

  Future<void> _open({int id = 0}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SparkleInvoiceFormPage(invoiceId: id)),
    );
    if (saved == true) _load();
  }

  Future<void> _delete(int id) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete invoice'),
        content: const Text('Delete this invoice?'),
        actions: [
          TextButton(onPressed: AppHaptics.press(() => Navigator.pop(context, false)), child: const Text('Cancel')),
          TextButton(onPressed: AppHaptics.press(() => Navigator.pop(context, true)), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true) return;
    setState(() => _deletingId = id);
    try {
      await _api.delete(id);
      if (!mounted) return;
      AppHaptics.success();
      setState(() {
        _rows = [for (final row in _rows) if (_id(row) != id) row];
        _deletingId = null;
      });
      await _load(silent: true);
    } catch (error) {
      if (!mounted) return;
      AppHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is ServerException ? error.message : 'Delete failed')),
      );
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _visible;
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      appBar: AppBar(
        backgroundColor: InvoiceColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Invoices', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        actions: [
          if (_showAction('create'))
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: InvoiceColors.ink,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                  onPressed: AppHaptics.press(() => _open()),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(
                    _action('create')?.label ?? 'Create invoice',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_showAction('search'))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: InvoiceBox(
                      label: _action('search')?.label ?? 'Search',
                      controller: _query,
                      hint: _action('search')?.placeholder.isNotEmpty == true ? _action('search')!.placeholder : 'Invoice no or customer',
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (_filter.active)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, bottom: 10),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: InvoiceColors.ink,
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          side: const BorderSide(color: Color(0xFFE6E8EC)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        onPressed: AppHaptics.press(_clearFilter),
                        child: const Text('Clear'),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 10),
                    child: IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: _filter.active ? const Color(0xFF6E5318) : InvoiceColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 48),
                      ),
                      tooltip: 'Filter',
                      onPressed: AppHaptics.press(_openFilter),
                      icon: const Icon(Icons.tune),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _loading
                ? const SkeletonList()
                : rows.isEmpty
                    ? Center(child: Text(_error ?? 'No invoices yet', style: const TextStyle(color: InvoiceColors.muted)))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            if (notification.metrics.pixels >= notification.metrics.maxScrollExtent - 240) {
                              _more();
                            }
                            return false;
                          },
                          child: ListView.separated(
                            clipBehavior: Clip.none,
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                            itemCount: rows.length + (_loadingMore ? 1 : 0),
                            separatorBuilder: (_, _) => const SizedBox.shrink(),
                            itemBuilder: (context, index) {
                              if (index >= rows.length) {
                                return const SkeletonList(count: 1, shrinkWrap: true, padding: EdgeInsets.symmetric(vertical: 4));
                              }
                              return _CardEntrance(key: ValueKey(_id(rows[index])), index: index, child: _tile(rows[index]));
                            },
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  PageControl? _action(String key) {
    for (final control in invoiceControlsIn(_controls, 'invoicelist')) {
      if (control.key == key) return control;
    }
    return null;
  }

  bool get _usingLayout => invoiceControlsIn(_controls, 'invoicelist').isNotEmpty;

  bool _showAction(String key) => !_usingLayout || _action(key) != null;

  Widget _tile(Map<String, dynamic> row) {
    final id = _id(row);
    final busy = _deletingId == id;
    final printing = _printingId == id;
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2DDD1)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          color: Colors.white,
          child: Column(
            children: [
              InkWell(
                onTap: AppHaptics.press(id == 0 ? null : () => _details(id)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              _customer(row),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: InvoiceColors.ink, height: 1.25),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            _amount(row),
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: InvoiceColors.ink),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _valueLine('Voucher No', _voucher(row)),
                      _valueLine('Item Code', _itemCode(row)),
                      _valueLine('Invoice Date', _invoiceDate(row)),
                      _valueLine('Branch', _branch(row)),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, thickness: 1, color: Color(0xFFE6E8EC)),
              Row(
                children: [
                  _cardAction(Icons.edit_outlined, 'Edit', id == 0 || busy ? null : () => _open(id: id)),
                  _cardAction(Icons.delete_outline, 'Delete', id == 0 || busy ? null : () => _delete(id), busy: busy),
                  _cardAction(Icons.menu_book_outlined, 'Details', id == 0 ? null : () => _impact(id)),
                  _cardAction(Icons.print_outlined, 'Print', id == 0 || printing ? null : () => _print(row), busy: printing),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _valueLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label  ', style: const TextStyle(fontSize: 12, color: InvoiceColors.muted, height: 1.35)),
            TextSpan(text: value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: InvoiceColors.ink, height: 1.35)),
          ],
        ),
      ),
    );
  }

  Widget _cardAction(IconData icon, String label, VoidCallback? onTap, {bool busy = false}) {
    return Expanded(
      child: InkWell(
        onTap: onTap == null ? null : AppHaptics.press(onTap),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy)
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF374151)))
              else
                Icon(icon, size: 15, color: const Color(0xFF374151)),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF374151)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _print(Map<String, dynamic> row) async {
    final id = _id(row);
    if (id == 0 || _printingId != null) return;
    setState(() => _printingId = id);
    try {
      final form = await _api.byId(id);
      final bytes = await _invoicePdf(form);
      final safe = (form.invoiceNumber.isEmpty ? 'invoice-$id' : form.invoiceNumber).replaceAll(RegExp(r'[^\w.-]+'), '-');
      await Printing.sharePdf(bytes: bytes, filename: '$safe.pdf');
      if (mounted) AppHaptics.success();
    } catch (error) {
      if (!mounted) return;
      AppHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is ServerException ? error.message : 'Invoice PDF could not be created')),
      );
    } finally {
      if (mounted) setState(() => _printingId = null);
    }
  }

  String _voucher(Map<String, dynamic> row) {
    return _firstText(row, const ['VoucherNo', 'InvoiceNo', 'InvoiceNumber', 'invoiceNo']) ?? '-';
  }

  String _invoiceDate(Map<String, dynamic> row) {
    final text = _firstText(row, const ['InvoiceDate', 'Date', 'invoiceDate']);
    if (text == null) return '-';
    final parsed = DateTime.tryParse(text);
    return parsed == null ? _date(text) : formatInvoiceDate(parsed);
  }

  String _itemCode(Map<String, dynamic> row) {
    const keys = ['ItemCode', 'ItemCodes', 'Itemcode', 'itemCode', 'SKU', 'StockKeepingUnit'];
    final direct = _firstText(row, keys);
    if (direct != null) return direct;
    final values = <String>[];
    for (final item in _items(row)) {
      final text = _firstText(item, keys);
      if (text == null || values.contains(text)) continue;
      values.add(text);
    }
    return values.isEmpty ? '-' : values.join(', ');
  }

  String _customer(Map<String, dynamic> row) {
    for (final key in const ['CustomerName', 'Customer', 'customerName']) {
      final name = _person(row[key]);
      if (name.isNotEmpty) return name;
    }
    return '-';
  }

  List<Map<String, dynamic>> _items(Map<String, dynamic> row) {
    for (final key in const ['InvoiceItem', 'InvoiceItems', 'Items', 'skus']) {
      final raw = row[key];
      if (raw is! List) continue;
      return [for (final item in raw) if (item is Map) Map<String, dynamic>.from(item)];
    }
    return const [];
  }

  String _branch(Map<String, dynamic> row) {
    final text = _firstText(row, const ['BranchName', 'Branch', 'branchName']);
    if (text != null) return text;
    final name = _person(row['Branch']);
    return name.isEmpty ? '-' : name;
  }

  String _amount(Map<String, dynamic> row) {
    final text = _firstText(row, const [
      'InvoiceAmount',
      'TotalAmount',
      'TotalBillAmount',
      'NetAmount',
      'TotalNetAmount',
      'TotalTaxableAmount',
    ]);
    if (text == null) return '-';
    final number = double.tryParse(text.replaceAll(',', ''));
    return number == null ? text : '₹ ${money(number)}';
  }

  String? _firstText(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final text = _plain(row[key]);
      if (text != null) return text;
    }
    return null;
  }

  String? _plain(Object? raw) {
    if (raw is Map) {
      final name = _person(raw);
      return name.isEmpty ? null : name;
    }
    if (raw == null || raw is List) return null;
    final text = '$raw'.trim();
    if (text.isEmpty || text == 'null' || text.startsWith('{') || text.startsWith('[')) return null;
    return text;
  }

  String _date(String text) {
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return text.length >= 10 ? text.substring(0, 10) : text;
    final month = parsed.month.toString().padLeft(2, '0');
    final day = parsed.day.toString().padLeft(2, '0');
    return '${parsed.year}-$month-$day';
  }
}

String _person(Object? raw) {
  if (raw is! Map) {
    final text = '${raw ?? ''}'.trim();
    if (text.isEmpty || text == 'null' || text.startsWith('{')) return '';
    return text;
  }
  String bit(Object? value) {
    final text = '${value ?? ''}'.trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return '';
    return text;
  }

  final name = [bit(raw['FirstName']), bit(raw['MiddleName']), bit(raw['LastName'])].where((part) => part.isNotEmpty).join(' ');
  if (name.isNotEmpty) return name;
  return bit(raw['Name'] ?? raw['CustomerName'] ?? raw['FirmName']);
}

Future<Uint8List> _invoicePdf(InvoiceForm form) async {
  final document = pw.Document();
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 28),
      build: (context) => [
        pw.Text('Tax Invoice', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 8),
        pw.Text('Voucher No : ${form.invoiceNumber.isEmpty ? '-' : form.invoiceNumber}'),
        pw.Text('Invoice Date : ${formatInvoiceDate(form.invoiceDate)}'),
        pw.Text('Customer : ${form.customerName.isEmpty ? '-' : form.customerName}'),
        if (form.mobile.isNotEmpty) pw.Text('Mobile : ${form.mobile}'),
        pw.Text('Branch : ${form.branchName.isEmpty ? '-' : form.branchName}'),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
          headers: const ['Item', 'Gross Wt', 'Net Wt', 'Amount'],
          data: form.skus.isEmpty
              ? const [
                  ['-', '-', '-', '-'],
                ]
              : [
                  for (final sku in form.skus)
                    [
                      sku.itemCode.isEmpty ? (sku.oldGoldPurchase ? 'URD' : '-') : sku.itemCode,
                      grams(sku.grossWt),
                      grams(sku.netWt),
                      money(sku.oldGoldPurchase ? sku.amount : sku.totalItemAmount),
                    ],
                ],
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
          cellStyle: const pw.TextStyle(fontSize: 10),
        ),
        pw.SizedBox(height: 12),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('Invoice Amount : ${money(form.totals.totalTaxableAmount)}'),
              pw.Text('Tax : ${money(form.totals.totalGst)}'),
              pw.Text('Bill Amount : ${money(form.totals.totalBillAmount)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              pw.Text('Paid : ${money(form.totals.totalPaidAmount)}'),
              pw.Text('Balance : ${money(form.totals.totalBalanceAmount)}'),
            ],
          ),
        ),
      ],
    ),
  );
  return document.save();
}

class _CardEntrance extends StatefulWidget {
  const _CardEntrance({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_CardEntrance> createState() => _CardEntranceState();
}

class _CardEntranceState extends State<_CardEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

  @override
  void initState() {
    super.initState();
    final delay = widget.index.clamp(0, 10) * 70;
    Future<void>.delayed(Duration(milliseconds: delay), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.22), end: Offset.zero).animate(curved),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
          child: widget.child,
        ),
      ),
    );
  }
}

class _LedgerLine {
  const _LedgerLine(this.ledger, this.debit, this.credit);

  final String ledger;
  final double debit;
  final double credit;
}

class _AccountingImpactDialog extends StatefulWidget {
  const _AccountingImpactDialog({required this.load});

  final Future<InvoiceForm> Function() load;

  @override
  State<_AccountingImpactDialog> createState() => _AccountingImpactDialogState();
}

class _AccountingImpactDialogState extends State<_AccountingImpactDialog> {
  var _loading = true;
  String? _error;
  String _order = '';
  String _voucher = 'Sales';
  List<_LedgerLine> _lines = const [];

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final form = await widget.load();
      if (!mounted) return;
      final built = _impactOf(form);
      setState(() {
        _order = form.invoiceNumber.isEmpty ? '-' : form.invoiceNumber;
        _voucher = built.voucher;
        _lines = built.lines;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ServerException ? error.message : 'Accounting impact could not be loaded';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final debit = _lines.fold<double>(0, (sum, line) => sum + line.debit);
    final credit = _lines.fold<double>(0, (sum, line) => sum + line.credit);
    final balanced = (debit - credit).abs() < 0.05;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 4, 8),
              child: Row(
                children: [
                  const Spacer(),
                  const Text('Accounting Impact Preview', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF1F2A37))),
                  const Spacer(),
                  IconButton(
                    onPressed: AppHaptics.press(() => Navigator.pop(context)),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            Text('Voucher Type: $_voucher', style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280))),
            const SizedBox(height: 8),
            const Divider(height: 1),
            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CircularProgressIndicator(color: InvoiceColors.title)),
                    )
                  : _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(_error!, style: const TextStyle(color: InvoiceColors.danger)),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                          child: Column(
                            children: [
                              _impactTable(_order, _lines, debit, credit),
                              const SizedBox(height: 16),
                              _impactTotal('Total Debit', debit),
                              const SizedBox(height: 6),
                              _impactTotal('Total Credit', credit),
                              const SizedBox(height: 6),
                              _impactTotal('Status', balanced ? 'Balanced' : 'Not balanced', bold: false),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

({String voucher, List<_LedgerLine> lines}) _impactOf(InvoiceForm form) {
  form.recalculate();
  final sales = <String, double>{};
  var purchases = 0;
  for (final sku in form.skus) {
    if (sku.oldGoldPurchase || sku.isPurchase) {
      purchases++;
      continue;
    }
    final purity = sku.purityName.trim();
    final ledger = purity.isEmpty ? 'Metal Sales A/c' : 'Metal Sales A/c : $purity';
    sales[ledger] = (sales[ledger] ?? 0) + sku.itemAmount;
  }
  final lines = <_LedgerLine>[
    for (final entry in sales.entries)
      if (entry.value.abs() >= 0.005) _LedgerLine(entry.key, 0, entry.value),
  ];
  if (form.totals.totalRODiscount.abs() >= 0.005) {
    lines.add(_LedgerLine('Discount', form.totals.totalRODiscount, 0));
  }
  final gst = form.totals.totalGst;
  if (gst.abs() >= 0.005) {
    final branch = form.branchState.trim().toLowerCase();
    final customer = form.customerState.trim().toLowerCase();
    final sameState = branch.isNotEmpty && branch == customer;
    if (sameState) {
      final half = (gst / 2 * 100).round() / 100;
      lines.add(_LedgerLine('Goods & Service Tax : Central', 0, half));
      lines.add(_LedgerLine('Goods & Service Tax : State', 0, gst - half));
    } else {
      lines.add(_LedgerLine('Goods & Service Tax : Integrated', 0, gst));
    }
  }
  if (form.totals.totalUrdAmount.abs() >= 0.005) {
    lines.add(_LedgerLine('URD Purchase', form.totals.totalUrdAmount, 0));
  }
  if (form.courierCharge.abs() >= 0.005) {
    lines.add(_LedgerLine('Courier Charge', 0, form.courierCharge));
  }
  final credit = lines.fold<double>(0, (sum, line) => sum + line.credit);
  final debit = lines.fold<double>(0, (sum, line) => sum + line.debit);
  final customerDebit = credit - debit;
  if (customerDebit.abs() >= 0.005) {
    final name = form.customerName.trim().isEmpty ? 'Customer' : form.customerName.trim().toUpperCase();
    lines.add(_LedgerLine(name, customerDebit, 0));
  }
  final voucher = form.skus.isNotEmpty && purchases == form.skus.length ? 'Purchase' : 'Sales';
  return (voucher: voucher, lines: lines);
}

Widget _impactTable(String order, List<_LedgerLine> lines, double debit, double credit) {
  const header = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF374151));
  const cell = TextStyle(fontSize: 12, color: Color(0xFF1F2937));
  Widget row(String orderNo, String ledger, String debitText, String creditText, {bool headerRow = false, bool total = false}) {
    final style = headerRow || total ? header : cell;
    return Container(
      color: headerRow || total ? const Color(0xFFF3F4F6) : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          Expanded(flex: 3, child: Text(orderNo, style: style)),
          Expanded(flex: 4, child: Text(ledger, style: style)),
          Expanded(flex: 3, child: Text(debitText, textAlign: TextAlign.right, style: style)),
          Expanded(flex: 3, child: Text(creditText, textAlign: TextAlign.right, style: style)),
        ],
      ),
    );
  }

  return Container(
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xFFE5E7EB)),
      borderRadius: BorderRadius.circular(8),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        row('Order No', 'Ledger Name', 'Debit', 'Credit', headerRow: true),
        for (final line in lines) row(order, line.ledger, _inr(line.debit), _inr(line.credit)),
        row('', 'Totals', _inr(debit), _inr(credit), total: true),
      ],
    ),
  );
}

Widget _impactTotal(String label, Object value, {bool bold = true}) {
  final style = TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: const Color(0xFF1F2937));
  return Row(
    children: [
      Text(label, style: style),
      const Spacer(),
      Text(value is double ? _inr(value) : '$value', style: style),
    ],
  );
}

String _inr(double value) {
  final sign = value < 0 ? '-' : '';
  final parts = value.abs().toStringAsFixed(2).split('.');
  var head = parts[0];
  if (head.length > 3) {
    final tail = head.substring(head.length - 3);
    var lead = head.substring(0, head.length - 3);
    final groups = <String>[];
    while (lead.length > 2) {
      groups.add(lead.substring(lead.length - 2));
      lead = lead.substring(0, lead.length - 2);
    }
    if (lead.isNotEmpty) groups.add(lead);
    head = '${groups.reversed.join(',')},$tail';
  }
  return '$sign$head.${parts[1]}';
}

class _InvoiceFilter {
  const _InvoiceFilter({this.from, this.to, this.officeId = 0, this.counterId = 0, this.type = ''});

  final DateTime? from;
  final DateTime? to;
  final int officeId;
  final int counterId;
  final String type;

  bool get active => from != null || to != null || officeId > 0 || counterId > 0 || type.isNotEmpty;
}

class _InvoiceFilterSheet extends StatefulWidget {
  const _InvoiceFilterSheet({required this.api, required this.initial});

  final InvoiceApi api;
  final _InvoiceFilter initial;

  @override
  State<_InvoiceFilterSheet> createState() => _InvoiceFilterSheetState();
}

class _InvoiceFilterSheetState extends State<_InvoiceFilterSheet> {
  late DateTime? _from = widget.initial.from;
  late DateTime? _to = widget.initial.to;
  late int _officeId = widget.initial.officeId;
  late int _counterId = widget.initial.counterId;
  late String _type = widget.initial.type;
  var _loading = true;
  List<InvoiceBranchPlace> _offices = const [];
  List<({int id, String name})> _counters = const [];
  List<String> _types = const [];

  @override
  void initState() {
    super.initState();
    _choices();
  }

  Future<void> _choices() async {
    setState(() => _loading = true);
    List<InvoiceBranchPlace> offices = const [];
    List<({int id, String name})> counters = const [];
    List<String> types = const [];
    try {
      offices = await widget.api.branches();
    } catch (_) {}
    try {
      counters = await widget.api.counters();
    } catch (_) {}
    try {
      types = await widget.api.invoiceTypes();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _offices = offices;
      _counters = counters;
      _types = types;
      _loading = false;
    });
  }

  Future<void> _pickDate(bool from) async {
    final current = from ? _from : _to;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (from) {
        _from = picked;
      } else {
        _to = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Filter', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _dateBox('From', _from, () => _pickDate(true))),
              const SizedBox(width: 8),
              Expanded(child: _dateBox('To', _to, () => _pickDate(false))),
            ],
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator(color: InvoiceColors.title)),
            )
          else ...[
            InvoiceSelect<int>(
              label: 'HeadOffice',
              hint: 'HeadOffice',
              value: _officeId > 0 ? _officeId : null,
              options: [for (final office in _offices) (value: office.id, label: office.name)],
              onChanged: (value) => setState(() => _officeId = value ?? 0),
            ),
            InvoiceSelect<int>(
              label: 'Counter',
              hint: 'Counter',
              value: _counterId > 0 ? _counterId : null,
              options: [for (final counter in _counters) (value: counter.id, label: counter.name)],
              onChanged: (value) => setState(() => _counterId = value ?? 0),
            ),
            InvoiceSelect<String>(
              label: 'Invoice Type',
              hint: 'Invoice Type',
              value: _type.isEmpty ? null : _type,
              options: [for (final type in _types) (value: type, label: type)],
              onChanged: (value) => setState(() => _type = value ?? ''),
            ),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: invoiceOutlineButton(),
                  onPressed: AppHaptics.press(() => Navigator.pop(context, const _InvoiceFilter())),
                  child: const Text('Clear'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: invoicePrimaryButton(),
                  onPressed: _loading
                      ? null
                      : AppHaptics.press(() {
                          Navigator.pop(
                            context,
                            _InvoiceFilter(from: _from, to: _to, officeId: _officeId, counterId: _counterId, type: _type),
                          );
                        }),
                  child: const Text('Apply'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dateBox(String label, DateTime? date, VoidCallback onTap) {
    return InvoiceBox(
      label: label,
      value: date == null ? 'dd/mm/yyyy' : formatInvoiceDate(date),
      readOnly: true,
      onTap: onTap,
      suffix: const Icon(Icons.calendar_today_outlined, size: 16, color: InvoiceColors.muted),
    );
  }
}
