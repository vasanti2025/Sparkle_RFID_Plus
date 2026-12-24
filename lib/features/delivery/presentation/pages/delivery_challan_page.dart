import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/delivery_challan_api.dart';
import '../../data/page_layout.dart';
import 'delivery_challan_form_page.dart';
import '../challan_print.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/locale/oq_text.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../../../core/utils/list_fields.dart';
import '../../../../core/utils/record_time.dart';
import '../../../../core/widgets/item_thumb.dart';
import '../../../../core/widgets/list_field_sheet.dart';
import '../../../../core/widgets/skeleton_list.dart';

class DeliveryChallanPage extends StatefulWidget {
  const DeliveryChallanPage({super.key});

  @override
  State<DeliveryChallanPage> createState() => _DeliveryChallanPageState();
}

class _DeliveryChallanPageState extends State<DeliveryChallanPage> {
  final _search = TextEditingController();
  var _loading = true;
  String? _error;
  static const _fieldPref = 'delivery_challan_list_fields';
  static const _shownOnCard = {
    'customername',
    'customer',
    'challanno',
    'challannumber',
    'deliverychallanno',
    'date',
    'challandate',
    'deliverydate',
  };

  List<ChallanRecord> _rows = const [];
  List<PageControl> _listColumns = const [];
  Set<String> _fieldKeys = const {};
  var _fieldsReady = false;

