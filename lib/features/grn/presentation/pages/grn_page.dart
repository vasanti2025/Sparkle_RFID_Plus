import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/locale/feature_strings.dart';
import '../../../../core/locale/oq_text.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/item_thumb.dart';
import '../../../../core/widgets/skeleton_list.dart';
import '../../../../core/utils/result.dart';
import '../../../quotation/domain/entities/quotation_field.dart';
import '../../../quotation/domain/entities/stock_item.dart';
import '../../../quotation/presentation/widgets/quotation_items_popup.dart';
import '../../../quotation/presentation/quotation_output.dart';
import '../../data/grn_api.dart';
import '../../domain/grn_math.dart';
import '../../data/grn_static_fields.dart';
import '../grn_print.dart';
import 'add_vendor_page.dart';
import '../../../../core/theme/app_haptics.dart';

class GrnPage extends StatefulWidget {
  const GrnPage({super.key});

  @override
  State<GrnPage> createState() => _GrnPageState();
}

class _GrnPageState extends State<GrnPage> {
  static const _surface = Color(0xFFFAF9F7);
  static const _ink = Color(0xFF20201E);
  static const _headLine = Color(0xFFE8E3D9);
  static const _line = Color(0xFFE3DDD1);
  static const _muted = Color(0xFF6D6B66);
  static const _gold = Color(0xFF85652C);
  static const _searchLine = Color(0xFFDAD5CA);
  static const _searchIcon = Color(0xFF8C7B57);
  static const _note = Color(0xFF817866);

  static const _cardKeyPref = 'grn_list_card_fields';
  static const _defaultCardKeys = <String>[
    'VendorName',
    'PurchaseDate',
    'LotNumber',
    'TotalNetAmount',
    'Quantity',
    'TotalGrossWt',
    'TotalNetWt',
  ];
  static const _headerKeys = <String>{'VendorName', 'PurchaseDate', 'LotNumber'};

  final _api = GrnApi();
  final _query = TextEditingController();
  List<GrnListRow> _rows = const [];
  Set<String> _cardKeys = _defaultCardKeys.toSet();
  var _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCardKeys();
    _load();
    if (AppSession.clientCode.isNotEmpty) {
      unawaited(Injection.quotations.warmLabeledStock(AppSession.clientCode, () {
        if (mounted) setState(() {});
      }));
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadCardKeys() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_cardKeyPref);
    if (!mounted || saved == null) return;
    final known = {for (final column in grnListColumns) column.$1};
    setState(() => _cardKeys = saved.where(known.contains).toSet());
  }

  Future<void> _saveCardKeys(Set<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_cardKeyPref, [for (final column in grnListColumns) if (keys.contains(column.$1)) column.$1]);
  }

  Future<void> _chooseFields() async {
    final draft = Set<String>.from(_cardKeys);
    final chosen = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheet) {
            final height = MediaQuery.sizeOf(context).height * 0.72;
            return SafeArea(
              child: SizedBox(
                height: height,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(tr('List fields'), style: _gText(size: 16, weight: FontWeight.w600)),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close, size: 20, color: _ink),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          tr('Tick the fields to show on each GRN card.'),
                          style: _gText(size: 11, color: _muted),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final column in grnListColumns)
                            CheckboxListTile(
                              value: draft.contains(column.$1),
                              dense: true,
                              activeColor: _gold,
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                              title: Text(tr(column.$2), style: _gText(size: 13)),
                              onChanged: (on) {
                                setSheet(() {
                                  if (on == true) {
                                    draft.add(column.$1);
                                  } else {
                                    draft.remove(column.$1);
                                  }
                                });
                              },
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      child: FilledButton(
                        onPressed: () => Navigator.pop(sheetContext, Set<String>.from(draft)),
                        style: FilledButton.styleFrom(
                          backgroundColor: _ink,
                          foregroundColor: AppColors.white,
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(tr('Show selected')),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (chosen == null || !mounted) return;
    setState(() => _cardKeys = chosen);
    await _saveCardKeys(chosen);
  }

  Future<void> _load() async {
    final clientCode = AppSession.clientCode;
    if (clientCode.isEmpty) {
      setState(() {
        _loading = false;
        _error = tx('signInForGrn', AppStrings.signInForGrn);
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final branches = await Injection.quotations.loadBranches(clientCode);
      final branchRows = switch (branches) {
        Success(:final data) => data,
        Error() => <({int id, String name})>[],
      };
      var branchId = AppSession.branchId;
      final known = branchRows.any((branch) => branch.id == branchId);
      if (branchId <= 0 || !known) {
        branchId = branchRows.isEmpty ? branchId : branchRows.first.id;
      }
      final rows = await _api.list(clientCode: clientCode, branchId: branchId);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ServerException ? error.message : 'GRN list could not be loaded.';
      });
    }
  }

  List<GrnListRow> get _visible {
    final query = _query.text.trim().toLowerCase();
    if (query.isEmpty) return _rows;
    return _rows.where((row) {
      if ('${row.id}'.contains(query)) return true;
      for (final value in row.values.values) {
        if (value.toLowerCase().contains(query)) return true;
      }
      return false;
    }).toList();
  }

  Future<void> _open({int id = 0}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => GrnEditorPage(id: id)),
    );
    if (saved != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(id > 0 ? tx('grnUpdated', AppStrings.grnUpdated) : tx('grnSaved', AppStrings.grnSaved))),
    );
    _load();
  }

  void _view(GrnListRow row) {
    final vendor = _plain(row, 'VendorName');
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GrnViewPage(
          title: vendor.isEmpty ? 'GRN ${row.id}' : vendor,
          lines: _viewLines(row),
        ),
      ),
    );
  }

  void _actions(GrnListRow row) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surface,
      barrierColor: const Color(0x70151410),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(23)),
      ),
      builder: (sheetContext) {
        return oqDirection(Padding(
          padding: const EdgeInsets.fromLTRB(22, 11, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 33,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xFFD3CFC6), borderRadius: BorderRadius.circular(3)),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(tx('grnActions', AppStrings.grnActions), style: _gText(size: 20, weight: FontWeight.w600, letterSpacing: -0.6)),
              ),
              _menu(tx('printGrn', AppStrings.printGrn), () {
                Navigator.pop(sheetContext);
                _print(row);
              }),
              _menu(tx('edit', AppStrings.edit), () {
                Navigator.pop(sheetContext);
                _open(id: row.id);
              }),
              _menu(tx('deleteGrn', AppStrings.deleteGrn), () {
                Navigator.pop(sheetContext);
                _delete(row);
              }),
            ],
          ),
        ));
      },
    );
  }

  Widget _menu(String label, VoidCallback onTap) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: _gText(size: 15, weight: FontWeight.w600)),
      trailing: const Icon(Icons.chevron_right, color: Color(0xFF917C53)),
      onTap: onTap,
    );
  }

  Future<void> _print(GrnListRow row) async {
    final choice = await askPrintChoice(context, title: tx('printGrn', AppStrings.printGrn));
    if (choice == null || !mounted) return;
    try {
      var items = const <StockItem>[];
      var header = const <String, dynamic>{};
      try {
        final loaded = await _api.load(clientCode: AppSession.clientCode, id: row.id);
        items = loaded.items;
        header = loaded.header;
      } catch (_) {}
      final company = await Injection.quotations.companyProfile(AppSession.clientCode);
      if (!mounted) return;
      final profile = company is Success<({String name, String address, String gst})>
          ? company.data
          : (name: '', address: '', gst: '');
      final values = Map<String, String>.from(row.values);
      header.forEach((key, value) {
        if (value == null || value is Map || value is List) return;
        final text = '$value'.trim();
        if (text.isEmpty || text == 'null') return;
        values.putIfAbsent(key, () => text);
      });
      final copy = GrnPrintCopy(
        companyName: profile.name,
        companyAddress: profile.address,
        gstNumber: profile.gst,
        vendor: _plain(row, 'VendorName'),
        number: _plain(row, 'InvoiceNo'),
        date: _listDate(_plain(row, 'PurchaseDate')),
        lot: _plain(row, 'LotNumber'),
        bill: _money(_bill(row)),
        pieces: _plain(row, 'Quantity'),
        gross: _weight(_plain(row, 'TotalGrossWt')),
        net: _weight(_plain(row, 'TotalNetWt')),
        fields: _viewLines(row),
        items: items,
        values: values,
      );
      if (choice == 'pdf') {
        await printGrnPdf(copy);
      } else {
        await printGrnOnPos(copy);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('GRN sent to the POS printer'))));
      }
    } catch (error) {
      if (!mounted) return;
      final message = error is ServerException ? error.message : '$error'.replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _delete(GrnListRow row) async {
    final number = _plain(row, 'InvoiceNo');
    final vendor = _plain(row, 'VendorName');
    final label = number.isEmpty ? (vendor.isEmpty ? '${row.id}' : vendor) : number;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => oqDirection(AlertDialog(
        title: Text(tx('deleteGrn', AppStrings.deleteGrn)),
        content: Text('${tx('deleteGrnAsk', AppStrings.deleteGrnAsk)} $label'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB42318)),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tx('delete', AppStrings.delete)),
          ),
        ],
      )),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _api.delete(clientCode: AppSession.clientCode, id: row.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('grnDeleted', AppStrings.grnDeleted))));
      _load();
    } catch (error) {
      if (!mounted) return;
      final message = error is ServerException ? error.message : 'GRN could not be deleted.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _visible;
    return OrderQuotationScope(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Color(0x00000000),
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
          systemNavigationBarColor: _surface,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: _surface,
          body: SafeArea(
            child: Column(
              children: [
                _header(),
                Expanded(child: _list(rows)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _headLine)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Row(
          children: [
            IconButton(
              onPressed: AppHaptics.press(() => Navigator.pop(context)),
              tooltip: tr(AppStrings.home),
              icon: const Icon(Icons.arrow_back, size: 21, color: _ink),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tx('grn', AppStrings.grn), style: _gText(size: 21, weight: FontWeight.w600, letterSpacing: -0.7)),
                  const SizedBox(height: 4),
                  Text(tr('All GRN entries'), style: _gText(size: 10, color: const Color(0xFF787166))),
                ],
              ),
            ),
            IconButton(
              tooltip: tr('List fields'),
              onPressed: AppHaptics.press(_chooseFields),
              icon: const Icon(Icons.tune, size: 20, color: _ink),
            ),
            IconButton(
              onPressed: AppHaptics.press(_loading ? null : _load),
              icon: const Icon(Icons.refresh, size: 20, color: _ink),
            ),
            const LanguageButton(),
          ],
        ),
      ),
    );
  }

  Widget _list(List<GrnListRow> rows) {
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          tx('grn', AppStrings.grn).toUpperCase(),
                          style: _gText(size: 10, weight: FontWeight.w600, color: const Color(0xFF80745B), letterSpacing: 0.5),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _query,
                        onChanged: (_) => setState(() {}),
                        style: _gText(size: 12),
                        decoration: InputDecoration(
                          hintText: tr('Search GRN entries'),
                          hintStyle: _gText(size: 12, color: _searchIcon),
                          prefixIcon: const Icon(Icons.search, size: 18, color: _searchIcon),
                          filled: true,
                          fillColor: AppColors.white,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 14),
                          border: _gBorder(_searchLine),
                          enabledBorder: _gBorder(_searchLine),
                          focusedBorder: _gBorder(const Color(0xFF967431)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_error != null)
                        _empty(tx('grn', AppStrings.grn), _error!)
                      else if (_loading && rows.isEmpty)
                        const SkeletonList(count: 4, shrinkWrap: true, padding: EdgeInsets.zero)
                      else if (rows.isEmpty)
                        _empty(tx('grnListEmpty', AppStrings.grnListEmpty), tr('Search GRN entries'))
                      else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${rows.length} ${tx('grn', AppStrings.grn)}',
                              style: _gText(size: 11, color: const Color(0xFF8D7C5A)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (rows.isNotEmpty && _error == null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _card(rows[index], index + 1),
                      childCount: rows.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          decoration: const BoxDecoration(
            color: AppColors.white,
            border: Border(top: BorderSide(color: _line)),
          ),
          child: Column(
            children: [
              FilledButton.icon(
                onPressed: AppHaptics.press(() => _open()),
                icon: const Icon(Icons.add, size: 18),
                label: Text(tx('newGrn', AppStrings.newGrn)),
                style: FilledButton.styleFrom(
                  backgroundColor: _ink,
                  foregroundColor: AppColors.white,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Choose a vendor. Scan pieces. Save the GRN.'),
                textAlign: TextAlign.center,
                style: _gText(size: 9, color: _note),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(GrnListRow row, int sequence) {
    final vendor = _plain(row, 'VendorName');
    final when = _cardKeys.contains('PurchaseDate') ? _listDate(_plain(row, 'PurchaseDate')) : '';
    final lot = _cardKeys.contains('LotNumber') ? _plain(row, 'LotNumber') : '';
    final title = _cardKeys.contains('VendorName') && vendor.isNotEmpty ? vendor : 'GRN ${row.id}';
    final fields = _cardFields(row);
    final image = preferImage(
      namedImage(row.values),
      Injection.quotations.labeledStockImage(AppSession.clientCode, stockLookupCodes([row.values])),
    );
    final maxWidth = MediaQuery.sizeOf(context).width - 70;
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.fromLTRB(15, 8, 6, 8),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2DDD1)),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: InkWell(
                  onTap: AppHaptics.press(() => _view(row)),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (image.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 2, right: 10),
                            child: ItemThumb(name: title, image: image),
                          ),
                        ],
                        Padding(
                          padding: const EdgeInsets.only(top: 2, right: 10),
                          child: Text('$sequence', style: _gText(size: 13, weight: FontWeight.w700, color: _gold)),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: _gText(size: 15, weight: FontWeight.w600)),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  if (when.isNotEmpty) when,
                                  if (lot.isNotEmpty) '${tr('Lot No')} $lot',
                                ].join('\n'),
                                style: _gText(size: 12, color: const Color(0xFF7B7467), height: 1.55),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: tx('grnActions', AppStrings.grnActions),
                onPressed: () => _actions(row),
                icon: const Icon(Icons.more_horiz, size: 20, color: _ink),
              ),
            ],
          ),
          if (fields.isNotEmpty) ...[
            const Divider(height: 12, color: Color(0xFFEEE9DF)),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    for (final field in fields)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxWidth),
                        child: _bit(field.$1, field.$2),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<(String, String)> _cardFields(GrnListRow row) {
    final lines = <(String, String)>[];
    for (final column in grnListColumns) {
      if (!_cardKeys.contains(column.$1) || _headerKeys.contains(column.$1)) continue;
      lines.add((column.$2, _cardValue(row, column.$1)));
    }
    return lines;
  }

  String _cardValue(GrnListRow row, String key) {
    final raw = _plain(row, key);
    if (raw.isEmpty) return '—';
    final token = key.toLowerCase();
    if (token.contains('date')) {
      final shown = _listDate(raw);
      return shown.isEmpty ? raw : shown;
    }
    if (_isMoney(token)) return _money(raw);
    if (_isWeight(token)) {
      final shown = _weight(raw);
      return shown == '—' ? '—' : '$shown g';
    }
    return raw;
  }

  bool _isMoney(String token) {
    return token.contains('amount') || token.endsWith('amt') || token == 'discount' || token == 'tcs' || token.contains('charge');
  }

  bool _isWeight(String token) {
    if (_isMoney(token) || token.contains('type') || token.contains('name') || token.contains('status')) return false;
    return token.contains('wt') || token.contains('weight') || token.contains('metal') || token.endsWith('gold') || token.endsWith('silver');
  }

  Widget _bit(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: _gText(size: 9, color: _muted)),
        const SizedBox(height: 1),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: _gText(size: 12, weight: FontWeight.w700)),
      ],
    );
  }

  String _bill(GrnListRow row) {
    final net = _plain(row, 'TotalNetAmount');
    if (net.isNotEmpty) return net;
    return _plain(row, 'TotalPurchaseAmount');
  }

  List<(String, String)> _viewLines(GrnListRow row) {
    final labels = {for (final column in grnListColumns) column.$1.toLowerCase(): column.$2};
    final seen = <String>{};
    final lines = <(String, String)>[];
    void add(String key, String label) {
      final token = key.toLowerCase();
      if (!seen.add(token)) return;
      final value = _stored(row, key);
      if (value.isEmpty) return;
      final shown = token.contains('date') ? _listDate(value) : value;
      lines.add((label, shown));
    }

    for (final column in grnListColumns) {
      add(column.$1, column.$2);
    }
    final extras = row.values.keys.toList()..sort();
    for (final key in extras) {
      add(key, labels[key.toLowerCase()] ?? key);
    }
    return lines;
  }

  Widget _empty(String title, String body) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Text(title, textAlign: TextAlign.center, style: _gText(size: 16, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center, style: _gText(size: 12, color: _muted, height: 1.5)),
        ],
      ),
    );
  }

  String _plain(GrnListRow row, String key) {
    final raw = row.field(key).trim();
    return _clean(raw);
  }

  String _stored(GrnListRow row, String key) {
    final wanted = key.toLowerCase();
    for (final entry in row.values.entries) {
      if (entry.key.toLowerCase() == wanted) return _clean(entry.value);
    }
    return '';
  }

  String _clean(String raw) {
    final text = raw.trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return '';
    final lower = text.toLowerCase();
    if (lower == 'true') return 'Yes';
    if (lower == 'false') return 'No';
    return text;
  }

  String _money(String raw) {
    final value = double.tryParse(raw.trim());
    if (value == null) return raw.trim().isEmpty ? '—' : raw.trim();
    return value.toStringAsFixed(2);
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
}

