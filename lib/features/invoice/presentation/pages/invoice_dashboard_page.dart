import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../../../core/widgets/skeleton_list.dart';
import '../../data/invoice_api.dart';
import '../invoice_fields.dart';
import '../invoice_print.dart';
import 'sparkle_invoice_form_page.dart';

class InvoiceDashboardPage extends StatefulWidget {
  const InvoiceDashboardPage({super.key});

  @override
  State<InvoiceDashboardPage> createState() => _InvoiceDashboardPageState();
}

class _InvoiceDashboardPageState extends State<InvoiceDashboardPage> {
  final _api = InvoiceApi();
  final _query = TextEditingController();
  static const _pageSize = 20;
  List<_Bill> _bills = const [];
  var _loading = true;
  var _loadingMore = false;
  var _loadGeneration = 0;
  String? _error;
  String _chip = 'all';
  String _range = '';
  DateTime? _from;
  DateTime? _to;
  String _branch = '';
  String _type = '';
  int? _printingId;
  int? _deletingId;

  @override
  void initState() {
    super.initState();
    _query.addListener(() {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
    });
    try {
      final rows = await _api.dashboard(pageNumber: 1, pageSize: _pageSize);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _bills = [for (final row in rows) _Bill.from(row)];
        _loading = false;
      });
      if (rows.length >= _pageSize) _rest(2, generation);
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = _loadMessage(error);
        _bills = const [];
      });
    }
  }

  Future<void> _rest(int page, int generation) async {
    if (!mounted || generation != _loadGeneration) return;
    setState(() => _loadingMore = true);
    var current = page;
    while (mounted && generation == _loadGeneration) {
      try {
        final rows = await _api.dashboard(pageNumber: current, pageSize: _pageSize);
        if (!mounted || generation != _loadGeneration) return;
        if (rows.isEmpty) break;
        final seen = {for (final bill in _bills) bill.key};
        final fresh = <_Bill>[];
        for (final row in rows) {
          final bill = _Bill.from(row);
          if (seen.add(bill.key)) fresh.add(bill);
        }
        setState(() => _bills = [..._bills, ...fresh]);
        if (rows.length < _pageSize || fresh.isEmpty) break;
        current += 1;
      } catch (error) {
        if (!mounted || generation != _loadGeneration) return;
        setState(() => _loadingMore = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_loadMessage(error))));
        return;
      }
    }
    if (mounted && generation == _loadGeneration) setState(() => _loadingMore = false);
  }

  String _loadMessage(Object error) {
    if (error is ServerException) return error.message;
    if (error is TimeoutException) return 'The server took too long. Pull down to try again.';
    return 'Invoices could not be loaded';
  }

  List<_Bill> get _shown {
    final needle = _query.text.trim().toLowerCase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return [
      for (final bill in _bills)
        if (_keeps(bill, needle, today)) bill,
    ];
  }

  bool _keeps(_Bill bill, String needle, DateTime today) {
    if (_branch.isNotEmpty && bill.branch.toLowerCase() != _branch.toLowerCase()) return false;
    if (_type.isNotEmpty && bill.kind.toLowerCase() != _type.toLowerCase()) return false;
    if (!_inRange(bill.date, today)) return false;
    if (!_chipMatch(bill)) return false;
    if (needle.isEmpty) return true;
    return bill.number.toLowerCase().contains(needle) ||
        bill.customer.toLowerCase().contains(needle) ||
        bill.mobile.toLowerCase().contains(needle) ||
        bill.itemCodes.toLowerCase().contains(needle);
  }

  bool _inRange(DateTime? date, DateTime today) {
    if (date == null) return _range.isEmpty && _from == null && _to == null;
    final day = DateTime(date.year, date.month, date.day);
    if (_range == 'today' && day != today) return false;
    if (_range == '15' && day.isBefore(today.subtract(const Duration(days: 14)))) return false;
    if (_range == '30' && day.isBefore(today.subtract(const Duration(days: 29)))) return false;
    if (_from != null && day.isBefore(DateTime(_from!.year, _from!.month, _from!.day))) return false;
    if (_to != null && day.isAfter(DateTime(_to!.year, _to!.month, _to!.day))) return false;
    return true;
  }

  bool _chipMatch(_Bill bill) {
    return switch (_chip) {
      'paid' => bill.paidUp,
      'pending' => bill.pending,
      'overdue' => bill.overdue,
      'urd' => bill.urd,
      'cancelled' => bill.cancelled,
      _ => true,
    };
  }

  Future<void> _pickDate({required bool from}) async {
    final initial = (from ? _from : _to) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      _range = '';
      if (from) {
        _from = picked;
      } else {
        _to = picked;
      }
    });
  }

  Future<void> _export(List<_Bill> bills) async {
    final lines = <String>[
      'Invoice No,Date,Branch,Customer,Amount,Tax,Paid,Balance,Status',
      for (final bill in bills)
        [
          bill.number,
          bill.dateLabel,
          bill.branch,
          bill.customer,
          bill.amount.toStringAsFixed(2),
          bill.tax.toStringAsFixed(2),
          bill.paid.toStringAsFixed(2),
          bill.balance.toStringAsFixed(2),
          bill.status,
        ].map((part) => '"${part.replaceAll('"', '""')}"').join(','),
    ];
    await Share.share(lines.join('\n'), subject: 'Invoice dashboard');
  }

  void _openBill(List<_Bill> bills, int index) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheetContext) => _BillSheet(
        bills: bills,
        start: index,
        onEdit: (bill) => _edit(bill, sheetContext),
        onDelete: (bill) => _delete(bill, sheetContext),
        onPrint: _print,
      ),
    );
  }

  Future<void> _edit(_Bill bill, [BuildContext? sheetContext]) async {
    if (bill.id <= 0) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SparkleInvoiceFormPage(invoiceId: bill.id)),
    );
    if (saved == true) {
      if (sheetContext != null && sheetContext.mounted) Navigator.of(sheetContext).pop();
      await _load();
    }
  }

  Future<void> _delete(_Bill bill, [BuildContext? sheetContext]) async {
    if (bill.id <= 0 || _deletingId != null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete invoice'),
        content: Text('Delete ${bill.number}?'),
        actions: [
          TextButton(onPressed: AppHaptics.press(() => Navigator.pop(dialogContext, false)), child: const Text('Cancel')),
          TextButton(onPressed: AppHaptics.press(() => Navigator.pop(dialogContext, true)), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _deletingId = bill.id);
    try {
      await _api.delete(bill.id);
      if (!mounted) return;
      AppHaptics.success();
      setState(() {
        _bills = [for (final row in _bills) if (row.id != bill.id) row];
        _deletingId = null;
      });
      if (sheetContext != null && sheetContext.mounted) Navigator.of(sheetContext).pop();
    } catch (error) {
      if (!mounted) return;
      AppHaptics.error();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error is ServerException ? error.message : 'Delete failed')),
      );
    } finally {
      if (mounted && _deletingId == bill.id) setState(() => _deletingId = null);
    }
  }

  Future<void> _print(_Bill bill) async {
    if (bill.id <= 0 || _printingId != null) return;
    setState(() => _printingId = bill.id);
    try {
      final form = await _api.byId(bill.id);
      final bytes = await invoiceListPdf(form);
      final safe = (form.invoiceNumber.isEmpty ? 'invoice-${bill.id}' : form.invoiceNumber).replaceAll(RegExp(r'[^\w.-]+'), '-');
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

  @override
  Widget build(BuildContext context) {
    final bills = _shown;
    final stats = _Stats.of(bills.isEmpty && _query.text.isEmpty && _chip == 'all' && _range.isEmpty && _from == null && _to == null && _branch.isEmpty && _type.isEmpty ? _bills : bills);
    final branches = {for (final bill in _bills) bill.branch}.where((name) => name.isNotEmpty).toList()..sort();
    final types = {for (final bill in _bills) bill.kind}.where((name) => name.isNotEmpty).toList()..sort();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: InvoiceColors.ink,
        elevation: 0,
        title: const Text('Invoice dashboard', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: AppHaptics.press(_loading ? null : _load),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Create invoice',
            onPressed: AppHaptics.press(() {
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SparkleInvoiceFormPage()));
            }),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      body: _loading
          ? const SkeletonList()
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: InvoiceColors.danger)),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: AppHaptics.press(_load), child: const Text('Try again')),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                    children: [
                      const Text('INVOICE DASHBOARD', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.4)),
                      const Text('Overview of bills, collections, settlements & GST status', style: TextStyle(fontSize: 12, color: InvoiceColors.muted)),
                      const SizedBox(height: 12),
                      _metrics(stats),
                      const SizedBox(height: 12),
                      _chips(stats),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _query,
                        decoration: InputDecoration(
                          hintText: 'Search across all columns...',
                          prefixIcon: const Icon(Icons.search),
                          filled: true,
                          fillColor: Colors.white,
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE6E8EC))),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE6E8EC))),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _rangeButton('Today', 'today'),
                          _rangeButton('15 days', '15'),
                          _rangeButton('30 days', '30'),
                          _dateButton('From', _from, () => _pickDate(from: true)),
                          _dateButton('To', _to, () => _pickDate(from: false)),
                          _menu(branches, _branch, 'All Branches', (value) => setState(() => _branch = value)),
                          _menu(types, _type, 'All Invoice Type', (value) => setState(() => _type = value)),
                          OutlinedButton.icon(
                            onPressed: AppHaptics.press(() => _export(bills)),
                            icon: const Icon(Icons.upload_outlined, size: 16),
                            label: const Text('Export'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _TrendCard(bills: bills),
                      const SizedBox(height: 12),
                      _PayCard(bills: bills),
                      const SizedBox(height: 12),
                      Text(
                        _loadingMore ? '${bills.length} invoices · loading the rest' : '${bills.length} invoices',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: InvoiceColors.muted),
                      ),
                      const SizedBox(height: 8),
                      for (var i = 0; i < bills.length; i++)
                        _row(bills, i),
                      if (_loadingMore)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                        ),
                    ],
                  ),
                ),
    );
  }

  Widget _metrics(_Stats stats) {
    final tiles = [
      _Tile('TOTAL INVOICES', '${stats.count}', 'Total Val: ${_inr(stats.billed)}', const Color(0xFF2563EB), Icons.receipt_long_outlined),
      _Tile('COLLECTED AMOUNT', _inr(stats.collected), '${stats.collectedPercent}% Collected', const Color(0xFF16A34A), Icons.payments_outlined),
      _Tile('PENDING BALANCE', _inr(stats.pending), '${stats.overdue} Overdue', const Color(0xFFF59E0B), Icons.schedule),
      _Tile('URD / OLD GOLD', _inr(stats.urdAmount), '${stats.urdCount} URD Invoices', const Color(0xFFEA580C), Icons.diamond_outlined),
      _Tile('TOTAL TAX / GST', _inr(stats.tax), 'Jewellery tax', const Color(0xFF7C3AED), Icons.account_balance_outlined),
      _Tile('AVG INVOICE VALUE', _inr(stats.average), 'Per Transaction', const Color(0xFF0284C7), Icons.show_chart),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > 700;
        final columns = wide ? 3 : 2;
        return GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: wide ? 2.2 : 1.35,
          children: [for (final tile in tiles) _metric(tile)],
        );
      },
    );
  }

  Widget _metric(_Tile tile) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE7EAF0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(tile.label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: InvoiceColors.muted, letterSpacing: 0.3))),
              Icon(tile.icon, size: 16, color: tile.color),
            ],
          ),
          const Spacer(),
          Text(tile.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: tile.color)),
          const SizedBox(height: 2),
          Text(tile.note, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: InvoiceColors.muted)),
        ],
      ),
    );
  }

  Widget _chips(_Stats stats) {
    final chips = [
      ('all', 'All Invoices', stats.count),
      ('paid', 'Paid', stats.paidCount),
      ('pending', 'Pending / Partial', stats.pendingCount),
      ('overdue', 'Overdue', stats.overdue),
      ('urd', 'URD & Old Gold', stats.urdCount),
      ('cancelled', 'Cancelled', stats.cancelled),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final chip in chips)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text('${chip.$2}  ${chip.$3}'),
                selected: _chip == chip.$1,
                selectedColor: const Color(0xFF2563EB),
                labelStyle: TextStyle(
                  color: _chip == chip.$1 ? Colors.white : InvoiceColors.ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
                onSelected: (_) => setState(() => _chip = chip.$1),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rangeButton(String label, String key) {
    final on = _range == key;
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        backgroundColor: on ? const Color(0xFF2563EB) : Colors.white,
        foregroundColor: on ? Colors.white : InvoiceColors.ink,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: AppHaptics.press(() => setState(() => _range = on ? '' : key)),
      child: Text(label),
    );
  }

  Widget _dateButton(String label, DateTime? value, VoidCallback onTap) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: InvoiceColors.ink, visualDensity: VisualDensity.compact),
      onPressed: AppHaptics.press(onTap),
      child: Text(value == null ? label : _day(value)),
    );
  }

  Widget _menu(List<String> options, String value, String all, ValueChanged<String> onPick) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE6E8EC))),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          items: [
            DropdownMenuItem(value: '', child: Text(all)),
            for (final option in options) DropdownMenuItem(value: option, child: Text(option)),
          ],
          onChanged: (next) => onPick(next ?? ''),
        ),
      ),
    );
  }

  Widget _row(List<_Bill> bills, int index) {
    final bill = bills[index];
    final tone = bill.cancelled
        ? InvoiceColors.danger
        : bill.paidUp
            ? const Color(0xFF16A34A)
            : const Color(0xFFF59E0B);
    final locked = bill.id <= 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            InkWell(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
              onTap: AppHaptics.press(() => _openBill(bills, index)),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(bill.number, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF2563EB)))),
                        Text(bill.dateLabel, style: const TextStyle(color: InvoiceColors.muted, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('${bill.customer}${bill.mobile.isEmpty ? '' : ' · ${bill.mobile}'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(bill.branch, style: const TextStyle(color: InvoiceColors.muted, fontSize: 12)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _money('Amount', bill.amount, InvoiceColors.ink),
                        _money('Paid', bill.paid, const Color(0xFF16A34A)),
                        _money('Balance', bill.balance, const Color(0xFFF59E0B)),
                        Text(bill.status, style: TextStyle(color: tone, fontWeight: FontWeight.w700, fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE6E8EC)),
            Row(
              children: [
                _action(Icons.edit_outlined, 'Edit', locked || _deletingId == bill.id ? null : () => _edit(bill)),
                _action(Icons.delete_outline, 'Delete', locked || _deletingId != null ? null : () => _delete(bill), busy: _deletingId == bill.id),
                _action(Icons.print_outlined, 'Print', locked || _printingId != null ? null : () => _print(bill), busy: _printingId == bill.id),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback? onTap, {bool busy = false}) {
    return Expanded(
      child: InkWell(
        onTap: onTap == null ? null : AppHaptics.press(onTap),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy)
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(icon, size: 16, color: onTap == null ? InvoiceColors.hint : const Color(0xFF374151)),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: onTap == null ? InvoiceColors.hint : const Color(0xFF374151))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _money(String label, double value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: InvoiceColors.muted)),
          Text(_inr(value), style: TextStyle(fontWeight: FontWeight.w800, color: color, fontSize: 13)),
        ],
      ),
    );
  }
}

