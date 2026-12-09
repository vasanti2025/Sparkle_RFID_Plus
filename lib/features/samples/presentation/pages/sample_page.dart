import 'dart:async';

import 'package:flutter/material.dart';
import 'package:rfid_flutter_android/rfid_flutter_android.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/rfid/scan_sound.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../../../core/widgets/skeleton_list.dart';
import '../../../../core/theme/sheet_inset.dart';
import '../../../../core/utils/result.dart';
import '../../../inventory/data/inventory_stock.dart';
import '../../../inventory/domain/inventory_catalog.dart';
import '../../../delivery/data/page_layout.dart';
import '../../../quotation/domain/entities/customer_record.dart';
import '../../data/sample_api.dart';
import '../../data/sample_layout.dart';

class SamplePage extends StatefulWidget {
  const SamplePage({super.key, required this.incoming});

  final bool incoming;

  @override
  State<SamplePage> createState() => _SamplePageState();
}

class _SamplePageState extends State<SamplePage> {
  static const _surface = Color(0xFFFAF9F7);
  static const _ink = Color(0xFF20201E);
  static const _muted = Color(0xFF6D6B66);

  final _api = SampleApi();
  final _customerQuery = TextEditingController();
  final _returnDate = TextEditingController();
  final _sampleInDate = TextEditingController();
  final _description = TextEditingController();
  final _itemQuery = TextEditingController();
  final _selected = <String>{};
  List<PageControl> _controls = const [];
  String _layoutTitle = '';
  final _returned = <String>{};
  CustomerIndex? _customers;
  CustomerRecord? _customer;
  List<SampleOutRecord> _open = const [];
  SampleOutRecord? _out;
  var _loading = true;
  var _saving = false;
  var _scanning = false;
  StreamSubscription<List<RfidTagInfo>>? _tags;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    final day = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    _returnDate.text = day;
    _sampleInDate.text = day;
    _customerQuery.addListener(() {
      if (_customer != null && _customerQuery.text != _customer!.name) {
        _customer = null;
      }
      if (mounted) setState(() {});
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _tags?.cancel();
    unawaited(RfidService.instance.stopIfRunning());
    unawaited(ScanSound.stopAll());
    _customerQuery.dispose();
    _returnDate.dispose();
    _sampleInDate.dispose();
    _description.dispose();
    _itemQuery.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final layout = await loadSampleLayout(incoming: widget.incoming);
      _controls = layout.controls;
      _layoutTitle = layout.title;
    } catch (_) {}
    await InventoryStock.instance.load();
    if (!widget.incoming && Injection.ready && AppSession.clientCode.isNotEmpty) {
      final result = await Injection.quotations.loadCustomers(AppSession.clientCode);
      if (result case Success(:final data)) _customers = data;
    }
    if (widget.incoming) {
      try {
        final records = await _api.sampleOuts();
        _open = records.where((record) => record.open && record.items.isNotEmpty).toList();
      } catch (_) {
        _open = const [];
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleScan() async {
    if (_scanning) {
      await RfidService.instance.stopIfRunning();
      await ScanSound.stopAll();
      if (mounted) setState(() => _scanning = false);
      return;
    }
    setState(() => _scanning = true);
    _tags ??= RfidService.instance.tagStream.listen(_onTags);
    final blocked = await RfidService.instance.init();
    if (!mounted) return;
    if (blocked != null) {
      setState(() => _scanning = false);
      _toast(blocked);
      return;
    }
    await RfidService.instance.setInventoryMode(kEpcInventoryMode);
    final error = await RfidService.instance.startInventory();
    if (!mounted) return;
    if (error != null) {
      setState(() => _scanning = false);
      _toast(error);
      return;
    }
    unawaited(ScanSound.startInventory());
  }

  void _onTags(List<RfidTagInfo> batch) {
    if (!_scanning) return;
    var changed = false;
    for (final tag in batch) {
      final id = InventoryStock.instance.match(tag.epc.isNotEmpty ? tag.epc : tag.tid);
      if (widget.incoming) {
        final code = _matchIssue(tag.epc, tag.tid, id);
        if (code == null || !_returned.add(code)) continue;
      } else {
        if (id == null || !_selected.add(id)) continue;
      }
      changed = true;
      unawaited(ScanSound.beep());
    }
    if (changed && mounted) setState(() {});
  }

  String? _matchIssue(String epc, String tid, String? itemId) {
    final needles = [epc, tid, itemId ?? ''].map(_norm).where((value) => value.isNotEmpty).toSet();
    for (final item in _out?.items ?? const <Map<String, dynamic>>[]) {
      final code = '${item['ItemCode'] ?? ''}'.trim();
      final keys = [code, '${item['RFIDCode'] ?? ''}', '${item['TIDNumber'] ?? ''}'].map(_norm);
      if (keys.any(needles.contains)) return code;
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    String? error;
    try {
      if (widget.incoming) {
        final record = _out;
        if (record == null) {
          error = AppStrings.chooseSampleOut;
        } else {
          error = await _api.saveIn(
            record: record,
            returnedCodes: _returned,
            sampleInDate: _sampleInDate.text.trim(),
          );
        }
      } else {
        final customer = _customer;
        if (customer == null) {
          error = AppStrings.chooseCustomer;
        } else {
          final pieces = InventoryStock.instance.pieces.where((piece) => _selected.contains(piece.id)).toList();
          error = await _api.saveOut(
            customerId: customer.id,
            customerName: customer.name,
            returnDate: _returnDate.text.trim(),
            description: _description.text.trim(),
            pieces: pieces,
          );
        }
      }
    } catch (failure) {
      error = failure.toString();
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      AppHaptics.error();
      _toast(error);
      return;
    }
    _selected.clear();
    _returned.clear();
    AppHaptics.success();
    _toast(widget.incoming ? AppStrings.sampleUpdated : AppStrings.sampleSaved);
    if (widget.incoming) await _load();
    if (mounted) setState(() => _out = null);
  }

  List<PageControl> _place(String place) => sampleControlsIn(_controls, place);

  PageControl? _button(String key) {
    for (final control in _place('button')) {
      if (control.key == key) return control;
    }
    return null;
  }

  void _showRecords() {
    final search = _place('samplelist').where((control) => control.key == 'search').toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(23))),
      builder: (context) => SheetInset(child: _RecordList(
        api: _api,
        incoming: widget.incoming,
        title: _button('records')?.label ?? AppStrings.sampleList,
        search: search.isEmpty ? null : search.first,
        columns: [for (final control in _place('samplelist')) if (control.key != 'search') control],
      )),
    );
  }

  void _applyTyped(String raw) {
    final typed = raw.trim();
    if (typed.isEmpty) return;
    if (widget.incoming) {
      final code = _matchIssue(typed, '', typed);
      if (code == null) {
        _toast(AppStrings.noOpenSamples);
        return;
      }
      setState(() => _returned.add(code));
      return;
    }
    final id = InventoryStock.instance.match(typed);
    if (id == null) {
      _toast('Item not in stock');
      return;
    }
    setState(() => _selected.add(id));
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final now = DateTime.now();
    final picked = await showDatePicker(context: context, firstDate: DateTime(now.year - 2), lastDate: DateTime(now.year + 3), initialDate: now);
    if (picked == null) return;
    controller.text = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final title = _layoutTitle.trim().isEmpty
        ? (widget.incoming ? AppStrings.sampleIn : AppStrings.sampleOut)
        : _layoutTitle.trim();
    return Scaffold(
      backgroundColor: _surface,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: AppHaptics.press(() => Navigator.of(context).maybePop()),
                    icon: const Icon(Icons.arrow_back, size: 21, color: _ink),
                  ),
                  Expanded(child: Text(title, style: _text(size: 21, weight: FontWeight.w600))),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      children: [
                        ..._topFields(),
                        if (_lookup() != null) ...[const SizedBox(height: 12), _lookup()!],
                        ..._summaryLines(),
                        ..._itemRows(),
                      ],
                    ),
            ),
            _footer(),
          ],
        ),
      ),
    );
  }

  List<Widget> _topFields() {
    final fields = <Widget>[];
    for (final control in _place('top')) {
      if (fields.isNotEmpty) fields.add(const SizedBox(height: 8));
      fields.add(_topControl(control));
      if (control.key == 'customerName') fields.addAll(_customerHits());
      if (control.key == 'SampleOutNo' && _out == null) {
        fields.add(const SizedBox(height: 8));
        fields.add(Text(AppStrings.noOpenSamples, style: _text(size: 13, color: _muted)));
      }
    }
    return fields;
  }

  Widget _topControl(PageControl control) {
    switch (control.key) {
      case 'customerName':
        return TextField(
          controller: _customerQuery,
          readOnly: control.readOnly,
          decoration: _field(control.label, control.placeholder),
        );
      case 'CustomerName':
        return InputDecorator(
          decoration: _field(control.label, control.placeholder),
          child: Text(_out?.customerName ?? '', style: _text(size: 14, weight: FontWeight.w600)),
        );
      case 'ReturnDate':
        return _dateField(control, _returnDate);
      case 'SampleInDate':
        return _dateField(control, _sampleInDate);
      case 'Description':
        return TextField(
          controller: _description,
          readOnly: control.readOnly,
          decoration: _field(control.label, control.placeholder),
        );
      case 'SampleOutNo':
        final chosen = _out == null ? (control.placeholder.isEmpty ? AppStrings.chooseSampleOut : control.placeholder) : '${_out!.number} · ${_out!.customerName}';
        return OutlinedButton(
          onPressed: AppHaptics.press(control.readOnly ? null : _pickOut),
          child: Align(alignment: Alignment.centerLeft, child: Text('${control.label}: $chosen')),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  List<Widget> _customerHits() {
    if (_customer != null) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_customer!.name, style: _text(size: 14, weight: FontWeight.w700)),
        ),
      ];
    }
    final matches = _customers?.search(_customerQuery.text) ?? const <CustomerRecord>[];
    return [
      for (final customer in matches.take(6))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(customer.name, style: _text(size: 13, weight: FontWeight.w600)),
          subtitle: Text(customer.mobile, style: _text(size: 12, color: _muted)),
          onTap: AppHaptics.press(() => setState(() {
            _customer = customer;
            _customerQuery.text = customer.name;
          })),
        ),
    ];
  }

  Widget _dateField(PageControl control, TextEditingController controller) {
    return TextField(
      controller: controller,
      readOnly: control.readOnly,
      decoration: _field(control.label, control.placeholder).copyWith(
        suffixIcon: IconButton(
          onPressed: AppHaptics.press(control.readOnly ? null : () => _pickDate(controller)),
          icon: const Icon(Icons.calendar_today, size: 18),
        ),
      ),
    );
  }

  Widget? _lookup() {
    final fields = _place('lookup');
    if (fields.isEmpty) return null;
    final scan = fields.where((control) => control.key == 'scan').toList();
    final input = fields.where((control) => control.key != 'scan').toList();
    return Row(
      children: [
        if (input.isNotEmpty)
          Expanded(
            child: TextField(
              controller: _itemQuery,
              readOnly: input.first.readOnly,
              decoration: _field(input.first.label, input.first.placeholder),
              onChanged: (_) => setState(() {}),
              onSubmitted: _applyTyped,
            ),
          ),
        if (scan.isNotEmpty) ...[
          if (input.isNotEmpty) const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: AppHaptics.press(_saving ? null : _toggleScan),
            icon: Icon(_scanning ? Icons.pause : Icons.crop_free, size: 18),
            label: Text(_scanning ? AppStrings.pause : scan.first.label),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEEE5D1),
              foregroundColor: const Color(0xFF85652C),
              minimumSize: const Size(0, 52),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _summaryLines() {
    final lines = <Widget>[];
    for (final control in _place('summary')) {
      lines.add(const SizedBox(height: 12));
      lines.add(Text('${control.label}: ${_summaryValue(control.key)}', style: _text(size: 12, color: _muted)));
    }
    if (lines.isNotEmpty) lines.add(const SizedBox(height: 8));
    return lines;
  }

  String _summaryValue(String key) {
    if (key == 'returnedCount') return '${_returned.length}';
    return '${_selected.length}';
  }

  List<Widget> _itemRows() {
    if (widget.incoming) {
      final record = _out;
      if (record == null) return const [];
      final needle = _itemQuery.text.trim().toLowerCase();
      return [
        for (final item in record.items)
          if (needle.isEmpty || '${item['ItemCode'] ?? ''} ${item['ProductName'] ?? ''} ${item['RFIDCode'] ?? ''}'.toLowerCase().contains(needle))
            _issueRow(item),
      ];
    }
    final chosen = InventoryStock.instance.pieces.where((piece) => _selected.contains(piece.id));
    final pieces = InventoryStock.instance.pieces.take(40);
    final needle = _itemQuery.text.trim().toLowerCase();
    return [
      OutlinedButton(
        onPressed: _pickOut,
        child: Text(_out == null ? AppStrings.chooseSampleOut : '${_out!.number} · ${_out!.customerName}'),
      ),
    );
  }

  Widget? _lookup() {
    final fields = _place('lookup');
    if (fields.isEmpty) return null;
    final scan = fields.where((control) => control.key == 'scan').toList();
    final input = fields.where((control) => control.key != 'scan').toList();
    return Row(
      children: [
        if (input.isNotEmpty)
          Expanded(
            child: TextField(
              controller: _itemQuery,
              readOnly: input.first.readOnly,
              decoration: _field(input.first.label, input.first.placeholder),
              onChanged: (_) => setState(() {}),
              onSubmitted: _applyTyped,
            ),
          ),
        if (scan.isNotEmpty) ...[
          if (input.isNotEmpty) const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: _saving ? null : _toggleScan,
            icon: Icon(_scanning ? Icons.pause : Icons.crop_free, size: 18),
            label: Text(_scanning ? AppStrings.pause : scan.first.label),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEEE5D1),
              foregroundColor: const Color(0xFF85652C),
              minimumSize: const Size(0, 52),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _summaryLines() {
    final lines = <Widget>[];
    for (final control in _place('summary')) {
      lines.add(const SizedBox(height: 12));
      lines.add(Text('${control.label}: ${_summaryValue(control.key)}', style: _text(size: 12, color: _muted)));
    }
    if (lines.isNotEmpty) lines.add(const SizedBox(height: 8));
    return lines;
  }

  String _summaryValue(String key) {
    if (key == 'returnedCount') return '${_returned.length}';
    return '${_selected.length}';
  }

  List<Widget> _itemRows() {
    if (widget.incoming) {
      final record = _out;
      if (record == null) return const [];
      final needle = _itemQuery.text.trim().toLowerCase();
      return [
        for (final item in record.items)
          if (needle.isEmpty || '${item['ItemCode'] ?? ''} ${item['ProductName'] ?? ''} ${item['RFIDCode'] ?? ''}'.toLowerCase().contains(needle))
            _issueRow(item),
      ];
    }
    final chosen = InventoryStock.instance.pieces.where((piece) => _selected.contains(piece.id));
    final pieces = InventoryStock.instance.pieces.take(40);
    final needle = _itemQuery.text.trim().toLowerCase();
    return [
      for (final piece in {...chosen, ...pieces})
        if (needle.isEmpty || '${piece.id} ${piece.name} ${piece.rfid ?? ''}'.toLowerCase().contains(needle)) _pieceRow(piece),
    ];
  }

  Future<void> _pickOut() async {
    if (_open.isEmpty) {
      _toast(AppStrings.noOpenSamples);
      return;
    }
    final picked = await showModalBottomSheet<SampleOutRecord>(
      context: context,
      backgroundColor: _surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(23))),
      builder: (context) {
        return SheetInset(
          child: ListView(
          children: [
            for (final record in _open)
              ListTile(
                title: Text('${record.number} · ${record.customerName}', style: _text(size: 14, weight: FontWeight.w600)),
                subtitle: Text('${record.items.length} ${AppStrings.pieces}', style: _text(size: 12, color: _muted)),
                onTap: AppHaptics.press(() => Navigator.pop(context, record)),
              ),
          ],
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _out = picked;
        _returned.clear();
      });
    }
  }

  List<PageControl> get _lineColumns {
    return [
      for (final control in _place('list'))
        if (control.key != 'select' && control.key != 'returned') control,
    ];
  }

  bool get _showTick {
    if (_controls.isEmpty) return true;
    final key = widget.incoming ? 'returned' : 'select';
    return _place('list').any((control) => control.key == key);
  }

  String _pieceValue(InventoryPiece piece, String key) {
    switch (key) {
      case 'ItemCode':
        return piece.id;
      case 'ProductName':
        return piece.name;
      case 'GrossWt':
        return '${InventoryCatalog.grams(piece.milligrams)} g';
      case 'NetWt':
        return piece.netMilligrams == null ? '' : '${InventoryCatalog.grams(piece.netMilligrams!)} g';
      case 'RFIDCode':
        return piece.rfid ?? piece.epc ?? '';
      default:
        return '';
    }
  }

  String _issueValue(Map<String, dynamic> item, String key) {
    final value = '${item[key] ?? ''}'.trim();
    if (key == 'GrossWt' || key == 'NetWt') return value.isEmpty ? '' : '$value g';
    return value;
  }

  Widget _pieceRow(InventoryPiece piece) {
    final on = _selected.contains(piece.id);
    final columns = _lineColumns;
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: on,
      activeColor: const Color(0xFF8A682C),
      controlAffinity: ListTileControlAffinity.leading,
      onChanged: _showTick
          ? (_) => setState(() {
                if (on) {
                  _selected.remove(piece.id);
                } else {
                  _selected.add(piece.id);
                }
              })
          : null,
      title: Text(
        columns.isEmpty ? '${piece.id} · ${piece.name}' : columns.map((control) => _pieceValue(piece, control.key)).where((value) => value.isNotEmpty).take(2).join(' · '),
        style: _text(size: 13, weight: FontWeight.w600),
      ),
      subtitle: Text(
        columns.isEmpty
            ? '${InventoryCatalog.grams(piece.milligrams)} g'
            : [
                for (final control in columns.skip(2))
                  if (_pieceValue(piece, control.key).isNotEmpty) '${control.label}: ${_pieceValue(piece, control.key)}',
              ].join('  '),
        style: _text(size: 12, color: _muted),
      ),
    );
  }

  Widget _issueRow(Map<String, dynamic> item) {
    final code = '${item['ItemCode'] ?? ''}'.trim();
    final on = _returned.contains(code);
    final columns = _lineColumns;
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: on,
      activeColor: const Color(0xFF8A682C),
      onChanged: _showTick
          ? (_) => setState(() {
                if (on) {
                  _returned.remove(code);
                } else {
                  _returned.add(code);
                }
              })
          : null,
      title: Text(
        columns.isEmpty ? '$code · ${item['ProductName'] ?? ''}' : columns.map((control) => _issueValue(item, control.key)).where((value) => value.isNotEmpty).take(2).join(' · '),
        style: _text(size: 13, weight: FontWeight.w600),
      ),
      subtitle: Text(
        columns.isEmpty
            ? '${item['GrossWt'] ?? ''} g'
            : [
                for (final control in columns.skip(2))
                  if (_issueValue(item, control.key).isNotEmpty) '${control.label}: ${_issueValue(item, control.key)}',
              ].join('  '),
        style: _text(size: 12, color: _muted),
      ),
    );
  }

  Widget _footer() {
    final count = widget.incoming ? _returned.length : _selected.length;
    final buttons = _place('button');
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(top: BorderSide(color: Color(0xFFE3DDD1))),
      ),
      child: Row(
        children: [
          for (var index = 0; index < buttons.length; index++) ...[
            if (index > 0) const SizedBox(width: 8),
            Expanded(child: _actionButton(buttons[index], count)),
          ],
        ],
      ),
    );
  }

  Widget _actionButton(PageControl control, int count) {
    switch (control.key) {
      case 'records':
        return OutlinedButton(
          onPressed: AppHaptics.press(_showRecords),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), foregroundColor: _ink),
          child: Text(control.label),
        );
      case 'save':
        return FilledButton(
          onPressed: AppHaptics.press(count == 0 || _saving ? null : _save),
          style: FilledButton.styleFrom(
            backgroundColor: _ink,
            foregroundColor: AppColors.white,
            minimumSize: const Size.fromHeight(52),
          ),
          child: Text(_saving ? 'Saving' : control.label),
        );
      case 'scan':
        return FilledButton.icon(
          onPressed: AppHaptics.press(_saving ? null : _toggleScan),
          icon: Icon(_scanning ? Icons.pause : Icons.crop_free, size: 18),
          label: Text(_scanning ? AppStrings.pause : control.label),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFEEE5D1),
            foregroundColor: const Color(0xFF85652C),
            minimumSize: const Size.fromHeight(52),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  InputDecoration _field(String label, [String hint = '']) {
    return InputDecoration(
      labelText: label,
      hintText: hint.isEmpty ? null : hint,
      filled: true,
      fillColor: AppColors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );
  }
}

