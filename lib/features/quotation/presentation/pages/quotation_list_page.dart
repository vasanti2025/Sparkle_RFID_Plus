import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/locale/oq_text.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/result.dart';
import '../../domain/entities/customer_record.dart';
import '../../domain/entities/quotation_detail.dart';
import '../../domain/entities/quotation_summary.dart';
import '../quotation_output.dart';
import 'pos_quotation_page.dart';
import 'sparkle_quotation_page.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../../../core/widgets/skeleton_list.dart';

class QuotationListPage extends StatefulWidget {
  const QuotationListPage({super.key});

  @override
  State<QuotationListPage> createState() => _QuotationListPageState();
}

class _QuotationListPageState extends State<QuotationListPage> {
  final TextEditingController _search = TextEditingController();
  List<QuotationSummary> _rows = const [];
  var _waitingForFirst = true;
  String? _error;
  var _opening = false;

  String get _clientCode => AppSession.clientCode;

  @override
  void initState() {
    super.initState();
    final cached = Injection.quotations.quotationsMatching(_clientCode, '');
    if (cached.isNotEmpty) {
      _rows = cached;
      _waitingForFirst = false;
    }
    _load(refresh: true);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _load({bool refresh = false}) {
    if (_clientCode.isEmpty) {
      setState(() {
        _waitingForFirst = false;
        _error = tr('Sign in to load quotations.');
      });
      return;
    }
    Injection.quotations
        .warmQuotations(_clientCode, _showRows, refresh: refresh)
        .catchError((_) {
          if (!mounted || _rows.isNotEmpty) return;
          setState(() {
            _waitingForFirst = false;
            _error = tr('Quotations could not be loaded.');
          });
        });
  }

  void _showRows() {
    if (!mounted) return;
    setState(() {
      _rows = Injection.quotations.quotationsMatching(_clientCode, _search.text);
      _waitingForFirst = false;
      _error = null;
    });
  }

  Future<void> _openForm({QuotationDetail? detail}) async {
    final page = Injection.settings.enablePos
        ? PosQuotationPage(detail: detail)
        : SparkleQuotationPage(detail: detail);
    final saved = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => page),
    );
    if (!mounted || saved == null || saved.isEmpty) return;
    _load(refresh: true);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(saved)));
  }

  Future<void> _print(QuotationSummary row) async {
    if (_opening || row.id == 0) return;
    final choice = await askPrintChoice(context);
    if (choice == null || !mounted) return;
    setState(() => _opening = true);
    final result = await Injection.quotations.loadQuotation(
      clientCode: _clientCode,
      id: row.id,
    );
    if (!mounted) return;
    setState(() => _opening = false);
    if (result case Error(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure.message)));
      return;
    }
    final loaded = (result as Success<QuotationDetail>).data;
    final detail = loaded.customer.name.trim().isNotEmpty
        ? loaded
        : QuotationDetail(
            id: loaded.id,
            number: loaded.number,
            customer: CustomerRecord(
              id: loaded.customer.id,
              name: row.customerName,
              mobile: loaded.customer.mobile,
              email: loaded.customer.email,
            ),
            items: loaded.items,
            gstApplied: loaded.gstApplied,
            source: loaded.source,
          );
    final company = await Injection.quotations.companyProfile(_clientCode);
    if (!mounted) return;
    final profile = company is Success<({String name, String address, String gst})>
        ? company.data
        : (name: '', address: '', gst: '');
    final copy = PrintCopy(
      detail: detail,
      companyName: profile.name,
      companyAddress: profile.address,
      gstNumber: profile.gst,
      gstFraction: detail.gstApplied ? 0.03 : 0,
    );
    try {
      if (choice == 'pdf') {
        await printQuotationPdf(copy);
      } else {
        await printQuotationOnPos(copy);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Quotation sent to the POS printer'))),
        );
      }
    } catch (error) {
      if (!mounted) return;
      final message = '$error'.replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _delete(QuotationSummary row) async {
    if (_opening || row.id == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => oqDirection(AlertDialog(
        title: Text(tr('Delete quotation')),
        content: Text('${tr('Delete quotation')} ${row.number.isEmpty ? row.id : row.number}?'),
        actions: [
          TextButton(onPressed: AppHaptics.press(() => Navigator.pop(context, false)), child: Text(tr('Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB42318)),
            onPressed: AppHaptics.press(() => Navigator.pop(context, true)),
            child: Text(tr('Delete')),
          ),
        ],
      )),
    );
    if (confirmed != true || !mounted) return;
    final result = await Injection.quotations.deleteQuotation(
      clientCode: _clientCode,
      id: row.id,
    );
    if (!mounted) return;
    switch (result) {
      case Success():
        _showRows();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Quotation deleted'))),
        );
      case Error(:final failure):
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _edit(QuotationSummary row) async {
    if (_opening || row.id == 0) return;
    setState(() => _opening = true);
    final result = await Injection.quotations.loadQuotation(
      clientCode: _clientCode,
      id: row.id,
    );
    if (!mounted) return;
    setState(() => _opening = false);
    switch (result) {
      case Success(:final data):
        await _openForm(detail: data);
      case Error(:final failure):
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  String _listDate(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return '';
    final head = text.length >= 10 ? text.substring(0, 10) : text;
    final parts = head.split('-');
    if (parts.length != 3) return text;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final month = int.tryParse(parts[1]) ?? 0;
    final day = int.tryParse(parts[2]) ?? 0;
    if (month < 1 || month > 12 || day < 1) return text;
    return '$day ${months[month - 1]} ${parts[0]}';
  }

  String _weight(String raw) {
    final value = double.tryParse(raw.trim());
    if (value == null) return raw.trim().isEmpty ? '—' : raw.trim();
    return value.toStringAsFixed(3);
  }

  Widget _card(QuotationSummary row) {
    final number = row.number.isEmpty ? '${row.id}' : row.number;
    final customer = row.customerName.isEmpty ? '—' : row.customerName;
    final when = _listDate(row.date);
    final branch = row.branch.trim().isEmpty ? '—' : row.branch.trim();
    final pieces = row.pieces;
    final gross = _weight(row.gross);
    final net = _weight(row.net);
    final amount = row.amount.trim();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 11),
      padding: const EdgeInsets.fromLTRB(15, 8, 4, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2DDD1)),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        customer,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.charcoal),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        number,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF85652C)),
                      ),
                      Text(
                        when.isEmpty ? branch : '$when · $branch',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF7B7467), height: 1.6),
                      ),
                    ],
                  ),
                ),
              ),
              _actionRow(row),
            ],
          ),
          const Divider(height: 16, color: Color(0xFFEEE9DF)),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$pieces ${pieces == 1 ? tr('piece') : tr('pieces')}'
                  ' · ${tr('Gross')} $gross g'
                  '${net == '—' ? '' : ' · ${tr('Net weight')} $net g'}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF685F4E)),
                ),
              ),
              if (amount.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Text(
                    amount,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF685F4E)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _action(IconData icon, Color color, String tip, VoidCallback onTap) {
    return IconButton(
      tooltip: tip,
      onPressed: AppHaptics.press(onTap),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        minimumSize: const Size(32, 32),
        fixedSize: const Size(32, 32),
        maximumSize: const Size(32, 32),
      ),
      icon: Icon(icon, color: color, size: 18),
    );
  }

  Widget _actionRow(QuotationSummary row) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _action(Icons.edit, Colors.blue, tr('Edit'), () => _edit(row)),
        _action(Icons.delete, const Color(0xFFB42318), tr('Delete'), () => _delete(row)),
        _action(Icons.print, const Color(0xFF1B7F3A), tr('Print'), () => _print(row)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return OrderQuotationScope(
      child: Scaffold(
      backgroundColor: AppColors.homeSurface,
      appBar: AppBar(
        backgroundColor: AppColors.charcoal,
        foregroundColor: Colors.white,
        title: Text(tr('Quotations')),
        actions: [
          const LanguageButton(light: true),
          IconButton(
            onPressed: AppHaptics.press(() => _openForm()),
            icon: const Icon(Icons.add),
            tooltip: tr('New quotation'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => _showRows(),
              decoration: InputDecoration(
                hintText: tr('Search quotation or customer'),
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!, style: const TextStyle(color: AppColors.goldText)),
            ),
          Expanded(
            child: _waitingForFirst && _rows.isEmpty
                ? const SkeletonList()
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 4, bottom: 16),
                    itemCount: _rows.length,
                    itemBuilder: (context, index) => _card(_rows[index]),
                  ),
          ),
        ],
      ),
    ),
    );
  }
}