class _BillSheet extends StatefulWidget {
  const _BillSheet({
    required this.bills,
    required this.start,
    required this.onEdit,
    required this.onDelete,
    required this.onPrint,
  });

  final List<_Bill> bills;
  final int start;
  final Future<void> Function(_Bill bill) onEdit;
  final Future<void> Function(_Bill bill) onDelete;
  final Future<void> Function(_Bill bill) onPrint;

  @override
  State<_BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends State<_BillSheet> {
  late int _index = widget.start;

  @override
  Widget build(BuildContext context) {
    final bill = widget.bills[_index];
    final height = MediaQuery.sizeOf(context).height * 0.88;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: Row(
              children: [
                Expanded(child: Text('Invoice Details - ${bill.number}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                IconButton(onPressed: AppHaptics.press(() => Navigator.pop(context)), icon: const Icon(Icons.close)),
              ],
            ),
          ),
          Text('${_index + 1} of ${widget.bills.length}', style: const TextStyle(color: InvoiceColors.muted)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                _sheetAction(Icons.edit_outlined, 'Edit', () => widget.onEdit(bill)),
                _sheetAction(Icons.delete_outline, 'Delete', () => widget.onDelete(bill)),
                _sheetAction(Icons.print_outlined, 'Print', () => widget.onPrint(bill)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: AppHaptics.press(_index == 0 ? null : () => setState(() => _index -= 1)),
                  child: const Text('< Previous'),
                ),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                  onPressed: AppHaptics.press(_index >= widget.bills.length - 1 ? null : () => setState(() => _index += 1)),
                  child: const Text('Next >'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              children: [
                const Text('INVOICE INFO', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.6, color: InvoiceColors.muted)),
                const SizedBox(height: 8),
                _panel([
                  _pair('Invoice No', bill.number, blue: true),
                  _pair('Branch', bill.branch),
                  _pair('Invoice Date', bill.dateLabel),
                  _pair('Payment Status', bill.paidUp ? 'Paid' : bill.pending ? 'Pending' : bill.status),
                ]),
                const SizedBox(height: 16),
                const Text('CUSTOMER DETAILS', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.6, color: InvoiceColors.muted)),
                const SizedBox(height: 8),
                _panel([
                  _pair('Customer Name', bill.customer),
                  _pair('Mobile Number', bill.mobile.isEmpty ? '-' : bill.mobile),
                  _pair('GST Number', bill.gst.isEmpty ? '-' : bill.gst),
                  _pair('Payment Mode', bill.payMode.isEmpty ? '-' : bill.payMode),
                ]),
                const SizedBox(height: 16),
                Text('PURCHASED ITEMS (${bill.items.length})', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.6, color: InvoiceColors.muted)),
                const SizedBox(height: 8),
                for (final item in bill.items) _item(item),
                const SizedBox(height: 16),
                const Text('FINANCIAL SUMMARY', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.6, color: InvoiceColors.muted)),
                const SizedBox(height: 8),
                _panel([
                  _pair('Total Amount', _inr(bill.amount)),
                  _pair('Paid Amount', _inr(bill.paid), green: true),
                  _pair('Balance Amount', _inr(bill.balance)),
                  _pair('GST', _inr(bill.tax)),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetAction(IconData icon, String label, VoidCallback onTap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: OutlinedButton.icon(
          onPressed: AppHaptics.press(onTap),
          icon: Icon(icon, size: 16),
          label: Text(label),
        ),
      ),
    );
  }

  Widget _panel(List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFF7F8FA), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE7EAF0))),
      child: Wrap(spacing: 16, runSpacing: 12, children: children),
    );
  }

  Widget _pair(String label, String value, {bool blue = false, bool green = false}) {
    return SizedBox(
      width: 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: InvoiceColors.muted)),
          Text(value, style: TextStyle(fontWeight: FontWeight.w800, color: blue ? const Color(0xFF2563EB) : green ? const Color(0xFF16A34A) : InvoiceColors.ink)),
        ],
      ),
    );
  }

  Widget _item(_Item item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE7EAF0)), borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.name, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('Purity ${item.purity.isEmpty ? '-' : item.purity} · Gross ${item.gross} · Net ${item.net}', style: const TextStyle(color: InvoiceColors.muted, fontSize: 12)),
          Text('Rate ${item.rate} · Amount ${_inr(item.amount)}', style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.bills});

  final List<_Bill> bills;

  @override
  Widget build(BuildContext context) {
    final points = _points(bills);
    return Container(
      height: 220,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE7EAF0))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Revenue vs Collection Trend', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Expanded(child: CustomPaint(painter: _TrendPainter(points), child: const SizedBox.expand())),
          const SizedBox(height: 6),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Dot(color: Color(0xFF2563EB), label: 'Total Billed'),
              SizedBox(width: 16),
              _Dot(color: Color(0xFF16A34A), label: 'Amount Collected'),
            ],
          ),
        ],
      ),
    );
  }

  List<({DateTime day, double billed, double collected})> _points(List<_Bill> bills) {
    final map = <DateTime, ({double billed, double collected})>{};
    for (final bill in bills) {
      final date = bill.date;
      if (date == null) continue;
      final day = DateTime(date.year, date.month, date.day);
      final current = map[day];
      map[day] = (
        billed: (current?.billed ?? 0) + bill.amount,
        collected: (current?.collected ?? 0) + bill.paid,
      );
    }
    final days = map.keys.toList()..sort();
    return [for (final day in days) (day: day, billed: map[day]!.billed, collected: map[day]!.collected)];
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11, color: InvoiceColors.muted)),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.points);

  final List<({DateTime day, double billed, double collected})> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    var maxValue = 1.0;
    for (final point in points) {
      maxValue = math.max(maxValue, math.max(point.billed, point.collected));
    }
    Offset at(int index, double value) {
      final x = points.length == 1 ? size.width / 2 : size.width * index / (points.length - 1);
      final y = size.height - (value / maxValue) * (size.height - 8) - 4;
      return Offset(x, y);
    }

    void line(double Function(({DateTime day, double billed, double collected}) point) pick, Color color) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final offset = at(i, pick(points[i]));
        if (i == 0) {
          path.moveTo(offset.dx, offset.dy);
        } else {
          path.lineTo(offset.dx, offset.dy);
        }
      }
      canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2);
    }

    line((point) => point.billed, const Color(0xFF2563EB));
    line((point) => point.collected, const Color(0xFF16A34A));
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) => oldDelegate.points != points;
}

