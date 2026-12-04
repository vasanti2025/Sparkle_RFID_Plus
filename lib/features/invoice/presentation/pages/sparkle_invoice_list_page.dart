import 'package:flutter/material.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/session/app_session.dart';
import '../../../delivery/data/page_layout.dart';
import '../../data/invoice_api.dart';
import '../../data/invoice_layout.dart';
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
  static const _pageSize = 25;
  var _loading = true;
  var _loadingMore = false;
  var _page = 1;
  var _hasMore = false;
  int? _deletingId;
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
      final rows = await _api.list(pageNumber: 1, pageSize: _pageSize);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _page = 1;
        _hasMore = rows.length >= _pageSize;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ServerException ? error.message : 'Invoices could not be loaded';
      });
    }
  }

  Future<void> _more() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final next = _page + 1;
    try {
      final rows = await _api.list(pageNumber: next, pageSize: _pageSize);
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
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true) return;
    setState(() => _deletingId = id);
    try {
      await _api.delete(id);
      if (!mounted) return;
      setState(() {
        _rows = [for (final row in _rows) if (_id(row) != id) row];
        _deletingId = null;
      });
      await _load(silent: true);
    } catch (error) {
      if (!mounted) return;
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
      ),
      body: Column(
        children: [
          if (_showAction('search'))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: InvoiceBox(
                label: _action('search')?.label ?? 'Search',
                controller: _query,
                hint: _action('search')?.placeholder.isNotEmpty == true ? _action('search')!.placeholder : 'Invoice no or customer',
                onChanged: (_) => setState(() {}),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: InvoiceColors.title))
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
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                            itemCount: rows.length + (_loadingMore ? 1 : 0),
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              if (index >= rows.length) {
                                return const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Center(child: CircularProgressIndicator(color: InvoiceColors.title)),
                                );
                              }
                              return _CardEntrance(key: ValueKey(_id(rows[index])), index: index, child: _tile(rows[index]));
                            },
                          ),
                        ),
                      ),
          ),
        ],
      ),
      bottomNavigationBar: _showAction('create')
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: invoicePrimaryButton(),
                  onPressed: () => _open(),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(_action('create')?.label ?? 'Create invoice'),
                ),
              ),
            )
          : null,
    );
  }

  List<PageControl> get _columns {
    return [
      for (final control in invoiceControlsIn(_controls, 'invoicelist'))
        if (control.key != 'search' && control.key != 'create' && control.key != 'edit' && control.key != 'delete') control,
    ];
  }

  PageControl? _action(String key) {
    for (final control in invoiceControlsIn(_controls, 'invoicelist')) {
      if (control.key == key) return control;
    }
    return null;
  }

  bool get _usingLayout => invoiceControlsIn(_controls, 'invoicelist').isNotEmpty;

  bool _showAction(String key) => !_usingLayout || _action(key) != null;

  List<_ListField> get _cardFields {
    if (!_usingLayout) return _listFields;
    return [for (final control in _columns) _asField(control)];
  }

  _ListField _asField(PageControl control) {
    return _ListField(
      control.label,
      [control.key, ...?invoiceListAliases[control.key]],
      invoiceListKind(control.key, control.type),
    );
  }

  Widget _tile(Map<String, dynamic> row) {
    final id = _id(row);
    final busy = _deletingId == id;
    final columns = _cardFields;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(color: Color(0x1F1B1714), blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: Column(
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            onTap: id == 0 ? null : () => _details(id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
              child: Column(
                children: [
                  for (var index = 0; index < columns.length; index += 4)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var slot = 0; slot < 4; slot++) ...[
                            if (slot > 0) const SizedBox(width: 8),
                            Expanded(
                              child: index + slot < columns.length ? _field(row, columns[index + slot]) : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_showAction('edit') || _showAction('delete')) const Divider(height: 1),
          if (_showAction('edit') || _showAction('delete'))
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_showAction('edit'))
                TextButton.icon(
                  onPressed: id == 0 || busy ? null : () => _open(id: id),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(_action('edit')?.label ?? 'Edit'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
              if (_showAction('delete'))
                TextButton.icon(
                  onPressed: id == 0 || busy ? null : () => _delete(id),
                  icon: busy
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.delete_outline, size: 16),
                  label: Text(_action('delete')?.label ?? 'Delete'),
                  style: TextButton.styleFrom(
                    foregroundColor: InvoiceColors.danger,
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
            ],
          ),
        ],
        ),
      ),
    );
  }

  Widget _field(Map<String, dynamic> row, _ListField field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(field.label, style: const TextStyle(fontSize: 10, height: 1.1, color: InvoiceColors.muted)),
        Text(
          _value(row, field),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w700, color: InvoiceColors.ink),
        ),
      ],
    );
  }

  String _value(Map<String, dynamic> row, _ListField field) {
    final direct = _firstText(row, field.keys);
    if (direct != null) return _format(direct, field.kind);
    if (field.kind == 'wt' || field.kind == 'money') {
      final sum = _sumItems(row, field.keys);
      if (sum != null) return field.kind == 'wt' ? grams(sum) : money(sum);
    } else {
      final joined = _joinItems(row, field.keys);
      if (joined != null) return field.kind == 'date' ? _date(joined) : joined;
    }
    return '-';
  }

  String _format(String text, String kind) {
    if (kind == 'date') return _date(text);
    if (kind == 'text') return text;
    final number = double.tryParse(text.replaceAll(',', ''));
    if (number == null) return text;
    return kind == 'wt' ? grams(number) : money(number);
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

  double? _sumItems(Map<String, dynamic> row, List<String> keys) {
    final items = _items(row);
    if (items.isEmpty) return null;
    var total = 0.0;
    var found = false;
    for (final item in items) {
      final text = _firstText(item, keys);
      final number = double.tryParse(text?.replaceAll(',', '') ?? '');
      if (number == null) continue;
      total += number;
      found = true;
    }
    return found ? total : null;
  }

  String? _joinItems(Map<String, dynamic> row, List<String> keys) {
    final values = <String>[];
    for (final item in _items(row)) {
      final text = _firstText(item, keys);
      if (text == null || values.contains(text)) continue;
      values.add(text);
    }
    if (values.isEmpty) return null;
    return values.join(', ');
  }

  List<Map<String, dynamic>> _items(Map<String, dynamic> row) {
    for (final key in const ['InvoiceItem', 'InvoiceItems', 'Items', 'skus']) {
      final raw = row[key];
      if (raw is! List) continue;
      return [for (final item in raw) if (item is Map) Map<String, dynamic>.from(item)];
    }
    return const [];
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

class _ListField {
  const _ListField(this.label, this.keys, this.kind);

  final String label;
  final List<String> keys;
  final String kind;
}

const _listFields = [
  _ListField('Voucher No', ['InvoiceNo', 'InvoiceNumber', 'VoucherNo'], 'text'),
  _ListField('Invoice Date', ['InvoiceDate', 'Date'], 'date'),
  _ListField('Branch', ['BranchName', 'Branch'], 'text'),
  _ListField('URD No', ['URDNo', 'UrdNo', 'URDNumber'], 'text'),
  _ListField('Item Code', ['ItemCode', 'ItemCodes', 'Itemcode'], 'text'),
  _ListField('Customer Name', ['CustomerName', 'Customer', 'customerName'], 'text'),
  _ListField('Gross Wt', ['GrossWt', 'TotalGrossWt', 'TotalGrossWeight'], 'wt'),
  _ListField('Net Wt', ['NetWt', 'TotalNetWt', 'TotalNetWeight'], 'wt'),
  _ListField('F+W Wt', ['FineWastageWt', 'TotalFineWastageWt', 'TotalFineWastageWeight', 'FinePlusWastageWt', 'FWWt'], 'wt'),
  _ListField('Invoice Amount', ['InvoiceAmount', 'TotalAmount', 'TotalTaxableAmount'], 'money'),
  _ListField('Tax Amount', ['TaxAmount', 'TotalGst', 'GSTAmount', 'TotalGSTAmount'], 'money'),
  _ListField('Net Amount', ['NetAmount', 'TotalBillAmount', 'TotalNetAmount'], 'money'),
  _ListField('Paid Amount', ['PaidAmount', 'TotalPaidAmount', 'ReceivedAmount'], 'money'),
  _ListField('Paid Metal', ['PaidMetal', 'TotalPaidMetal'], 'wt'),
  _ListField('Balance Amount', ['BalanceAmount', 'TotalBalanceAmount', 'BalanceAmt'], 'money'),
];