  @override
  void initState() {
    super.initState();
    _load();
    if (AppSession.clientCode.isNotEmpty) {
      unawaited(Injection.quotations.warmLabeledStock(AppSession.clientCode, () {
        if (mounted) setState(() {});
      }));
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await DeliveryChallanApi().load();
      final modules = await PageLayoutApi().load();
      final columns = [
        for (final module in modules)
          for (final control in module.controls)
            if (control.place == 'list' && !control.hidden) control,
      ]..sort((a, b) => a.priority.compareTo(b.priority));
      if (!_fieldsReady) {
        final defaults = {
          for (final column in columns)
            if (!_isActionColumn(column)) column.key,
        };
        _fieldKeys = await ListFieldChoice.read(_fieldPref, defaults);
        _fieldsReady = true;
      }
      rows.sort((a, b) {
        final byDate = recordTime(b.date).compareTo(recordTime(a.date));
        if (byDate != 0) return byDate;
        return b.id.compareTo(a.id);
      });
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _listColumns = columns;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error'.replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  List<ChallanRecord> get _shown {
    final needle = _search.text.trim().toLowerCase();
    if (needle.isEmpty) return _rows;
    return _rows
        .where(
          (row) =>
              row.number.toLowerCase().contains(needle) ||
              row.customer.toLowerCase().contains(needle),
        )
        .toList();
  }

  Future<void> _openForm({ChallanRecord? row}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DeliveryChallanFormPage(
          challanId: row?.id ?? 0,
          challanNo: row?.number ?? '',
          customerName: row?.customer ?? '',
          editing: row != null,
          fields: row?.fields ?? const {},
          lines: row?.items ?? const [],
        ),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _print(ChallanRecord row) async {
    try {
      final full = await ensureFullChallan(row);
      if (!mounted) return;
      if (full.items.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No items available to print')),
        );
        return;
      }
      final companyName = await loadChallanCompanyName();
      if (!mounted) return;
      await showChallanPrintDialog(
        context,
        data: challanPrintDataFromRecord(full),
        companyName: companyName,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error'.replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _shown;
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9F7),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: AppHaptics.press(() => Navigator.of(context).maybePop()),
                    icon: const Icon(Icons.arrow_back, size: 21, color: Color(0xFF20201E)),
                  ),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Delivery challan',
                          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: Color(0xFF20201E), letterSpacing: -0.7),
                        ),
                        SizedBox(height: 4),
                        Text('All challans', style: TextStyle(fontSize: 10, color: Color(0xFF787166))),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('List fields'),
                    onPressed: AppHaptics.press(_chooseFields),
                    icon: const Icon(Icons.tune, size: 20, color: Color(0xFF20201E)),
                  ),
                  IconButton(onPressed: AppHaptics.press(_load), icon: const Icon(Icons.refresh, size: 20, color: Color(0xFF20201E))),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search challan or customer',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_error != null && rows.isEmpty)
                    _center(_error!, onRetry: _load)
                  else if (_loading && rows.isEmpty)
                    const SkeletonList(count: 4, shrinkWrap: true, padding: EdgeInsets.zero)
                  else if (rows.isEmpty)
                    _center('No challans found')
                  else
                    for (final row in rows) _card(row),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE7E2D8))),
              ),
              child: FilledButton.icon(
                onPressed: AppHaptics.press(() => _openForm()),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New challan'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF20201E),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Map<String, String> _values(ChallanRecord row) {
    final values = Map<String, String>.from(row.fields);
    for (final column in _listColumns) {
      if (_isActionColumn(column)) continue;
      if (listFieldValue(values, column.key).isNotEmpty) continue;
      final name = '${column.key} ${column.label}'.toLowerCase();
      final filled = name.contains('customer')
          ? row.customer
          : name.contains('date')
          ? row.date
          : name.contains('challan')
          ? row.number
          : '';
      if (filled.isNotEmpty) values[column.key] = filled;
    }
    return values;
  }

  List<(String, String)> get _challanColumns {
    final labels = {for (final column in _listColumns) column.key: column.label};
    return listFieldColumns(
      [
        for (final row in _rows) _values(row),
        {for (final column in _listColumns) if (!_isActionColumn(column)) column.key: ''},
      ],
      labels: labels,
      prefer: [for (final column in _listColumns) if (!_isActionColumn(column)) column.key],
    );
  }

  Future<void> _chooseFields() async {
    final chosen = await ListFieldChoice.show(context, columns: _challanColumns, selected: _fieldKeys);
    if (chosen == null || !mounted) return;
    setState(() => _fieldKeys = chosen);
    await ListFieldChoice.write(_fieldPref, chosen);
  }

  Widget _card(ChallanRecord row) {
    final extras = selectedListFields(
      columns: _challanColumns,
      selected: _fieldKeys,
      values: _values(row),
      hiddenOnCard: _shownOnCard,
    );
    final customer = row.customer.isEmpty ? 'Challan' : row.customer;
    final when = row.date.isEmpty ? row.number : '${row.number} · ${row.date}';
    final image = preferImage(
      preferImage(namedImage(row.fields), imageIn(row.items)),
      Injection.quotations.labeledStockImage(
        AppSession.clientCode,
        [...stockLookupCodes([row.fields]), ...stockLookupCodes(row.items)],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.fromLTRB(15, 8, 6, 12),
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
              if (image.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ItemThumb(name: customer, image: image),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: InkWell(
                  onTap: AppHaptics.press(() => _openForm(row: row)),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(customer, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF20201E))),
                        const SizedBox(height: 4),
                        Text(when, style: const TextStyle(fontSize: 10, color: Color(0xFF7B7467), height: 1.7)),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Print',
                onPressed: AppHaptics.press(() => _print(row)),
                icon: const Icon(Icons.print, size: 18),
              ),
            ],
          ),
          if (extras.isNotEmpty) ...[
            const Divider(height: 16, color: Color(0xFFEEE9DF)),
            ListFieldBits(fields: extras),
          ],
        ],
      ),
    );
  }
}

bool _isActionColumn(PageControl column) {
  return column.isAction || column.key == 'actions' || column.label.toLowerCase() == 'actions';
}

Widget _center(String message, {VoidCallback? onRetry}) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            TextButton(onPressed: AppHaptics.press(onRetry), child: const Text('Try again')),
          ],
        ],
      ),
    ),
  );
}