class _PayCard extends StatelessWidget {
  const _PayCard({required this.bills});

  final List<_Bill> bills;

  @override
  Widget build(BuildContext context) {
    var cash = 0.0;
    var bank = 0.0;
    for (final bill in bills) {
      cash += bill.cash;
      bank += bill.bank;
    }
    final total = cash + bank;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE7EAF0))),
      child: Column(
        children: [
          const Align(alignment: Alignment.centerLeft, child: Text('Payment Method Breakdown', style: TextStyle(fontWeight: FontWeight.w800))),
          const SizedBox(height: 8),
          SizedBox(
            width: 140,
            height: 140,
            child: CustomPaint(
              painter: _DonutPainter(cash: cash, bank: bank),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Dot(color: const Color(0xFF2563EB), label: 'Cash${total == 0 ? '' : ' ${_inr(cash)}'}'),
              const SizedBox(width: 16),
              _Dot(color: const Color(0xFF22C55E), label: 'Bank Transfer${total == 0 ? '' : ' ${_inr(bank)}'}'),
            ],
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.cash, required this.bank});

  final double cash;
  final double bank;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.butt;
    final total = cash + bank;
    if (total <= 0) {
      paint.color = const Color(0xFFE7EAF0);
      canvas.drawArc(rect.deflate(16), 0, math.pi * 2, false, paint);
      return;
    }
    final cashSweep = (cash / total) * math.pi * 2;
    paint.color = const Color(0xFF2563EB);
    canvas.drawArc(rect.deflate(16), -math.pi / 2, cashSweep, false, paint);
    paint.color = const Color(0xFF22C55E);
    canvas.drawArc(rect.deflate(16), -math.pi / 2 + cashSweep, math.pi * 2 - cashSweep, false, paint);
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => oldDelegate.cash != cash || oldDelegate.bank != bank;
}