class GrnViewPage extends StatelessWidget {
  const GrnViewPage({super.key, required this.title, required this.lines});

  final String title;
  final List<(String, String)> lines;

  @override
  Widget build(BuildContext context) {
    return OrderQuotationScope(
      child: Scaffold(
        backgroundColor: const Color(0xFFFAF9F7),
        appBar: AppBar(
          backgroundColor: const Color(0xFFFAF9F7),
          foregroundColor: const Color(0xFF20201E),
          elevation: 0,
          title: Text(title, style: _gText(size: 18, weight: FontWeight.w600)),
        ),
        body: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: lines.length,
          separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFE8E3D9)),
          itemBuilder: (context, index) {
            final line = lines[index];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(tr(line.$1), style: _gText(size: 12, color: const Color(0xFF6D6B66))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: Text(
                      line.$2,
                      textAlign: TextAlign.end,
                      style: _gText(size: 13, weight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class GrnEditorPage extends StatefulWidget {
  const GrnEditorPage({super.key, this.id = 0});

  final int id;

  @override
  State<GrnEditorPage> createState() => _GrnEditorPageState();
}

class _GrnEditorPageState extends State<GrnEditorPage> {
  final _api = GrnApi();
  final _tray = RfidTrayScan();
  final _trigger = RfidTrigger();
  final _invoice = TextEditingController();
  final _lot = TextEditingController();
  final _order = TextEditingController();
  final _date = TextEditingController();
  final _extra = <String, TextEditingController>{};
  final _line = <String, TextEditingController>{};

  List<QuotationField> _layout = const [];

  List<GrnVendor> _vendors = const [];
  List<({int id, String name})> _branches = const [];
  List<StockItem> _items = [];
  int? _selectedItem;
  Map<String, dynamic> _existing = const {};
  Map<String, List<String>> _choices = const {};
  Map<String, List<GrnOption>> _masters = const {};
  Map<String, List<StockItem>> _skuStock = const {};
  Map<String, ({String category, String product})> _skuLinks = const {};
  int? _vendorId;
  int? _branchId;
  var _addToStock = false;
  var _hallmarked = false;
  var _loading = true;
  var _saving = false;
  var _reading = false;
  var _holdGross = false;
  var _holdNet = false;
  var _holdWastage = false;
  var _lastEdit = '';
  var _lastEditLabel = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _date.text = _day(DateTime(today.year, today.month, today.day));
    _trigger.attach(_scan);
    final clientCode = AppSession.clientCode;
    if (clientCode.isNotEmpty) {
      unawaited(Injection.quotations.warmLabeledStock(clientCode, () {}));
    }
    _prepare();
  }

  @override
  void dispose() {
    _trigger.detach();
    _tray.cancel();
    _invoice.dispose();
    _lot.dispose();
    _order.dispose();
    _date.dispose();
    for (final controller in _extra.values) {
      controller.dispose();
    }
    for (final controller in _line.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _prepare() async {
    final clientCode = AppSession.clientCode;
    if (clientCode.isEmpty) {
      setState(() {
        _loading = false;
        _error = tx('signInForGrn', AppStrings.signInForGrn);
      });
      return;
    }
    try {
      final fields = await Injection.quotations.loadPosFields(
        clientCode: clientCode,
        userId: AppSession.userId,
        pageName: AppConstants.grnPageName,
      );
      if (!mounted) return;
      switch (fields) {
        case Error(:final failure):
          setState(() {
            _loading = false;
            _error = failure.message;
          });
          return;
        case Success(:final data):
          if (data.isEmpty) {
            setState(() {
              _loading = false;
              _error = 'GRN fields were not found.';
            });
            return;
          }
          _installFields(data);
      }
      final vendors = await _api.vendors(clientCode);
      final branches = await Injection.quotations.loadBranches(clientCode);
      if (!mounted) return;
      final branchRows = switch (branches) {
        Success(:final data) => data,
        Error() => <({int id, String name})>[],
      };
      setState(() {
        _vendors = vendors;
        _branches = branchRows;
        _branchId = _defaultBranch(branchRows);
        _loading = false;
      });
      if (widget.id > 0) {
        await _loadExisting(clientCode);
      } else {
        await _fillLot(clientCode, _branchId ?? AppSession.branchId);
      }
      final masters = {
        for (final entry in (await _api.masters(clientCode)).entries) entry.key: [...entry.value],
      };
      await Injection.quotations.warmLabeledStock(clientCode, () {});
      if (!mounted) return;
      final stock = Injection.quotations.labeledStockMatching(clientCode, '');
      final grouped = <String, List<StockItem>>{};
      for (final item in stock) {
        final name = _skuName(item);
        if (name.isEmpty) continue;
        grouped.putIfAbsent(name.toLowerCase(), () => []).add(item);
      }
      _fillMastersFromStock(masters, stock);
      final links = <String, ({String category, String product})>{};
      for (final option in masters['sku'] ?? const <GrnOption>[]) {
        if (option.category.isEmpty && option.product.isEmpty) continue;
        links[option.name.toLowerCase()] = (category: option.category, product: option.product);
      }
      setState(() {
        _skuStock = grouped;
        _skuLinks = links;
        _masters = masters;
        _choices = {
          for (final entry in masters.entries) entry.key: [for (final option in entry.value) option.name],
        };
      });
      _selectDefaults();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ServerException ? error.message : 'GRN could not be opened.';
      });
    }
  }

  List<QuotationField> get _top => [
        for (final field in _layout)
          if ((field.place == 'top' || field.place == 'header') && !_isStockFlag(field)) field,
      ];

  List<QuotationField> get _middle => [
        for (final field in _layout)
          if (field.place != 'top' &&
              field.place != 'header' &&
              field.place != 'summary' &&
              field.place != 'button' &&
              field.place != 'action' &&
              !_isStockFlag(field))
            field,
      ];

  static const _partyBalances = <({String key, String label, int priority})>[
    (key: 'fineGold', label: 'Fine Gold', priority: 8),
    (key: 'fineSilver', label: 'Fine Silver', priority: 9),
    (key: 'advanceAmount', label: 'Advance Amount', priority: 10),
    (key: 'balanceAmount', label: 'Balance Amount', priority: 11),
  ];

  bool _isPartyBalance(QuotationField field) {
    for (final spec in _partyBalances) {
      if (_matches(field.key, spec.key) || _matches(field.label, spec.key)) return true;
    }
    return false;
  }

  List<QuotationField> _ensurePartyFields(List<QuotationField> fields) {
    final next = [...fields];
    for (final spec in _partyBalances) {
      final at = next.indexWhere((field) => _matches(field.key, spec.key) || _matches(field.label, spec.key));
      if (at < 0) {
        next.add(
          QuotationField(
            key: spec.key,
            label: spec.label,
            placeholder: '',
            place: 'top',
            priority: spec.priority,
            type: 'number',
          ),
        );
        continue;
      }
      final current = next[at];
      if (current.place == 'top' || current.place == 'header') continue;
      next[at] = QuotationField(
        key: current.key,
        label: current.label.isEmpty ? spec.label : current.label,
        placeholder: current.placeholder,
        place: 'top',
        priority: current.priority,
        type: current.type.isEmpty ? 'number' : current.type,
        readOnly: current.readOnly,
        suffix: current.suffix,
      );
    }
    return next;
  }

  void _installFields(List<QuotationField> fields) {
    _layout = _ensurePartyFields([
      for (final field in fields)
        if (!field.isAction &&
            field.place != 'summary' &&
            field.place != 'button' &&
            field.place != 'action' &&
            !_isStockFlag(field))
          field,
    ]);
    for (final field in _layout) {
      if (_isVendor(field) || _isBranch(field) || _isDate(field) || _isInvoice(field) || _isLot(field) || _isOrderNo(field)) {
        continue;
      }
      final top = field.place == 'top' || field.place == 'header';
      if (top) {
        _extra.putIfAbsent(field.key, TextEditingController.new);
      } else {
        _line.putIfAbsent(field.key, TextEditingController.new);
      }
    }
    _layout = _placeWeightFields(_layout);
  }

  List<QuotationField> _placeWeightFields(List<QuotationField> fields) {
    final next = _placeTotalBeforeGross(fields);
    bool isNet(QuotationField field) => _matches(field.key, 'netwt') || _matches(field.label, 'netwt');
    void moveBeforeNet(bool Function(QuotationField field) test) {
      final at = next.indexWhere(test);
      final netAt = next.indexWhere(isNet);
      if (at < 0 || netAt < 0 || at < netAt) return;
      final field = next.removeAt(at);
      next.insert(next.indexWhere(isNet), field);
    }

    moveBeforeNet((field) => _matches(field.key, 'packingwt') || _matches(field.label, 'packingwt'));
    moveBeforeNet((field) => _matches(field.key, 'tagwt') || _matches(field.label, 'tagwt'));
    return next;
  }

  List<QuotationField> _placeTotalBeforeGross(List<QuotationField> fields) {
    bool total(QuotationField field) => _matches(field.key, 'totalwt') || _matches(field.label, 'totalwt');
    bool gross(QuotationField field) => _matches(field.key, 'grosswt') || _matches(field.label, 'grosswt');
    final next = [...fields];
    final totalAt = next.indexWhere(total);
    final grossAt = next.indexWhere(gross);
    if (totalAt < 0 || grossAt < 0 || totalAt == grossAt - 1) return next;
    final moved = next.removeAt(totalAt);
    next.insert(next.indexWhere(gross), moved);
    return next;
  }

  String _token(String value) => value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  bool _isVendor(QuotationField field) {
    final token = '${_token(field.key)} ${_token(field.label)}';
    return token.contains('vendor');
  }

  bool _isBranch(QuotationField field) => _token(field.key).contains('branch');

  bool _isDate(QuotationField field) {
    return field.type.toLowerCase().contains('date') || _token(field.key).contains('date');
  }

  bool _isInvoice(QuotationField field) {
    final token = _token(field.key);
    return token.contains('invoice') || token.contains('voucher');
  }

  bool _isLot(QuotationField field) => _token(field.key).contains('lot');

  bool _isOrderNo(QuotationField field) {
    final token = _token(field.key);
    return token == 'orderno' || token.contains('purchaseorder') || token.contains('porder');
  }

  bool _isSku(QuotationField field) => _matches(field.key, 'sku');

  bool _isStockFlag(QuotationField field) {
    final token = '${_token(field.key)} ${_token(field.label)}';
    return token.contains('addtostock') || token.contains('ishallmark') || token.contains('hallmarked');
  }

  static const _lookup = <String, List<String>>{
    'sku': ['sku', 'entersku', 'stockkeepingunit', 'itemcode'],
    'category': ['category', 'categoryid', 'categoryname'],
    'product': ['product', 'productid', 'productname'],
    'design': ['design', 'designid', 'designname'],
    'purity': ['purity', 'purityid', 'purityname'],
    'totalwt': ['totalwt', 'totalweight', 'total'],
    'packingwt': ['packingwt', 'packingweight', 'packing', 'packwt'],
    'tagwt': ['tagwt', 'tagweight', 'tag'],
    'grosswt': ['grosswt', 'grossweight', 'gross'],
    'stonewt': ['stonewt', 'stoneweight', 'totalstoneweight'],
    'diamondwt': ['diamondwt', 'diamondweight', 'totaldiamondweight'],
    'netwt': ['netwt', 'netweight', 'net'],
    'finepercent': ['finepercent', 'finepercentage', 'fineper', 'fine'],
    'wastagepercent': ['wastagepercent', 'wastagepercentage', 'wastage'],
    'wastagewt': ['wastagewt', 'wastageweight'],
    'finewt': ['finewt', 'fineweight'],
    'fixedwastage': ['fixedwastage', 'makingfixedwastage', 'fixwastage'],
    'ratepergram': ['ratepergram', 'metalrate', 'rate'],
    'finegold': ['finegold'],
    'finesilver': ['finesilver'],
    'advanceamount': ['advanceamount', 'advanceamt'],
    'balanceamount': ['balanceamount', 'balanceamt'],
    'ratecutno': ['ratecutno', 'ratecutnumber'],
  };

  bool _matches(String key, String name) {
    final token = _token(key);
    final want = _token(name);
    if (token.isEmpty || want.isEmpty) return false;
    if (token == want) return true;
    if (_lookup[want]?.contains(token) ?? false) return true;
    if (want == 'packingwt' && token.contains('packing')) return true;
    if (want == 'tagwt' && (token == 'tag' || token.contains('tagwt') || token.contains('tagweight'))) return true;
    if (want == 'netwt' && !token.contains('diamond') && (token.contains('netwt') || token.contains('netweight'))) return true;
    if (want == 'grosswt' && (token.contains('grosswt') || token.contains('grossweight'))) return true;
    if (want == 'totalwt' &&
        !token.contains('stone') &&
        !token.contains('diamond') &&
        !token.contains('making') &&
        !token.contains('item') &&
        (token.contains('totalwt') || token.contains('totalweight'))) {
      return true;
    }
    if (want == 'finegold' && token.contains('finegold')) return true;
    if (want == 'finesilver' && token.contains('finesilver')) return true;
    if (want == 'advanceamount' && token.contains('advance')) return true;
    if (want == 'balanceamount' && token.contains('balance') && !token.contains('gold') && !token.contains('silver')) return true;
    return false;
  }

  bool _same(String key, String label, String name) => _matches(key, name) || _matches(label, name);

  TextEditingController? _named(String name) {
    for (final field in _layout) {
      if (!_same(field.key, field.label, name)) continue;
      final controller = _extra[field.key] ?? _line[field.key];
      if (controller != null) return controller;
    }
    return null;
  }

  void _storeLine(Map<String, String> extras, QuotationField field, String text) {
    if (text.isEmpty) return;
    extras[_lineToken(field.key)] = text;
    const names = [
      'totalwt',
      'packingwt',
      'tagwt',
      'grosswt',
      'stonewt',
      'diamondwt',
      'netwt',
      'finepercent',
      'wastagepercent',
      'wastagewt',
      'finewt',
      'fixedwastage',
      'ratepergram',
      'makingpergram',
      'makingpercentage',
      'fixedmaking',
      'stoneamount',
      'diamondamount',
    ];
    for (final name in names) {
      if (_same(field.key, field.label, name)) extras[name] = text;
    }
  }

  void _fillMastersFromStock(Map<String, List<GrnOption>> masters, List<StockItem> stock) {
    void add(String kind, String name, {int id = 0, String category = '', String product = '', String design = '', String purity = '', int categoryId = 0, int productId = 0, int designId = 0, int purityId = 0}) {
      final text = name.trim();
      if (text.isEmpty || text.toLowerCase() == 'null') return;
      final list = masters.putIfAbsent(kind, () => []);
      if (list.any((option) => option.name.toLowerCase() == text.toLowerCase())) return;
      list.add(
        GrnOption(
          id: id,
          name: text,
          categoryId: categoryId,
          productId: productId,
          designId: designId,
          purityId: purityId,
          category: category,
          product: product,
          design: design,
          purity: purity,
        ),
      );
    }

    for (final item in stock) {
      final sku = _skuName(item);
      final category = _pieceText(item, const ['categoryname', 'category']);
      final product = item.name.trim();
      final design = item.design.trim();
      final purity = _pieceText(item, const ['purityname', 'purity']);
      final categoryId = int.tryParse(item.extras['categoryid'] ?? '') ?? 0;
      final productId = int.tryParse(item.extras['productid'] ?? '') ?? 0;
      final designId = int.tryParse(item.extras['designid'] ?? '') ?? 0;
      final purityId = int.tryParse(item.extras['purityid'] ?? '') ?? 0;
      add(
        'sku',
        sku,
        id: int.tryParse(item.extras['skuid'] ?? '') ?? 0,
        category: category,
        product: product,
        design: design,
        purity: purity,
        categoryId: categoryId,
        productId: productId,
        designId: designId,
        purityId: purityId,
      );
      add('category', category, id: categoryId);
      add('product', product, id: productId, categoryId: categoryId, category: category);
      add('design', design, id: designId, productId: productId, product: product);
      add('purity', purity, id: purityId, categoryId: categoryId, category: category);
    }
    for (final list in masters.values) {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
  }

  GrnOption? _option(String kind, String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return null;
    for (final option in _masters[kind] ?? const <GrnOption>[]) {
      if (option.name.toLowerCase() == key) return option;
    }
    return null;
  }

  String _skuOf(StockItem item) {
    for (final key in const ['sku', 'stockkeepingunit']) {
      final value = item.extras[key]?.trim() ?? '';
      if (value.isNotEmpty && !value.startsWith('line-') && value.toLowerCase() != 'null') return value;
    }
    if (item.itemCode.trim().isNotEmpty && !item.itemCode.startsWith('line-')) return item.itemCode.trim();
    return '';
  }

  StockItem _withIds(StockItem item) {
    final extras = Map<String, String>.from(item.extras);
    final skuName = _skuOf(item);
    if (skuName.isNotEmpty) extras['sku'] = skuName;
    final category = _value(item, 'category').trim();
    if (category.isNotEmpty) extras['categoryname'] = category;
    final product = item.name.trim();
    if (product.isNotEmpty) extras['productname'] = product;
    void put(String kind, String key, String label) {
      if ((int.tryParse(extras[key] ?? '') ?? 0) > 0) return;
      final option = _option(kind, label);
      if (option != null && option.id > 0) extras[key] = '${option.id}';
    }

    put('category', 'categoryid', category);
    put('product', 'productid', product);
    put('design', 'designid', item.design);
    put('purity', 'purityid', _value(item, 'purity'));
    put('sku', 'skuid', skuName);
    final sku = _option('sku', skuName);
    if (sku != null) {
      if ((extras['categoryname'] ?? '').isEmpty && sku.category.isNotEmpty) extras['categoryname'] = sku.category;
      if ((int.tryParse(extras['categoryid'] ?? '') ?? 0) <= 0 && sku.categoryId > 0) {
        extras['categoryid'] = '${sku.categoryId}';
      }
      if ((extras['productname'] ?? '').isEmpty && sku.product.isNotEmpty) extras['productname'] = sku.product;
      if ((int.tryParse(extras['productid'] ?? '') ?? 0) <= 0 && sku.productId > 0) {
        extras['productid'] = '${sku.productId}';
      }
      if ((int.tryParse(extras['designid'] ?? '') ?? 0) <= 0 && sku.designId > 0) extras['designid'] = '${sku.designId}';
      if ((int.tryParse(extras['purityid'] ?? '') ?? 0) <= 0 && sku.purityId > 0) extras['purityid'] = '${sku.purityId}';
      if (sku.id > 0) extras['skuid'] = '${sku.id}';
    }
    return StockItem(
      itemCode: item.itemCode.trim().isEmpty ? skuName : item.itemCode,
      name: item.name,
      rfid: item.rfid,
      gross: item.gross,
      net: item.net,
      design: item.design,
      extras: extras,
    );
  }

  List<String> _choiceList(String name) {
    final want = _token(name);
    for (final entry in _choices.entries) {
      if (_token(entry.key) == want && entry.value.isNotEmpty) return entry.value;
    }
    return const [];
  }

  List<String> _fieldOptions(QuotationField field) {
    for (final name in const ['sku', 'category', 'product', 'design', 'purity']) {
      if (!_matches(field.key, name)) continue;
      final list = _choiceList(name);
      if (list.isNotEmpty) return list;
    }
    return const [];
  }

  bool _isChoice(QuotationField field) {
    for (final name in const ['sku', 'category', 'product', 'design', 'purity']) {
      if (_matches(field.key, name)) return true;
    }
    return false;
  }

  int? _defaultBranch(List<({int id, String name})> branches) {
    for (final branch in branches) {
      if (branch.id == AppSession.branchId) return branch.id;
    }
    return branches.isEmpty ? null : branches.first.id;
  }

  Future<void> _fillLot(String clientCode, int branchId) async {
    try {
      final lot = await _api.nextLot(clientCode, branchId);
      if (!mounted || lot.isEmpty) return;
      setState(() => _lot.text = lot);
    } catch (_) {}
  }

  Future<void> _loadExisting(String clientCode) async {
    final loaded = await _api.load(clientCode: clientCode, id: widget.id);
    if (!mounted) return;
    final header = loaded.header;
    final vendorId = int.tryParse('${header['VendorId'] ?? ''}') ?? 0;
    final branchId = int.tryParse('${header['BranchId'] ?? ''}') ?? 0;
    setState(() {
      _invoice.text = '${header['InvoiceNo'] ?? ''}'.trim();
      _lot.text = '${header['LotNumber'] ?? header['LotNo'] ?? ''}'.trim();
      _order.text = '${header['PurchaseOrderNo'] ?? ''}'.trim();
      _date.text = _shortDate('${header['PurchaseDate'] ?? ''}');
      _addToStock = _flag(header['directAddStock'] ?? header['AddToStock']);
      _hallmarked = _flag(header['IsHallMark'] ?? header['IsHallmarked']);
      if (branchId > 0) _branchId = branchId;
      _items = [for (final item in loaded.items) _totalFromGross(item)];
      _existing = Map<String, dynamic>.from(header);
      final vendor = _vendorById(vendorId) ??
          _vendorByName('${header['VendorName'] ?? header['FirmName'] ?? header['Name'] ?? ''}');
      _vendorId = vendor?.id ?? (vendorId > 0 ? vendorId : _vendorId);
      _putHeader(header, 'rateCutNo', const ['RateCutNumber', 'RateCutNo']);
      _fillPartyBalances(vendor);
      _putHeader(header, 'fineGold', const ['FineGold', 'TotalFineGold', 'BalanceGold'], onlyEmpty: true);
      _putHeader(header, 'fineSilver', const ['FineSilver', 'TotalFineSilver', 'BalanceSilver'], onlyEmpty: true);
      _putHeader(header, 'advanceAmount', const ['AdvanceAmount', 'AdvanceAmt'], onlyEmpty: true);
      _putHeader(header, 'balanceAmount', const ['BalanceAmount', 'BalanceAmt'], onlyEmpty: true);
    });
  }

  /// Copies gross weight into total weight when the line has no total weight.
  StockItem _totalFromGross(StockItem item) {
    final total = double.tryParse(_value(item, 'totalWt').replaceAll(',', '').trim()) ?? 0;
    if (total > 0) return item;
    final grossRaw = _value(item, 'grossWt').trim();
    final gross = double.tryParse(grossRaw.replaceAll(',', '')) ?? 0;
    if (gross <= 0) return item;
    final extras = Map<String, String>.from(item.extras);
    extras['totalwt'] = grossRaw;
    extras['totalweight'] = grossRaw;
    extras['totalfromgross'] = grossRaw;
    return StockItem(
      itemCode: item.itemCode,
      name: item.name,
      rfid: item.rfid,
      gross: item.gross,
      net: item.net,
      design: item.design,
      extras: extras,
    );
  }

  bool _copiedTotal() {
    final index = _selectedItem;
    if (index == null || index < 0 || index >= _items.length) return false;
    return (_items[index].extras['totalfromgross'] ?? '').trim().isNotEmpty;
  }

  void _putTotalOnForm() {
    final index = _selectedItem;
    if (index == null || index < 0 || index >= _items.length) return;
    final total = _value(_items[index], 'totalWt').trim();
    if (total.isEmpty) return;
    for (final field in _middle) {
      if (!_matches(field.key, 'totalwt') && !_matches(field.label, 'totalwt')) continue;
      final controller = _line[field.key];
      if (controller == null) continue;
      final current = double.tryParse(controller.text.replaceAll(',', '').trim()) ?? 0;
      if (current > 0) continue;
      controller.text = total;
    }
  }

  String _branchName() {
    for (final branch in _branches) {
      if (branch.id == _branchId) return branch.name;
    }
    return AppSession.branchName;
  }

  GrnVendor? _vendorById(int? id) {
    for (final vendor in _vendors) {
      if (vendor.id == id) return vendor;
    }
    return null;
  }

  GrnVendor? _vendorByName(String name) {
    final wanted = name.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    for (final vendor in _vendors) {
      if (vendor.name.trim().toLowerCase() == wanted || vendor.firm.trim().toLowerCase() == wanted) {
        return vendor;
      }
    }
    return null;
  }

  void _putHeader(Map<String, dynamic> header, String key, List<String> names, {bool onlyEmpty = false}) {
    for (final name in names) {
      final raw = _headerText(header, name);
      if (raw.isEmpty || raw.toLowerCase() == 'null') continue;
      _writeNamed(key, raw, onlyEmpty: onlyEmpty);
      return;
    }
  }

  String _headerText(Map<String, dynamic> header, String name) {
    if (header.containsKey(name)) return '${header[name] ?? ''}'.trim();
    final wanted = name.toLowerCase();
    for (final entry in header.entries) {
      if (entry.key.toString().toLowerCase() == wanted) return '${entry.value ?? ''}'.trim();
    }
    return '';
  }

  TextEditingController? _boxFor(String key) {
    for (final field in _layout) {
      if (!_same(field.key, field.label, key)) continue;
      final controller = _extra[field.key] ?? _line[field.key];
      if (controller != null) return controller;
    }
    return _extra[key] ?? _line[key];
  }

  void _writeNamed(String key, String text, {bool onlyEmpty = false}) {
    final controller = _boxFor(key);
    if (controller == null) return;
    if (onlyEmpty && controller.text.trim().isNotEmpty) return;
    controller.text = text;
  }

  void _fillPartyBalances(GrnVendor? vendor, {bool replace = true}) {
    if (vendor == null) return;
    if (replace) {
      for (final spec in _partyBalances) {
        _writeNamed(spec.key, '');
      }
    }
    void put(String key, List<String> names) {
      final text = _partyValue(vendor.source, names);
      if (text.isEmpty) return;
      _writeNamed(key, text, onlyEmpty: !replace);
    }

    put('fineGold', const ['FineGold', 'TotalFineGold', 'GoldBalance', 'FineGoldBalance', 'BalanceGold']);
    put('fineSilver', const ['FineSilver', 'TotalFineSilver', 'SilverBalance', 'FineSilverBalance', 'BalanceSilver']);
    put('advanceAmount', const ['AdvanceAmt', 'AdvanceAmount', 'Advance']);
    put('balanceAmount', const ['BalanceAmt', 'BalanceAmount', 'OutstandingAmt', 'OutstandingAmount']);
  }

  String _partyValue(Map<String, dynamic> source, List<String> names, {int depth = 0}) {
    String? zero;
    for (final name in names) {
      final wanted = name.toLowerCase();
      for (final entry in source.entries) {
        if (entry.key.toString().toLowerCase() != wanted) continue;
        final text = _amountText(entry.value);
        if (text.isEmpty) continue;
        final number = double.tryParse(text);
        if (number != null && number == 0) {
          zero ??= text;
          continue;
        }
        return text;
      }
    }
    if (zero != null) return zero;
    if (depth > 0) return '';
    for (final entry in source.entries) {
      if (entry.value is! Map) continue;
      final nested = _partyValue(Map<String, dynamic>.from(entry.value as Map), names, depth: depth + 1);
      if (nested.isNotEmpty) return nested;
    }
    return '';
  }

  String _amountText(Object? value) {
    final text = '$value'.replaceAll(',', '').trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return '';
    final number = double.tryParse(text);
    if (number == null || number.isNaN) return text;
    return number.toStringAsFixed(3);
  }

  Future<void> _scan() async {
    if (_reading || _saving || !RfidService.instance.isSupported) return;
    setState(() => _reading = true);
    final read = await _tray.collect(onCount: (_) {});
    if (!mounted) return;
    if (read.error != null || read.codes.isEmpty) {
      setState(() => _reading = false);
      if (read.error != null) _toast(read.error!);
      return;
    }
    final matches = await Injection.quotations.stockForTags(AppSession.clientCode, read.codes);
    if (!mounted) return;
    var added = 0;
    setState(() {
      for (final item in matches) {
        if (_items.any((current) => current.identity == item.identity)) continue;
        _items.add(item);
        added++;
      }
      _reading = false;
    });
    if (added == 0) {
      _toast(matches.isEmpty ? 'Tags scanned but items were not found in stock.' : 'Already on this GRN');
    }
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_date.text) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() => _date.text = _day(picked));
  }

  Future<void> _chooseVendor() async {
    final selected = await showModalBottomSheet<GrnVendor>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (context) => oqDirection(
        _VendorSheet(
          vendors: _vendors,
          branchId: _branchId ?? AppSession.branchId,
          branchName: _branchName(),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      final next = [..._vendors.where((vendor) => vendor.id != selected.id), selected];
      next.sort((a, b) => a.name.compareTo(b.name));
      _vendors = next;
      _vendorId = selected.id;
      _fillPartyBalances(selected);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final vendor = _vendors.where((row) => row.id == _vendorId).firstOrNull;
    if (vendor == null) {
      _toast(tx('chooseVendor', AppStrings.chooseVendor));
      return;
    }
    if (_items.isEmpty) {
      _toast(tx('grnNeedsItem', AppStrings.grnNeedsItem));
      return;
    }
    if ((_branchId ?? 0) <= 0) {
      _toast('Choose a branch.');
      return;
    }
    if (_date.text.trim().isEmpty) {
      _toast('Choose a date.');
      return;
    }
    final prepared = [for (final item in _items) _totalFromGross(item)];
    setState(() {
      _items = prepared;
      _putTotalOnForm();
    });
    final lines = prepared.map(_withIds).toList();
    for (final item in lines) {
      if (_value(item, 'category').trim().isEmpty) {
        _toast('Choose a category.');
        return;
      }
      final categoryId = int.tryParse(item.extras['categoryid'] ?? '') ?? 0;
      if (categoryId <= 0 && (_masters['category']?.isNotEmpty ?? false)) {
        _toast('Choose a category from the list.');
        return;
      }
    }
    final clientCode = AppSession.clientCode;
    if (clientCode.isEmpty) {
      _toast(tx('signInForGrn', AppStrings.signInForGrn));
      return;
    }
    setState(() => _saving = true);
    try {
      await _api.save(
        clientCode: clientCode,
        id: widget.id,
        vendorId: vendor.id,
        vendorName: vendor.name,
        branchId: _branchId ?? 0,
        invoiceNo: _invoice.text.trim(),
        lotNo: _lot.text.trim(),
        date: _date.text.trim(),
        orderNo: _order.text.trim(),
        addToStock: _addToStock,
        hallmarked: _hallmarked,
        employeeId: AppSession.employeeId,
        userId: AppSession.userId,
        branchName: _branchName(),
        vendor: vendor.source,
        items: lines,
        existing: widget.id > 0 ? _existing : null,
        extraHeader: {
          'RateCutNo': _named('rateCutNo')?.text.trim() ?? '',
          'FineGold': _named('fineGold')?.text.trim() ?? '',
          'FineSilver': _named('fineSilver')?.text.trim() ?? '',
          'AdvanceAmount': _named('advanceAmount')?.text.trim() ?? '',
          'BalanceAmount': _named('balanceAmount')?.text.trim() ?? '',
        },
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(error is ServerException ? error.message : 'GRN could not be saved.');
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: featureDirection,
      child: Scaffold(
        backgroundColor: AppColors.homeSurface,
        appBar: AppBar(
          backgroundColor: AppColors.charcoal,
          foregroundColor: Colors.white,
          title: Text(widget.id > 0 ? tx('edit', AppStrings.edit) : tx('newGrn', AppStrings.newGrn)),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.goldText))
            : _error != null
                ? Center(child: Text(_error!))
                : Column(
                    children: [
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                          children: [
                            if (_layout.any(_isVendor))
                              _vendorField(_layout.firstWhere(_isVendor).label),
                            _headerCard(),
                            const SizedBox(height: 16),
                            ..._fieldRows([
                              for (final field in _middle)
                                if (!_isVendor(field) && !_isBranch(field) && !_isPartyBalance(field)) _lineCell(field),
                            ]),
                            if (_items.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              _posSummary(),
                            ],
                          ],
                        ),
                      ),
                      _saveBar(),
                    ],
                  ),
      ),
    );
  }

  Widget _headerCard() {
    final rows = _fieldRows([
      for (final field in _orderedTop()) _topCell(field),
    ]);
    if (rows.isEmpty) return const SizedBox.shrink();
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.fieldBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      ),
    );
  }

  List<Widget> _fieldRows(List<Widget> cells) {
    final rows = <Widget>[];
    for (var index = 0; index < cells.length; index += 3) {
      final slice = cells.skip(index).take(3).toList();
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var slot = 0; slot < 3; slot++) ...[
                if (slot > 0) const SizedBox(width: 10),
                Expanded(child: slot < slice.length ? slice[slot] : const SizedBox.shrink()),
              ],
            ],
          ),
        ),
      );
    }
    return rows;
  }

  List<QuotationField> _orderedTop() {
    final party = <QuotationField>[];
    for (final spec in _partyBalances) {
      QuotationField? found;
      for (final field in _layout) {
        if (_matches(field.key, spec.key) || _matches(field.label, spec.key)) {
          found = field;
          break;
        }
      }
      party.add(
        found ??
            QuotationField(
              key: spec.key,
              label: spec.label,
              placeholder: '',
              place: 'top',
              priority: spec.priority,
              type: 'number',
            ),
      );
    }
    final branch = <QuotationField>[
      for (final field in _layout)
        if (_isBranch(field) && !_isPartyBalance(field)) field,
    ];
    final rest = <QuotationField>[
      for (final field in _top)
        if (!_isVendor(field) && !_isPartyBalance(field) && !_isBranch(field)) field,
    ];
    return [...party, ...branch, ...rest];
  }

  Widget _topCell(QuotationField field) {
    final kind = field.type.toLowerCase();
    final Widget control;
    if (_isBranch(field)) {
      control = _branchDropdown();
    } else if (_isDate(field)) {
      control = _dateInput();
    } else if (kind.contains('check')) {
      control = _checkBox(field);
    } else {
      final controller = _isInvoice(field)
          ? _invoice
          : _isLot(field)
              ? _lot
              : _isOrderNo(field)
                  ? _order
                  : _extra[field.key] ??
                      _line[field.key] ??
                      _extra.putIfAbsent(field.key, TextEditingController.new);
      final number = kind.contains('number');
      control = TextField(
        controller: controller,
              style: const TextStyle(color: Color(0xFF20201F), fontSize: 14),
              keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
              inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
              decoration: _cellBox(),
            );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(field.label),
        const SizedBox(height: 6),
        control,
      ],
    );
  }

  String _fieldTitle(QuotationField field) {
    if (_token(field.key) == 'itemcode' || _token(field.label) == 'itemcode') return 'SKU';
    return field.label;
  }

  Widget _fieldLabel(String label) {
    return Text(
      tr(label),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: AppColors.muted, fontSize: 12, height: 1.1),
    );
  }

  Widget _vendorField(String label) {
    final vendor = _vendorById(_vendorId);
    final name = vendor == null || vendor.name.isEmpty ? tx('chooseVendorName', 'Choose vendor') : vendor.name;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: const Color(0xFFF8F2E6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: const BorderSide(color: Color(0xFFDFD3B8)),
        ),
        child: InkWell(
          onTap: _chooseVendor,
          borderRadius: BorderRadius.circular(13),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 35,
                  height: 35,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFECE0C5),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(Icons.person_outline, size: 18, color: Color(0xFF8B6A2E)),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label.toUpperCase(), style: _gText(size: 9, color: const Color(0xFF80704F))),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _gText(size: 14, weight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.expand_more, color: Color(0xFF8B6A2E)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _branchDropdown() {
    final selected = _branches.any((branch) => branch.id == _branchId) ? _branchId : null;
    return DropdownButtonFormField<int>(
      key: ValueKey('branch-$selected-${_branches.length}'),
      initialValue: selected,
      isExpanded: true,
      items: [
        for (final branch in _branches)
          DropdownMenuItem(value: branch.id, child: Text(branch.name, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (value) async {
        setState(() => _branchId = value);
        if (widget.id == 0 && value != null) {
          await _fillLot(AppSession.clientCode, value);
        }
      },
      decoration: _cellBox(),
      icon: const Icon(Icons.arrow_drop_down),
    );
  }

  Widget _dateInput() {
    return TextField(
      controller: _date,
      readOnly: true,
      onTap: _pickDate,
      decoration: _cellBox(suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
    );
  }

  Widget _checkBox(QuotationField field) {
    final value = field.key == 'addToStock' ? _addToStock : _hallmarked;
    return Align(
      alignment: Alignment.centerLeft,
      child: Checkbox(
        value: value,
        activeColor: AppColors.charcoal,
        visualDensity: VisualDensity.compact,
        onChanged: (next) {
          setState(() {
            if (field.key == 'addToStock') {
              _addToStock = next ?? false;
            } else {
              _hallmarked = next ?? false;
            }
          });
        },
      ),
    );
  }

  String _shown(String value) => value.trim().isEmpty ? '—' : value.trim();

  bool get _canAdd {
    if (_named('sku')?.text.trim().isNotEmpty ?? false) return true;
    for (final field in _middle) {
      if (_line[field.key]?.text.trim().isNotEmpty ?? false) return true;
    }
    return false;
  }

  String _skuName(StockItem item) {
    for (final key in const ['sku', 'stockkeepingunit', 'skuname', 'skunumber']) {
      final value = item.extras[key]?.trim() ?? '';
      if (value.isNotEmpty && value.toLowerCase() != 'null') return value;
    }
    return item.itemCode.trim();
  }

  String _pieceText(StockItem item, List<String> keys) {
    for (final key in keys) {
      if (key == 'grosswt' && item.gross.trim().isNotEmpty) return item.gross.trim();
      if (key == 'netwt' && item.net.trim().isNotEmpty) return item.net.trim();
      if (key == 'designname' && item.design.trim().isNotEmpty) return item.design.trim();
      if (key == 'productname' && item.name.trim().isNotEmpty) return item.name.trim();
      if (key == 'itemcode' && item.itemCode.trim().isNotEmpty) return item.itemCode.trim();
      final value = item.extras[key]?.trim() ?? '';
      if (value.isNotEmpty && value.toLowerCase() != 'null') return value;
    }
    return '';
  }

  void _applySku(String sku) {
    final key = sku.trim().toLowerCase();
    final pieces = _skuStock[key] ?? const <StockItem>[];
    _named('category')?.clear();
    _named('product')?.clear();
    if (pieces.isNotEmpty) {
      for (final field in _middle) {
        if (_isSku(field)) continue;
        final shown = _stockValue(pieces, field.key);
        if (shown.isEmpty) continue;
        _line[field.key]?.text = shown;
      }
    }
    final link = _skuLinks[key];
    if (link != null) {
      if ((_named('category')?.text.trim().isEmpty ?? true) && link.category.isNotEmpty) {
        _named('category')?.text = link.category;
      }
      if ((_named('product')?.text.trim().isEmpty ?? true) && link.product.isNotEmpty) {
        _named('product')?.text = link.product;
      }
    }
    final option = _option('sku', sku);
    if (option != null) {
      void fill(String name, String value) {
        if (value.isEmpty) return;
        if (_named(name)?.text.trim().isEmpty ?? true) _named(name)?.text = value;
      }

      fill('category', option.category);
      fill('product', option.product);
      fill('design', option.design);
      fill('purity', option.purity);
    }
    for (final name in const ['category', 'product', 'design', 'purity']) {
      _ensureFirst(name);
    }
    _reprice();
  }

  void _ensureFirst(String key) {
    final controller = _named(key);
    final options = _choiceList(key);
    if (controller == null || controller.text.trim().isNotEmpty) return;
    if (options.isEmpty) return;
    controller.text = options.first;
  }

  void _selectDefaults() {
    if (!mounted) return;
    if (widget.id > 0 && _items.isNotEmpty) {
      _loadItem(0);
      setState(() {});
      return;
    }
    final sku = _named('sku');
    final options = _choiceList('sku');
    if (sku != null && sku.text.trim().isEmpty && options.isNotEmpty) {
      sku.text = options.first;
      _applySku(options.first);
    } else {
      for (final name in const ['category', 'product', 'design', 'purity']) {
        _ensureFirst(name);
      }
      _reprice();
    }
    setState(() {});
  }

  bool _priced(String key, [String label = '']) {
    const names = [
      'totalwt',
      'packingwt',
      'tagwt',
      'grosswt',
      'stonewt',
      'diamondwt',
      'netwt',
      'ratepergram',
      'finepercent',
      'wastagepercent',
      'wastagewt',
      'makingpergram',
      'makingpercentage',
      'fixedmaking',
      'fixedwastage',
      'stoneamount',
      'diamondamount',
    ];
    for (final name in names) {
      if (_same(key, label, name)) return true;
    }
    return false;
  }

  void _markEdit(String key, [String label = '']) {
    _lastEdit = key;
    _lastEditLabel = label;
    if (key.isEmpty && label.isEmpty) return;
    if (_same(key, label, 'netwt')) _holdNet = true;
    if (_same(key, label, 'grosswt')) {
      _holdGross = true;
      _holdNet = false;
    }
    if (_same(key, label, 'totalwt') || _same(key, label, 'packingwt') || _same(key, label, 'tagwt')) {
      _holdGross = false;
      _holdNet = false;
    }
    if (_same(key, label, 'stonewt') || _same(key, label, 'diamondwt')) _holdNet = false;
    if (_same(key, label, 'wastagewt')) _holdWastage = true;
    if (_same(key, label, 'wastagepercent') || _same(key, label, 'fixedwastage')) _holdWastage = false;
  }

  bool _lockGross(String edited, [String label = '']) {
    if (_same(edited, label, 'grosswt')) return true;
    if (_same(edited, label, 'totalwt') || _same(edited, label, 'packingwt') || _same(edited, label, 'tagwt')) return false;
    return _holdGross || _copiedTotal();
  }

  bool _lockNet(String edited, [String label = '']) {
    if (_same(edited, label, 'netwt')) return true;
    if (_same(edited, label, 'grosswt') ||
        _same(edited, label, 'totalwt') ||
        _same(edited, label, 'packingwt') ||
        _same(edited, label, 'tagwt') ||
        _same(edited, label, 'stonewt') ||
        _same(edited, label, 'diamondwt')) {
      return false;
    }
    return _holdNet;
  }

  void _reprice({String edited = '', String editedLabel = ''}) {
    _markEdit(edited, editedLabel);
    if (_same(edited, editedLabel, 'packingwt') || _same(edited, editedLabel, 'tagwt')) {
      final totalBox = _named('totalWt');
      final grossBox = _named('grossWt');
      final netBox = _named('netWt');
      final totalNumber = double.tryParse(totalBox?.text.trim() ?? '') ?? 0;
      final grossNumber = double.tryParse(grossBox?.text.trim() ?? '') ?? 0;
      final netNumber = double.tryParse(netBox?.text.trim() ?? '') ?? 0;
      if (totalBox != null && totalNumber <= 0 && grossNumber > 0) {
        totalBox.text = grossBox!.text.trim();
      } else if (totalBox != null && totalNumber <= 0 && grossNumber <= 0 && netNumber > 0) {
        totalBox.text = netBox!.text.trim();
      }
    }
    final extras = <String, String>{};
    for (final field in _middle) {
      _storeLine(extras, field, _line[field.key]?.text.trim() ?? '');
    }
    final grossText = _named('grossWt')?.text.trim() ?? '';
    final netText = _named('netWt')?.text.trim() ?? '';
    final total = double.tryParse(extras['totalwt'] ?? '') ?? 0;
    final gross = double.tryParse(grossText) ?? 0;
    final net = double.tryParse(netText) ?? 0;
    final stone = double.tryParse(extras['stonewt'] ?? '') ?? 0;
    final diamond = double.tryParse(extras['diamondwt'] ?? '') ?? 0;
    final tag = double.tryParse(extras['tagwt'] ?? extras['tagweight'] ?? '') ?? 0;
    final fine = double.tryParse(extras['finepercent'] ?? extras['finepercentage'] ?? '') ?? 0;
    final wastage = double.tryParse(extras['wastagewt'] ?? extras['wastageweight'] ?? '') ?? 0;
    if (edited.isEmpty && total == 0 && gross == 0 && net == 0 && stone == 0 && diamond == 0 && tag == 0 && fine == 0 && wastage == 0) {
      return;
    }
    final priced = priceGrnLine(
      StockItem(
        itemCode: _named('sku')?.text.trim() ?? '',
        name: _named('product')?.text.trim() ?? '',
        gross: grossText,
        net: netText,
        design: _named('design')?.text.trim() ?? '',
        extras: extras,
      ),
      lockGross: _lockGross(edited, editedLabel),
      lockNet: _lockNet(edited, editedLabel),
      lockWastage: _holdWastage,
    );
    void put(String key, String? value) {
      if (_token(key) == _token(edited) || value == null || value.isEmpty) return;
      final controller = _named(key);
      if (controller == null || controller.text == value) return;
      controller.text = value;
    }

    put('grossWt', priced.gross);
    put('netWt', priced.net);
    put('fineWt', priced.extras['finewt']);
    put('wastageWt', priced.extras['wastagewt']);
    put('fineWastageWt', priced.extras['finewastagewt']);
    put('metalAmount', priced.extras['metalamt']);
    put('totalMakingAmount', priced.extras['makingamt']);
    put('itemAmount', priced.extras['itemamt']);
  }

  String _stockValue(List<StockItem> pieces, String key) {
    const aliases = <String, List<String>>{
      'category': ['categoryname', 'category'],
      'product': ['productname', 'name'],
      'design': ['designname', 'design'],
      'purity': ['purityname', 'purity'],
      'totalWt': ['totalwt', 'totalweight'],
      'packingWt': ['packingwt', 'packingweight'],
      'grossWt': ['grosswt', 'grossweight'],
      'stoneWt': ['stonewt', 'totalstoneweight', 'stoneweight'],
      'diamondWt': ['diamondwt', 'diamondweight', 'totaldiamondweight'],
      'netWt': ['netwt', 'netweight'],
      'qty': ['qty', 'quantity'],
      'pieces': ['pieces', 'pcs'],
      'ratePerGram': ['ratepergram', 'metalrate', 'rate'],
      'finePercent': ['finepercent'],
      'wastagePercent': ['wastagepercent'],
      'makingPerGram': ['makingpergram'],
      'fixedWastage': ['fixedwastage'],
      'fixedMaking': ['fixedmaking', 'makingfixedamt', 'makingfixedamount'],
      'stonePcs': ['stonepcs', 'totalstonepieces'],
      'stoneAmount': ['stoneamount', 'stoneamt', 'totalstoneamount'],
      'hallmarkAmount': ['hallmarkamount', 'huidamount'],
      'clipQty': ['clipqty'],
      'clipWt': ['clipwt'],
      'tagWt': ['tagwt', 'totaltagweight'],
      'findingWt': ['findingwt', 'totalfindingweight'],
      'lanyardWt': ['lanyardwt', 'totallanyardweight'],
      'pouchWt': ['pouchwt'],
      'metalAmount': ['metalamount', 'metalamt'],
      'totalMakingAmount': ['totalmakingamount', 'makingamt', 'makingamount'],
      'itemAmount': ['itemamount', 'itemamt', 'totalitemamt', 'totalitemamount'],
      'fineWt': ['finewt'],
      'wastageWt': ['wastagewt'],
      'fineWastageWt': ['finewastagewt', 'totalfinewithwstagewt'],
      'testing': ['testing'],
      'images': ['images', 'image'],
      'diamondAmount': ['diamondamount', 'diamondamt', 'totaldiamondamount'],
    };
    final token = _token(key);
    String? aliasName;
    for (final name in aliases.keys) {
      if (_token(name) == token) {
        aliasName = name;
        break;
      }
    }
    final keys = aliases[key] ?? (aliasName == null ? null : aliases[aliasName]) ?? [_lineToken(key)];
    if (pieces.length == 1 || !_sums(key)) {
      for (final piece in pieces) {
        final value = _pieceText(piece, keys);
        if (value.isNotEmpty) return value;
      }
      return '';
    }
    var total = 0.0;
    var any = false;
    for (final piece in pieces) {
      final value = double.tryParse(_pieceText(piece, keys).replaceAll(',', ''));
      if (value == null) continue;
      total += value;
      any = true;
    }
    if (!any) return '';
    final countKey = _token(key);
    if (countKey == 'pieces' || countKey == 'qty' || countKey == 'stonepcs' || countKey == 'clipqty') {
      return total.toStringAsFixed(0);
    }
    return total.toStringAsFixed(3);
  }

  bool _sums(String key) {
    return const {
      'totalwt',
      'packingwt',
      'grosswt',
      'stonewt',
      'diamondwt',
      'netwt',
      'qty',
      'pieces',
      'stonepcs',
      'stoneamount',
      'hallmarkamount',
      'clipqty',
      'clipwt',
      'tagwt',
      'findingwt',
      'lanyardwt',
      'pouchwt',
      'metalamount',
      'totalmakingamount',
      'itemamount',
      'finewt',
      'wastagewt',
      'finewastagewt',
      'diamondamount',
      'fixedmaking',
      'fixedwastage',
    }.contains(_token(key));
  }

  Widget _lineCell(QuotationField field) {
    if (_isBranch(field) || _isDate(field) || _isInvoice(field) || _isLot(field) || _isOrderNo(field)) {
      return _topCell(field);
    }
    final controller = _line[field.key];
    if (controller == null) return const SizedBox.shrink();
    final options = _fieldOptions(field);
    final drop = _isChoice(field) && options.isNotEmpty;
    final number = field.type.toLowerCase().contains('number') || _priced(field.key, field.label);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(_fieldTitle(field)),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          readOnly: drop,
          showCursor: !drop,
          style: const TextStyle(color: Color(0xFF20201F), fontSize: 14),
          onTap: drop ? () => _pickChoice(field) : null,
          onChanged: drop ? null : (value) {
            if (_isSku(field)) {
              _applySku(value);
            } else if (_priced(field.key, field.label)) {
              _reprice(edited: field.key, editedLabel: field.label);
            }
            _syncSelected();
            setState(() {});
          },
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
          inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
          decoration: _cellBox(suffixIcon: drop ? const Icon(Icons.arrow_drop_down) : null),
        ),
      ],
    );
  }

  Future<void> _pickChoice(QuotationField field) async {
    final options = _fieldOptions(field);
    if (options.isEmpty) {
      _toast('This list has no values.');
      return;
    }
    var query = '';
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheet) {
            final shown = query.trim().isEmpty
                ? options
                : [
                    for (final option in options)
                      if (option.toLowerCase().contains(query.trim().toLowerCase())) option,
                  ];
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.7,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                      child: Row(
                        children: [
                          Expanded(child: Text(tr(_fieldTitle(field)), style: _gText(size: 16, weight: FontWeight.w600))),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close, size: 20, color: Color(0xFF20201F)),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(
                        style: const TextStyle(color: Color(0xFF20201F), fontSize: 16),
                        decoration: const InputDecoration(
                          hintText: 'Search',
                          hintStyle: TextStyle(color: Color(0xFF6D6B66)),
                          isDense: true,
                          filled: true,
                          fillColor: Color(0xFFF9F8F6),
                        ),
                        onChanged: (value) => setSheet(() => query = value),
                      ),
                    ),
                    Expanded(
                      child: shown.isEmpty
                          ? const Center(child: Text('No matches', style: TextStyle(color: Color(0xFF20201F), fontSize: 16)))
                          : ListView(
                              children: [
                                for (final option in shown)
                                  ListTile(
                                    title: Text(option, style: const TextStyle(color: Color(0xFF20201F), fontSize: 16)),
                                    onTap: () => Navigator.pop(sheetContext, option),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (selected == null || !mounted) return;
    setState(() {
      _line[field.key]?.text = selected;
      if (_isSku(field)) {
        _applySku(selected);
      } else if (_priced(field.key, field.label)) {
        _reprice(edited: field.key, editedLabel: field.label);
      }
      _syncSelected();
    });
  }

  void _loadItem(int index) {
    if (index < 0 || index >= _items.length) return;
    _selectedItem = index;
    final item = _items[index];
    for (final field in _middle) {
      final controller = _line[field.key];
      if (controller == null) continue;
      controller.text = _fieldText(item, field);
    }
    _holdGross = true;
    _holdNet = true;
    _lastEdit = '';
    _lastEditLabel = '';
    double saved(List<String> keys) {
      for (final key in keys) {
        final number = double.tryParse((item.extras[key] ?? '').replaceAll(',', ''));
        if (number != null) return number;
      }
      return 0;
    }

    final wastagePercent = saved(const ['wastagepercent', 'wastagepercentage']);
    final fixedWastage = saved(const ['fixedwastage', 'makingfixedwastage', 'fixwastage']);
    final wastage = saved(const ['wastagewt', 'wastageweight']);
    _holdWastage = wastagePercent == 0 && fixedWastage == 0 && wastage > 0;
  }

  StockItem _formLine({StockItem? previous, bool? lockGross, bool? lockNet}) {
    final sku = _named('sku')?.text.trim() ?? '';
    final product = _named('product')?.text.trim() ?? '';
    final extras = <String, String>{};
    for (final field in _middle) {
      _storeLine(extras, field, _line[field.key]?.text.trim() ?? '');
    }
    extras['categoryname'] = _named('category')?.text.trim() ?? previous?.extras['categoryname'] ?? '';
    extras['productname'] = product.isEmpty ? (previous?.name ?? '') : product;
    extras['purityname'] = _named('purity')?.text.trim() ?? previous?.extras['purityname'] ?? '';
    extras['designname'] = _named('design')?.text.trim() ?? previous?.design ?? '';
    extras['sku'] = sku.isEmpty ? (previous == null ? '' : _skuOf(previous)) : sku;
    final copied = previous?.extras['totalfromgross'] ?? '';
    if (copied.isNotEmpty) {
      final now = double.tryParse((extras['totalwt'] ?? '').replaceAll(',', '')) ?? 0;
      final copiedNumber = double.tryParse(copied.replaceAll(',', '')) ?? 0;
      if (now <= 0 || (now - copiedNumber).abs() < 0.0005) extras['totalfromgross'] = copied;
    }
    final keptId = previous?.extras['grnlineid'] ?? '';
    if (keptId.isNotEmpty) extras['grnlineid'] = keptId;
    final keptCode = previous?.itemCode.trim() ?? '';
    final code = keptCode.isEmpty || keptCode.startsWith('line-') ? sku : keptCode;
    final keptRfid = previous?.rfid.trim() ?? '';
    return _withIds(
      priceGrnLine(
        StockItem(
          itemCode: code,
          name: product.isEmpty ? (previous?.name ?? '') : product,
          rfid: keptRfid.isEmpty ? 'line-${DateTime.now().microsecondsSinceEpoch}' : keptRfid,
          gross: _named('grossWt')?.text.trim() ?? previous?.gross ?? '',
          net: _named('netWt')?.text.trim() ?? previous?.net ?? '',
          design: _named('design')?.text.trim() ?? previous?.design ?? '',
          extras: extras,
        ),
        lockGross: lockGross ?? _lockGross(_lastEdit, _lastEditLabel),
        lockNet: lockNet ?? _lockNet(_lastEdit, _lastEditLabel),
        lockWastage: _holdWastage,
      ),
    );
  }

  void _syncSelected() {
    final index = _selectedItem;
    if (index == null || index < 0 || index >= _items.length) return;
    _items[index] = _formLine(previous: _items[index]);
  }

  void _addLine() {
    final index = _selectedItem;
    final selected = index != null && index >= 0 && index < _items.length;
    if (!_canAdd && !selected) return;
    final totalBox = _named('totalWt');
    final grossBox = _named('grossWt');
    final packing = double.tryParse(_named('packingWt')?.text.trim() ?? '') ?? 0;
    final tag = double.tryParse(_named('tagWt')?.text.trim() ?? '') ?? 0;
    final totalNumber = double.tryParse(totalBox?.text.trim() ?? '') ?? 0;
    final grossNumber = double.tryParse(grossBox?.text.trim() ?? '') ?? 0;
    if (totalBox != null && totalNumber <= 0 && grossNumber > 0 && (packing > 0 || tag > 0)) {
      totalBox.text = grossBox!.text.trim();
    }
    final keepGross = _same(_lastEdit, _lastEditLabel, 'grosswt');
    final line = _formLine(previous: selected ? _items[index] : null, lockGross: keepGross, lockNet: false);
    setState(() {
      if (selected) {
        _items[index] = line;
      } else {
        _items.add(line);
      }
      _clearLine(restoreSku: widget.id == 0);
    });
  }

  void _clearLine({bool restoreSku = true}) {
    _selectedItem = null;
    _holdGross = false;
    _holdNet = false;
    _holdWastage = false;
    _lastEdit = '';
    _lastEditLabel = '';
    for (final controller in _line.values) {
      controller.clear();
    }
    if (!restoreSku) return;
    final options = _choiceList('sku');
    final sku = _named('sku');
    if (sku != null && options.isNotEmpty) {
      sku.text = options.first;
      _applySku(options.first);
    }
  }

  String _lineToken(String key) => key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  Widget _posSummary() {
    var totalWt = 0.0;
    var gross = 0.0;
    var amount = 0.0;
    for (final item in _items) {
      totalWt += double.tryParse(_value(item, 'totalWt')) ?? 0;
      gross += double.tryParse(_value(item, 'grossWt')) ?? 0;
      amount += double.tryParse(_value(item, 'itemAmount')) ?? 0;
    }
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.fieldBorder),
      ),
      child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(
            children: [
              Row(
                children: [
                  const Icon(Icons.receipt_long_outlined, color: AppColors.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(tr('Summary'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  ),
                  Text(
                    '${_items.length}',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.goldText),
                  ),
                  IconButton(
                    tooltip: tr('Summary'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => showQuotationItemsPopup(
                      context,
                      items: _items,
                      gstApplied: false,
                      gstFraction: 0,
                      orderLines: [for (final item in _items) _popupLines(item)],
                    ),
                    icon: const Icon(Icons.chevron_right, color: AppColors.muted),
                  ),
                ],
              ),
              const Divider(height: 12),
              Row(
                children: [
                  _metric('Qty', '${_items.length}'),
                  _metric(tr('Total Wt'), '${totalWt.toStringAsFixed(3)} g'),
                  _metric(tr('Gross Wt'), '${gross.toStringAsFixed(3)} g'),
                  _metric(tr('Amount'), '₹ ${amount.toStringAsFixed(2)}', alignEnd: true),
                ],
              ),
              const SizedBox(height: 6),
              for (var index = 0; index < _items.length; index++)
                Material(
                  color: _selectedItem == index ? const Color(0xFFF8F2E6) : Colors.transparent,
                  child: InkWell(
                    onTap: () => setState(() => _loadItem(index)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              _rowLabel(_items[index]),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFF20201F), fontWeight: FontWeight.w600, height: 1.25),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: tr(AppStrings.removeThisPiece),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() {
                            _items.removeAt(index);
                            if (_selectedItem == index) {
                              _selectedItem = null;
                            } else if (_selectedItem != null && index < _selectedItem!) {
                              _selectedItem = _selectedItem! - 1;
                            }
                          }),
                          icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFA27361)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
    );
  }

  Widget _metric(String label, String value, {bool alignEnd = false}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  List<(String, String)> _popupLines(StockItem item) {
    final lines = <(String, String)>[];
    for (final field in _middle) {
      final value = _shown(_value(item, field.key));
      if (value == '—') continue;
      lines.add((field.label, value));
    }
    return lines;
  }

  Widget _saveBar() {
    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _canAdd || _selectedItem != null ? AppHaptics.press(_addLine) : null,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(tr('Add')),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF20201E),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFB7B2A8),
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: AppHaptics.press(_saving ? null : _save),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF20201E),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    _saving
                        ? (widget.id > 0 ? 'Updating' : tr('Saving'))
                        : (widget.id > 0 ? tx('update', AppStrings.updateRates) : tx('saveGrn', AppStrings.saveGrn)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _rowLabel(StockItem item) {
    final title = _lineTitle(item);
    final bits = <String>[
      if (_value(item, 'totalWt').trim().isNotEmpty) 'Total ${_value(item, 'totalWt')}',
      if (_value(item, 'grossWt').trim().isNotEmpty) 'Gross ${_value(item, 'grossWt')}',
      if (_value(item, 'netWt').trim().isNotEmpty) 'Net ${_value(item, 'netWt')}',
    ];
    if (bits.isEmpty) return title;
    return '$title\n${bits.join(' · ')}';
  }

  String _fieldText(StockItem item, QuotationField field) {
    if (_isSku(field) || _matches(field.key, 'sku') || _matches(field.label, 'sku')) return _skuOf(item);
    if (_matches(field.key, 'category') || _matches(field.label, 'category')) return _value(item, 'category');
    if (_matches(field.key, 'product') || _matches(field.label, 'product')) return _value(item, 'product');
    if (_matches(field.key, 'design') || _matches(field.label, 'design')) return _value(item, 'design');
    if (_matches(field.key, 'purity') || _matches(field.label, 'purity')) return _value(item, 'purity');
    if (_matches(field.key, 'grosswt') || _matches(field.label, 'grosswt')) return _value(item, 'grossWt');
    if (_matches(field.key, 'netwt') || _matches(field.label, 'netwt')) return _value(item, 'netWt');
    if (_matches(field.key, 'totalwt') || _matches(field.label, 'totalwt')) return _value(item, 'totalWt');
    const weights = [
      'packingwt',
      'tagwt',
      'stonewt',
      'diamondwt',
      'finepercent',
      'wastagepercent',
      'wastagewt',
      'finewt',
      'finewastagewt',
      'fixedwastage',
    ];
    for (final name in weights) {
      if (_same(field.key, field.label, name)) return _value(item, name);
    }
    return _value(item, field.key);
  }

  String _lineTitle(StockItem item) {
    final sku = _skuOf(item);
    final category = _value(item, 'category').trim();
    if (sku.isNotEmpty && category.isNotEmpty) return '$sku · $category';
    if (sku.isNotEmpty) return sku;
    if (category.isNotEmpty) return category;
    return item.itemCode;
  }

  String _value(StockItem item, String key) {
    final token = key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    String extra(List<String> keys) {
      for (final name in keys) {
        final value = item.extras[name];
        if (value != null && value.isNotEmpty) return value;
      }
      return '';
    }

    final productName = item.name.trim().isNotEmpty ? item.name.trim() : extra(const ['productname', 'product']);
    final designName = item.design.trim().isNotEmpty ? item.design.trim() : extra(const ['designname', 'design']);
    final gross = item.gross.trim().isNotEmpty ? item.gross.trim() : extra(const ['grosswt', 'grossweight']);
    final net = item.net.trim().isNotEmpty ? item.net.trim() : extra(const ['netwt', 'netweight']);
    return switch (token) {
      'itemcode' || 'sku' || 'stockkeepingunit' || 'entersku' => _skuOf(item).isNotEmpty
          ? _skuOf(item)
          : (item.itemCode.startsWith('grn-') || item.itemCode.startsWith('line-') ? '' : item.itemCode),
      'product' || 'productname' || 'productid' => productName,
      'design' || 'designname' || 'designid' => designName,
      'grosswt' || 'grossweight' => gross,
      'netwt' || 'netweight' => net,
      'totalwt' || 'totalweight' => extra(const ['totalwt', 'totalweight']),
      'category' || 'categoryname' || 'categoryid' => extra(const ['categoryname', 'category']),
      'purity' || 'purityname' || 'purityid' => extra(const ['purityname', 'purity']),
      'pieces' || 'qty' || 'quantity' => extra(const ['pieces', 'qty', 'quantity']),
      'diamondwt' || 'diamondweight' || 'totaldiamondweight' => extra(const ['diamondweight', 'diamondwt', 'totaldiamondweight']),
      'finepercent' || 'finepercentage' || 'fineper' || 'fine' => extra(const ['finepercent', 'finepercentage', 'fineper']),
      'wastagepercent' || 'wastagepercentage' || 'wastage' => extra(const ['wastagepercent', 'wastagepercentage']),
      'wastagewt' || 'wastageweight' => extra(const ['wastagewt', 'wastageweight']),
      'finewt' || 'fineweight' => extra(const ['finewt', 'fineweight']),
      'finewastagewt' || 'finewastageweight' => extra(const ['finewastagewt', 'totalfinewithwstagewt', 'finewastageweight']),
      'ratepergram' => extra(const ['metalrate', 'ratepergram', 'rate']),
      'makingpergram' => extra(const ['makingpergram']),
      'makingpercentage' => extra(const ['makingpercentage', 'makingpercent']),
      'fixedmaking' => extra(const ['makingfixedamt', 'fixedmaking']),
      'stoneamount' => extra(const ['stoneamount', 'stoneamt']),
      'diamondamount' => extra(const ['diamondamount', 'diamondamt']),
      'metalamount' => extra(const ['metalamt', 'metalamount']),
      'itemamount' || 'amount' => extra(const ['itemamount', 'itemamt', 'totalitemamt', 'totalitemamount']),
      'hallmarkamount' => extra(const ['hallmarkamount', 'huidamount']),
      'packingwt' || 'packingweight' || 'packing' || 'packwt' => extra(const ['packingwt', 'packingweight']),
      'tagwt' || 'tagweight' || 'tag' => extra(const ['tagwt', 'tagweight']),
      'stonewt' || 'stoneweight' || 'totalstoneweight' => extra(const ['stonewt', 'stoneweight', 'totalstoneweight']),
      _ => extra([token]),
    };
  }

  InputDecoration _cellBox({Widget? suffixIcon}) {
    return InputDecoration(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      suffixIcon: suffixIcon,
      suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 32),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.fieldBorder)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.fieldBorder)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.goldText)),
    );
  }
}