class _RecordList extends StatefulWidget {
  const _RecordList({
    required this.api,
    required this.incoming,
    required this.title,
    required this.columns,
    required this.search,
  });

  final SampleApi api;
  final bool incoming;
  final String title;
  final List<PageControl> columns;
  final PageControl? search;

  @override
  State<_RecordList> createState() => _RecordListState();
}

class _RecordListState extends State<_RecordList> {
  final _query = TextEditingController();
  var _loading = true;
  String? _error;
  List<SampleOutRecord> _outs = const [];
  List<SampleInRecord> _ins = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (widget.incoming) {
        _ins = await widget.api.sampleIns();
      } else {
        _outs = await widget.api.sampleOuts();
      }
    } catch (error) {
      _error = error.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  bool _hit(String haystack) {
    final needle = _query.text.trim().toLowerCase();
    if (needle.isEmpty) return true;
    return haystack.toLowerCase().contains(needle);
  }

  @override
  Widget build(BuildContext context) {
    final search = widget.search;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
        child: _loading
            ? const SkeletonList(padding: EdgeInsets.zero)
            : _error != null
                ? Text(_error!, style: _text(size: 13, color: const Color(0xFF964A32)))
                : ListView(
                    children: [
                      Text(widget.title, style: _text(size: 18, weight: FontWeight.w700)),
                      if (search != null) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: _query,
                          decoration: InputDecoration(
                            labelText: search.label,
                            hintText: search.placeholder.isEmpty ? null : search.placeholder,
                            filled: true,
                            fillColor: AppColors.white,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (widget.incoming)
                        for (final record in _ins)
                          if (_hit('${record.itemCode} ${record.name} ${record.sampleOutNo} ${record.customerName}'))
                            _recordTile(_inValues(record))
                      else
                        for (final record in _outs)
                          if (_hit('${record.number} ${record.customerName} ${record.description} ${record.status}'))
                            _recordTile(_outValues(record)),
                    ],
                  ),
      ),
    );
  }

  Map<String, String> _outValues(SampleOutRecord record) {
    return {
      'SampleOutNo': record.number,
      'CustomerName': record.customerName,
      'Date': record.date,
      'ReturnDate': record.returnDate,
      'Description': record.description,
      'SampleStatus': record.status,
      'Pieces': '${record.items.length}',
    };
  }

  Map<String, String> _inValues(SampleInRecord record) {
    return {
      'ItemCode': record.itemCode,
      'ProductName': record.name,
      'SampleOutNo': record.sampleOutNo,
      'CustomerName': record.customerName,
      'SampleInDate': record.date,
      'GrossWt': record.gross,
    };
  }

  Widget _recordTile(Map<String, String> values) {
    final columns = widget.columns;
    if (columns.isEmpty) {
      final head = values.values.where((value) => value.isNotEmpty).take(2).join(' · ');
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(head, style: _text(size: 13, weight: FontWeight.w600)),
      );
    }
    final shown = [
      for (final control in columns)
        if ((values[control.key] ?? '').isNotEmpty) '${control.label}: ${values[control.key]}',
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(shown.isEmpty ? '' : shown.first, style: _text(size: 13, weight: FontWeight.w600)),
      subtitle: Text(shown.skip(1).join('\n'), style: _text(size: 12, color: const Color(0xFF6D6B66))),
    );
  }
}

String _norm(String value) => value.trim().toUpperCase().replaceAll(' ', '').replaceAll('-', '');

TextStyle _text({
  required double size,
  FontWeight weight = FontWeight.w400,
  Color color = const Color(0xFF20201F),
}) {
  return TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: const <String>[],
    fontSize: size,
    fontWeight: weight,
    color: color,
    decoration: TextDecoration.none,
  );
}