class _Tile {
  const _Tile(this.label, this.value, this.note, this.color, this.icon);

  final String label;
  final String value;
  final String note;
  final Color color;
  final IconData icon;
}

class _Stats {
  const _Stats({
    required this.count,
    required this.billed,
    required this.collected,
    required this.pending,
    required this.tax,
    required this.urdAmount,
    required this.urdCount,
    required this.paidCount,
    required this.pendingCount,
    required this.overdue,
    required this.cancelled,
  });

  final int count;
  final double billed;
  final double collected;
  final double pending;
  final double tax;
  final double urdAmount;
  final int urdCount;
  final int paidCount;
  final int pendingCount;
  final int overdue;
  final int cancelled;

  int get collectedPercent => billed <= 0 ? 0 : ((collected / billed) * 100).round();
  double get average => count == 0 ? 0 : billed / count;

  factory _Stats.of(List<_Bill> bills) {
    var billed = 0.0;
    var collected = 0.0;
    var pending = 0.0;
    var tax = 0.0;
    var urdAmount = 0.0;
    var urdCount = 0;
    var paidCount = 0;
    var pendingCount = 0;
    var overdue = 0;
    var cancelled = 0;
    for (final bill in bills) {
      billed += bill.amount;
      collected += bill.paid;
      pending += bill.balance;
      tax += bill.tax;
      if (bill.urd) {
        urdCount += 1;
        urdAmount += bill.urdAmount;
      }
      if (bill.paidUp) paidCount += 1;
      if (bill.pending) pendingCount += 1;
      if (bill.overdue) overdue += 1;
      if (bill.cancelled) cancelled += 1;
    }
    return _Stats(
      count: bills.length,
      billed: billed,
      collected: collected,
      pending: pending,
      tax: tax,
      urdAmount: urdAmount,
      urdCount: urdCount,
      paidCount: paidCount,
      pendingCount: pendingCount,
      overdue: overdue,
      cancelled: cancelled,
    );
  }
}

