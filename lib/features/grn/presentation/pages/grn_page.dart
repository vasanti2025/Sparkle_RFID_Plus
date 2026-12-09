import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/locale/feature_strings.dart';
import '../../../../core/locale/oq_text.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/skeleton_list.dart';
import '../../../../core/utils/result.dart';
import '../../../quotation/domain/entities/quotation_field.dart';
import '../../../quotation/domain/entities/stock_item.dart';
import '../../../quotation/presentation/widgets/quotation_items_popup.dart';
import '../../data/grn_api.dart';
import '../../data/grn_static_fields.dart';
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

  final _api = GrnApi();
  final _query = TextEditingController();
  List<GrnListRow> _rows = const [];
  List<(String, String)> _columns = grnVisibleColumns(const []);
  var _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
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
      final rows = await _api.list(clientCode: clientCode, branchId: AppSession.branchId);
      List<({String key, String label})> saved = const [];
      try {
        saved = await _api.visibleColumns(clientCode: clientCode, userId: AppSession.userId);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _columns = grnVisibleColumns(saved);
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
      for (final column in _columns) {
        if (_plain(row, column.$1).toLowerCase().contains(query)) return true;
      }
      return '${row.id}'.contains(query);
    }).toList();
  }

  Future<void> _open({int id = 0}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => GrnEditorPage(id: id)),
    );
    if (saved == true) _load();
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
    final number = _plain(row, 'InvoiceNo');
    final when = _listDate(_plain(row, 'PurchaseDate'));
    final lot = _plain(row, 'LotNumber');
    final pieces = _plain(row, 'Quantity');
    final gross = _weight(_plain(row, 'TotalGrossWt'));
    final net = _weight(_plain(row, 'TotalNetWt'));
    final amount = _plain(row, 'TotalPurchaseAmount');
    final title = vendor.isEmpty ? (number.isEmpty ? 'GRN ${row.id}' : number) : vendor;
    final shown = {
      'VendorName',
      'InvoiceNo',
      'PurchaseDate',
      'LotNumber',
      'Quantity',
      'TotalGrossWt',
      'TotalNetWt',
      'TotalPurchaseAmount',
    };
    final extra = <String>[
      for (final column in _columns)
        if (!shown.contains(column.$1) && _plain(row, column.$1).isNotEmpty)
          '${column.$2} ${_plain(row, column.$1)}',
    ];
    final pieceCount = int.tryParse(pieces.split('.').first) ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.fromLTRB(15, 8, 6, 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2DDD1)),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: AppHaptics.press(() => _open(id: row.id)),
            child: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6, right: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                            if (number.isNotEmpty && number != title) number,
                            if (when.isNotEmpty) when,
                            if (lot.isNotEmpty) '${tr('Lot No')} $lot',
                            ...extra,
                          ].join('\n'),
                          style: _gText(size: 10, color: const Color(0xFF7B7467), height: 1.7),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 16, color: Color(0xFFEEE9DF)),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${pieceCount == 0 && pieces.isEmpty ? '—' : pieces} ${pieceCount == 1 ? tr(AppStrings.piece) : tr(AppStrings.pieces)}'
                  ' · ${tr(AppStrings.grossShort)} $gross g'
                  '${net == '—' ? '' : ' · ${tr(AppStrings.netWeight)} $net g'}',
                  style: _gText(size: 11, color: const Color(0xFF685F4E)),
                ),
              ),
              if (amount.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(amount, style: _gText(size: 11, weight: FontWeight.w600, color: const Color(0xFF685F4E))),
                ),
            ],
          ),
        ],
      ),
    );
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
    if (raw.isEmpty || raw.toLowerCase() == 'null') return '';
    final lower = raw.toLowerCase();
    if (lower == 'true') return 'Yes';
    if (lower == 'false') return 'No';
    return raw;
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
  final _lookup = TextEditingController();
  final _invoice = TextEditingController();
  final _lot = TextEditingController();
  final _order = TextEditingController();
  final _date = TextEditingController();
  final _extra = <String, TextEditingController>{};

  final _top = grnFields('top');
  final _summary = grnFields('summary');

  List<GrnVendor> _vendors = const [];
  List<({int id, String name})> _branches = const [];
  List<StockItem> _items = [];
  int? _vendorId;
  int? _branchId;
  var _addToStock = false;
  var _hallmarked = false;
  var _loading = true;
  var _saving = false;
  var _reading = false;
  var _seen = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _date.text = _day(DateTime(today.year, today.month, today.day));
    for (final field in _top) {
      if (_knownTop(field)) continue;
      _extra[field.key] = TextEditingController();
    }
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
    _lookup.dispose();
    _invoice.dispose();
    _lot.dispose();
    _order.dispose();
    _date.dispose();
    for (final controller in _extra.values) {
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
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ServerException ? error.message : 'GRN could not be opened.';
      });
    }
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
      _vendorId = vendorId > 0 ? vendorId : _vendorId;
      if (branchId > 0) _branchId = branchId;
      _items = loaded.items;
    });
  }

  Future<void> _scan() async {
    if (_reading || _saving) return;
    final typed = _lookup.text.trim();
    if (!RfidService.instance.isSupported) {
      if (typed.isEmpty) {
        _toast(tr('Enter an RFID or item code, then scan or use +.'));
        return;
      }
      await _findAndAdd(typed);
      return;
    }
    setState(() {
      _reading = true;
      _seen = 0;
    });
    final read = await _tray.collect(
      onCount: (count) {
        if (mounted) setState(() => _seen = count);
      },
    );
    if (!mounted) return;
    if (read.error != null || read.codes.isEmpty) {
      setState(() => _reading = false);
      if (typed.isNotEmpty) {
        await _findAndAdd(typed);
        return;
      }
      _toast(read.error ?? tr('No tag found'));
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
      _lookup.clear();
      _reading = false;
    });
    if (added == 0) {
      _toast(matches.isEmpty ? 'Tags scanned but items were not found in stock.' : 'Already on this GRN');
    }
  }

  Future<void> _findAndAdd(String query) async {
    final result = await Injection.quotations.searchStock(
      clientCode: AppSession.clientCode,
      query: query,
    );
    if (!mounted) return;
    switch (result) {
      case Success(:final data) when data.isNotEmpty:
        _addItem(data.first);
      case Success():
        _toast(tr('No matching item'));
      case Error(:final failure):
        _toast(failure.message);
    }
  }

  void _addItem(StockItem item) {
    if (_items.any((current) => current.identity == item.identity)) {
      _toast('Already on this GRN');
      return;
    }
    setState(() {
      _items.add(item);
      _lookup.clear();
    });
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

  Future<void> _addVendor() async {
    final created = await Navigator.push<GrnVendor>(
      context,
      MaterialPageRoute(builder: (_) => const AddVendorPage()),
    );
    if (created == null || !mounted) return;
    setState(() {
      final next = [..._vendors.where((vendor) => vendor.id != created.id), created];
      next.sort((a, b) => a.name.compareTo(b.name));
      _vendors = next;
      _vendorId = created.id;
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
        items: _items,
      );
      if (!mounted) return;
      _toast(widget.id > 0 ? tx('grnUpdated', AppStrings.grnUpdated) : tx('grnSaved', AppStrings.grnSaved));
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
                            for (final field in _top) _topField(field),
                            const SizedBox(height: 8),
                            _scanRow(),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Text(
                                  tr(AppStrings.selectedJewellery).toUpperCase(),
                                  style: _gText(size: 12, weight: FontWeight.w700, letterSpacing: 0.4),
                                ),
                                const Spacer(),
                                Text(
                                  '${_items.length} ${_items.length == 1 ? tr(AppStrings.piece) : tr(AppStrings.pieces)}',
                                  style: _gText(size: 12, color: const Color(0xFF6D6B66)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _grid(),
                            const SizedBox(height: 8),
                            _summaryLines(),
                          ],
                        ),
                      ),
                      _saveBar(),
                    ],
                  ),
      ),
    );
  }

  bool _knownTop(QuotationField field) {
    final kind = field.type.toLowerCase();
    if (kind.contains('date') || kind.contains('check')) return true;
    return const {
      'vendorName',
      'branchId',
      'invoiceNo',
      'lotNo',
      'orderNo',
      'purchaseDate',
      'addToStock',
      'isHallmarked',
    }.contains(field.key);
  }

  Widget _topField(QuotationField field) {
    final kind = field.type.toLowerCase();
    if (field.key == 'vendorName') return _vendorField(field.label);
    if (field.key == 'branchId') return _branchField(field.label);
    if (kind.contains('date') || field.key == 'purchaseDate') return _dateField(field.label);
    if (kind.contains('check')) return _check(field);
    final controller = switch (field.key) {
      'invoiceNo' => _invoice,
      'lotNo' => _lot,
      'orderNo' => _order,
      _ => null,
    };
    final extra = controller ?? _extra[field.key];
    if (extra == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: extra,
        decoration: _box(field.label),
      ),
    );
  }

  Widget _vendorField(String label) {
    final selected = _vendors.any((vendor) => vendor.id == _vendorId) ? _vendorId : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              key: ValueKey('vendor-$selected-${_vendors.length}'),
              initialValue: selected,
              isExpanded: true,
              items: [
                for (final vendor in _vendors)
                  DropdownMenuItem(value: vendor.id, child: Text(vendor.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (value) => setState(() => _vendorId = value),
              decoration: _box(label),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            style: IconButton.styleFrom(backgroundColor: AppColors.charcoal, foregroundColor: AppColors.goldText),
            onPressed: AppHaptics.press(_addVendor),
            icon: const Icon(Icons.person_add_alt_1),
            tooltip: tx('addVendor', AppStrings.addVendor),
          ),
        ],
      ),
    );
  }

  Widget _branchField(String label) {
    final selected = _branches.any((branch) => branch.id == _branchId) ? _branchId : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<int>(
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
        decoration: _box(label),
      ),
    );
  }

  Widget _dateField(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _date,
        readOnly: true,
        onTap: _pickDate,
        decoration: _box(label).copyWith(suffixIcon: const Icon(Icons.calendar_today_outlined)),
      ),
    );
  }

  Widget _check(QuotationField field) {
    final value = field.key == 'addToStock' ? _addToStock : _hallmarked;
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: value,
      activeColor: AppColors.charcoal,
      title: Text(field.label, style: const TextStyle(color: AppColors.charcoal)),
      onChanged: (next) {
        setState(() {
          if (field.key == 'addToStock') {
            _addToStock = next ?? false;
          } else {
            _hallmarked = next ?? false;
          }
        });
      },
    );
  }

  Widget _scanRow() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _lookup,
            decoration: _box(tr('RFID or item code')),
            onSubmitted: _findAndAdd,
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: AppHaptics.press(_reading ? null : _scan),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.charcoal,
            foregroundColor: AppColors.goldText,
            minimumSize: const Size(64, 52),
          ),
          child: Text(_reading ? (_seen == 0 ? tr('Scanning') : '${tr('Scan')} $_seen') : tr(AppStrings.scan)),
        ),
      ],
    );
  }

  Widget _grid() {
    if (_items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(
          children: [
            Text(tx('grnNeedsItem', AppStrings.grnNeedsItem), textAlign: TextAlign.center, style: _gText(size: 16, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(tr(AppStrings.scan), textAlign: TextAlign.center, style: _gText(size: 12, color: const Color(0xFF6D6B66), height: 1.5)),
          ],
        ),
      );
    }
    return Column(
      children: [
        for (var index = 0; index < _items.length; index++) _pieceCard(_items[index], index + 1),
      ],
    );
  }

  Widget _pieceCard(StockItem item, int sequence) {
    final name = item.name.isEmpty ? item.itemCode : item.name;
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE3DDD1)),
      ),
      child: Row(
        children: [
          Container(
            width: 41,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF4EFE4),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('$sequence', style: _gText(size: 16, weight: FontWeight.w700, color: const Color(0xFF85652C))),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: AppHaptics.press(() => _details(item)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: _gText(size: 13, weight: FontWeight.w600)),
                  Text(
                    '${item.itemCode} · ${tr(AppStrings.grossShort)} ${item.gross.isEmpty ? '—' : item.gross} g\n'
                    '${tr(AppStrings.netWeight)} ${item.net.isEmpty ? '—' : item.net}${item.net.isEmpty ? '' : ' g'} · RFID ${item.rfid.isEmpty ? '—' : item.rfid}',
                    style: _gText(size: 10, color: const Color(0xFF7A705F), height: 1.6),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: tr(AppStrings.removeThisPiece),
            onPressed: AppHaptics.press(() => setState(() => _items.remove(item))),
            icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFA27361)),
          ),
        ],
      ),
    );
  }

  Widget _summaryLines() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE3DDD1)),
      ),
      child: Column(
        children: [
          for (final field in _summary)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(field.label, style: _gText(size: 13, color: const Color(0xFF6D6B66))),
                  ),
                  Text(_total(field.key), style: _gText(size: 13, weight: FontWeight.w700)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _saveBar() {
    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: FilledButton(
            onPressed: AppHaptics.press(_saving ? null : _save),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF20201E),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(_saving ? tr('Saving') : tx('saveGrn', AppStrings.saveGrn)),
          ),
        ),
      ),
    );
  }

  void _details(StockItem item) {
    showQuotationItemsPopup(context, items: [item], gstApplied: false, gstFraction: 0);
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

    return switch (token) {
      'itemcode' => item.itemCode,
      'product' || 'productname' => item.name,
      'design' || 'designname' => item.design,
      'grosswt' => item.gross,
      'netwt' => item.net,
      'category' => extra(const ['categoryname', 'category']),
      'purity' => extra(const ['purityname', 'purity']),
      'pieces' => extra(const ['pieces', 'qty']).isEmpty ? '1' : extra(const ['pieces', 'qty']),
      'stonewt' => extra(const ['totalstoneweight', 'stonewt', 'stoneweight']),
      'diamondwt' => extra(const ['diamondweight', 'diamondwt']),
      'finepercent' => extra(const ['finepercent']),
      'wastagepercent' => extra(const ['wastagepercent']),
      'finewt' => extra(const ['finewt']),
      'finewastagewt' => extra(const ['finewastagewt', 'totalfinewithwstagewt']),
      'ratepergram' => extra(const ['metalrate', 'ratepergram', 'rate']),
      'makingpergram' => extra(const ['makingpergram']),
      'makingpercentage' => extra(const ['makingpercentage', 'makingpercent']),
      'fixedmaking' => extra(const ['makingfixedamt', 'fixedmaking']),
      'stoneamount' => extra(const ['stoneamount', 'stoneamt']),
      'diamondamount' => extra(const ['diamondamount', 'diamondamt']),
      'metalamount' => extra(const ['metalamt', 'metalamount']),
      'itemamount' || 'amount' => extra(const ['itemamt', 'totalitemamt', 'totalitemamount']),
      'hallmarkamount' => extra(const ['hallmarkamount', 'huidamount']),
      'packingwt' => extra(const ['packingweight', 'packingwt']),
      'tagwt' => extra(const ['tagwt']),
      _ => extra([token]),
    };
  }

  String _total(String key) {
    var total = 0.0;
    for (final item in _items) {
      total += double.tryParse(_value(item, key)) ?? 0;
    }
    if (key.toLowerCase() == 'pieces') return total.toStringAsFixed(0);
    return total.toStringAsFixed(3);
  }

  InputDecoration _box(String label) {
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: Colors.white,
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