TextStyle _gText({
  required double size,
  FontWeight weight = FontWeight.w400,
  Color color = const Color(0xFF20201F),
  double? height,
  double? letterSpacing,
}) {
  return TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Noto Sans Devanagari', 'Noto Sans Arabic', 'Noto Naskh Arabic', 'Roboto'],
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
    decoration: TextDecoration.none,
  );
}

OutlineInputBorder _gBorder(Color color) {
  return OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(10)),
    borderSide: BorderSide(color: color),
  );
}

class _VendorSheet extends StatefulWidget {
  const _VendorSheet({
    required this.vendors,
    required this.branchId,
    required this.branchName,
  });

  final List<GrnVendor> vendors;
  final int branchId;
  final String branchName;

  @override
  State<_VendorSheet> createState() => _VendorSheetState();
}

class _VendorSheetState extends State<_VendorSheet> {
  final TextEditingController _query = TextEditingController();
  late List<GrnVendor> _matches;

  @override
  void initState() {
    super.initState();
    _matches = _filter('');
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<GrnVendor> _filter(String query) {
    final wanted = query.trim().toLowerCase();
    final rows = [...widget.vendors]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (wanted.isEmpty) return rows;
    return [
      for (final vendor in rows)
        if (vendor.name.toLowerCase().contains(wanted) || _vendorMobile(vendor).toLowerCase().contains(wanted))
          vendor,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.7;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: _query,
              style: _gText(size: 12),
              decoration: InputDecoration(
                hintText: tx('vendorName', 'Vendor name'),
                hintStyle: _gText(size: 12, color: const Color(0xFF8C7B57)),
                prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF8C7B57)),
                filled: true,
                fillColor: AppColors.white,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: _gBorder(const Color(0xFFDAD5CA)),
                enabledBorder: _gBorder(const Color(0xFFDAD5CA)),
                focusedBorder: _gBorder(const Color(0xFF967431)),
              ),
              onChanged: (value) => setState(() => _matches = _filter(value)),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _matches.length,
              itemBuilder: (context, index) {
                final vendor = _matches[index];
                final mobile = _vendorMobile(vendor);
                return ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(vendor.name, style: _gText(size: 14, weight: FontWeight.w600)),
                  subtitle: Text(
                    mobile.isEmpty ? tr('No mobile') : mobile,
                    style: _gText(size: 11, color: const Color(0xFF6D6B66)),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(context, vendor),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: TextButton.icon(
              onPressed: _addVendor,
              icon: const Icon(Icons.add),
              label: Text(tx('addVendor', AppStrings.addVendor), style: _gText(size: 13, weight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addVendor() async {
    final created = await Navigator.push<GrnVendor>(
      context,
      MaterialPageRoute(
        builder: (_) => AddVendorPage(branchId: widget.branchId, branchName: widget.branchName),
      ),
    );
    if (created == null || !mounted) return;
    Navigator.pop(context, created);
  }
}

String _vendorMobile(GrnVendor vendor) {
  for (final key in const ['ContactNo', 'Mobile', 'MobileNo', 'Phone', 'AlternateMobile']) {
    for (final entry in vendor.source.entries) {
      if (entry.key.toString().toLowerCase() != key.toLowerCase()) continue;
      final text = '${entry.value ?? ''}'.trim();
      if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
    }
  }
  return '';
}

bool _flag(Object? value) {
  final text = '$value'.trim().toLowerCase();
  return value == true || text == 'true' || text == '1' || text == 'yes';
}

String _day(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

String _shortDate(String raw) {
  final text = raw.trim();
  if (text.length >= 10) return text.substring(0, 10);
  return text;
}