class _Item {
  const _Item({required this.name, required this.purity, required this.gross, required this.net, required this.rate, required this.amount});

  final String name;
  final String purity;
  final String gross;
  final String net;
  final String rate;
  final double amount;
}

class _Bill {
  const _Bill({
    required this.id,
    required this.number,
    required this.date,
    required this.branch,
    required this.customer,
    required this.mobile,
    required this.gst,
    required this.status,
    required this.kind,
    required this.amount,
    required this.paid,
    required this.balance,
    required this.tax,
    required this.urd,
    required this.urdAmount,
    required this.cash,
    required this.bank,
    required this.payMode,
    required this.itemCodes,
    required this.items,
  });

  final int id;
  final String number;

  String get key => id > 0 ? 'id:$id' : '$number|$dateLabel|$amount';
  final DateTime? date;
  final String branch;
  final String customer;
  final String mobile;
  final String gst;
  final String status;
  final String kind;
  final double amount;
  final double paid;
  final double balance;
  final double tax;
  final bool urd;
  final double urdAmount;
  final double cash;
  final double bank;
  final String payMode;
  final String itemCodes;
  final List<_Item> items;

  bool get cancelled => status.toLowerCase().contains('cancel');
  bool get paidUp => !cancelled && balance <= 0.009;
  bool get pending => !cancelled && balance > 0.009;
  bool get overdue {
    if (!pending || date == null) return false;
    return date!.isBefore(DateTime.now().subtract(const Duration(days: 30)));
  }

  String get dateLabel {
    final value = date;
    if (value == null) return '-';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${value.day.toString().padLeft(2, '0')} ${months[value.month - 1]} ${value.year}';
  }

  factory _Bill.from(Map<String, dynamic> json) {
    final customer = json['Customer'];
    final customerMap = customer is Map ? Map<String, dynamic>.from(customer) : const <String, dynamic>{};
    final first = _text(customerMap['FirstName'] ?? json['FirstName']);
    final last = _text(customerMap['LastName'] ?? json['LastName']);
    final name = '$first $last'.trim();
    final rawItems = json['InvoiceItem'];
    final items = <_Item>[];
    final codes = <String>[];
    var purchase = 0.0;
    var oldGold = false;
    if (rawItems is List) {
      for (final entry in rawItems.whereType<Map>()) {
        final row = Map<String, dynamic>.from(entry);
        final code = _text(row['ItemCode']);
        final product = _text(row['ProductName']);
        final category = _text(row['CategoryName']);
        final label = code.isNotEmpty ? code : (product.isNotEmpty ? product : category);
        if (label.isNotEmpty) codes.add(label);
        final billType = _text(row['BillType']).toLowerCase();
        if (billType == 'purchase' || row['OldGoldPurchase'] == true || category.toLowerCase().contains('old ')) {
          oldGold = true;
          purchase += _num(row['TotalItemAmount'] ?? row['Amount']);
        }
        items.add(
          _Item(
            name: label.isEmpty ? 'Item' : label,
            purity: _text(row['Purity']),
            gross: '${_text(row['GrossWt']).isEmpty ? '0' : _text(row['GrossWt'])}g',
            net: '${_text(row['NetWt']).isEmpty ? '0' : _text(row['NetWt'])}g',
            rate: _inr(_num(row['MetalRate'])),
            amount: _num(row['TotalItemAmount'] ?? row['Amount']),
          ),
        );
      }
    }
    var cash = 0.0;
    var bank = 0.0;
    final modes = <String>{};
    final payments = json['Payments'];
    if (payments is List) {
      for (final entry in payments.whereType<Map>()) {
        final row = Map<String, dynamic>.from(entry);
        final mode = _text(row['PaymentModeType']);
        if (mode.isNotEmpty) modes.add(mode);
        final amount = _num(row['Amount']);
        if (mode.toLowerCase() == 'cash') {
          cash += amount;
        } else if (mode.isNotEmpty) {
          bank += amount;
        }
      }
    }
    final urdAmount = _num(json['UrdAmt']);
    final urdWeight = _num(json['UrdWt']);
    return _Bill(
      id: int.tryParse(_text(json['Id'])) ?? 0,
      number: _text(json['InvoiceNo']).isEmpty ? '${json['Id'] ?? ''}' : _text(json['InvoiceNo']),
      date: DateTime.tryParse(_text(json['InvoiceDate'])),
      branch: _text(json['BranchName']),
      customer: name.isEmpty ? 'Customer' : name,
      mobile: _text(customerMap['Mobile'] ?? json['Mobile']),
      gst: _text(customerMap['GstNo']),
      status: _text(json['InvoiceStatus']).isEmpty ? 'Invoice' : _text(json['InvoiceStatus']),
      kind: _text(json['SaleType']).isEmpty ? _text(json['BillType']) : _text(json['SaleType']),
      amount: _num(json['TotalAmount']),
      paid: _num(json['TotalPaidAmount'] ?? json['ReceivedAmount']),
      balance: _num(json['BalanceAmount'] ?? json['BalanceAmt']),
      tax: _num(json['TotalGSTAmount'] ?? json['TaxAmount']),
      urd: oldGold || urdAmount > 0 || urdWeight > 0,
      urdAmount: urdAmount > 0 ? urdAmount : purchase,
      cash: cash,
      bank: bank,
      payMode: modes.join(', '),
      itemCodes: codes.join(' '),
      items: items,
    );
  }
}

String _text(Object? value) => '${value ?? ''}'.trim();

double _num(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(_text(value).replaceAll(',', '')) ?? 0;
}

String _day(DateTime value) => '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

String _inr(num value) {
  final negative = value < 0;
  final fixed = value.abs().toStringAsFixed(2);
  final split = fixed.split('.');
  final digits = split[0];
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final fromEnd = digits.length - i;
    if (i > 0 && (fromEnd == 3 || (fromEnd > 3 && (fromEnd - 3).isEven))) buffer.write(',');
    buffer.write(digits[i]);
  }
  return '${negative ? '-' : ''}₹$buffer.${split[1]}';
}
