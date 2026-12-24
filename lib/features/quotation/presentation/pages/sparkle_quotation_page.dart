import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../core/locale/oq_text.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/rfid/module_power_button.dart';
import '../../../../core/rfid/reader_power.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/rfid/tray_connect_sheet.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/list_fields.dart';
import '../../../../core/widgets/item_thumb.dart';
import '../../../../core/widgets/list_field_sheet.dart';
import '../../../../core/widgets/skeleton_list.dart';
import '../../../../core/theme/sheet_inset.dart';
import '../../../../core/utils/result.dart';
import '../../domain/entities/customer_record.dart';
import '../../domain/entities/quotation_detail.dart';
import '../../domain/entities/quotation_draft.dart';
import '../../domain/entities/quotation_summary.dart';
import '../../domain/entities/stock_item.dart';
import '../../domain/diamond_amount.dart';
import '../../domain/quotation_math.dart';
import '../../../../core/widgets/code_scan_page.dart';
import '../quotation_output.dart';
import '../widgets/stock_picker_sheet.dart';
import 'add_customer_page.dart';
import 'pos_quotation_page.dart';
import '../../../invoice/data/invoice_mapper.dart';
import '../../../invoice/presentation/pages/sparkle_invoice_form_page.dart';
import '../../../../core/theme/app_haptics.dart';

enum _QuoteScreen { list, editor }

class SparkleQuotationPage extends StatefulWidget {
  const SparkleQuotationPage({super.key, this.detail});

  final QuotationDetail? detail;

  @override
  State<SparkleQuotationPage> createState() => _SparkleQuotationPageState();
}

class _SparkleQuotationPageState extends State<SparkleQuotationPage> {
  static const _surface = Color(0xFFFAF9F7);
  static const _ink = Color(0xFF20201E);
  static const _headLine = Color(0xFFE8E3D9);
  static const _line = Color(0xFFE3DDD1);
  static const _muted = Color(0xFF6D6B66);
  static const _gold = Color(0xFF85652C);
  static const _searchLine = Color(0xFFDAD5CA);
  static const _searchIcon = Color(0xFF8C7B57);
  static const _note = Color(0xFF817866);

  final TextEditingController _listQuery = TextEditingController();
  final TextEditingController _lookup = TextEditingController();
  final TextEditingController _branch = TextEditingController();
  final TextEditingController _reference = TextEditingController();
  final TextEditingController _notes = TextEditingController();
  CustomerIndex _customers = CustomerIndex(const []);
  CustomerRecord? _customer;
  final List<StockItem> _items = [];
  Timer? _debounce;
  var _searchToken = 0;
  List<StockItem> _suggestions = const [];
  var _loadingCustomers = false;
  var _saving = false;
  var _gstOn = true;
  var _readingTag = false;
  var _seenTags = 0;
  Map<String, double> _purityRates = const {};
  final _rfidTrigger = RfidTrigger();
  final _tray = RfidTrayScan();
  late DateTime _docDate;
  late DateTime _validUntil;
  int _quotationId = 0;
  String _quotationNo = '';
  Map<String, dynamic> _source = const {};
  var _screen = _QuoteScreen.list;
  var _triggerOn = false;
  var _opening = false;
  var _waitingList = true;
  String? _listError;
  List<QuotationSummary> _quotations = const [];
  static const _fieldPref = 'quotation_list_card_fields';
  static const _shownOnCard = {
    'customername',
    'quotationno',
    'quotationnumber',
    'quotationdate',
    'date',
    'createdon',
    'branchname',
    'branch',
    'totalnetamount',
    'totalamount',
    'grosswt',
    'grossweight',
    'totalgrosswt',
    'netwt',
    'netweight',
    'totalnetwt',
    'qty',
    'pieces',
    'totalpieces',
    'quotationcount',
  };
  Set<String> _fieldKeys = const {};

  String get _clientCode => AppSession.clientCode;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _docDate = DateTime(today.year, today.month, today.day);
    _validUntil = _docDate.add(const Duration(days: 7));
    final detail = widget.detail;
    if (detail != null) {
      _screen = _QuoteScreen.editor;
      _applyDetail(detail);
      _armTrigger();
    } else {
      _listQuery.addListener(() {
        if (mounted && _screen == _QuoteScreen.list) _showQuotations();
      });
      _loadQuotations(refresh: true);
      unawaited(_loadFieldKeys());
    }
    _loadCustomers();
    if (_clientCode.isNotEmpty) {
      unawaited(Injection.orders.dailyRates(_clientCode).then((rates) {
        if (mounted) _purityRates = rates;
      }));
      unawaited(Injection.quotations.warmLabeledStock(_clientCode, () {
        if (mounted) setState(() {});
      }));
    }
  }

  @override
  void dispose() {
    if (_triggerOn) _rfidTrigger.detach();
    _tray.cancel();
    _debounce?.cancel();
    _listQuery.dispose();
    _lookup.dispose();
    _branch.dispose();
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadFieldKeys() async {
    final saved = await ListFieldChoice.read(_fieldPref, const {});
    if (!mounted) return;
    setState(() => _fieldKeys = saved);
  }

  List<(String, String)> get _quoteColumns => listFieldColumns(_quotations.map((row) => row.fields));

  Future<void> _chooseQuoteFields() async {
    final chosen = await ListFieldChoice.show(context, columns: _quoteColumns, selected: _fieldKeys);
    if (chosen == null || !mounted) return;
    setState(() => _fieldKeys = chosen);
    await ListFieldChoice.write(_fieldPref, chosen);
  }

  void _applyDetail(QuotationDetail detail) {
    _quotationId = detail.id;
    _quotationNo = detail.number;
    _source = detail.source;
    _customer = detail.customer;
    _gstOn = detail.gstApplied;
    _items
      ..clear()
      ..addAll(detail.items);
  }

  void _armTrigger() {
    if (_triggerOn) return;
    _triggerOn = true;
    _rfidTrigger.attach(_readTagIntoQuotation);
  }

  void _disarmTrigger() {
    _tray.cancel();
    _readingTag = false;
    if (!_triggerOn) return;
    _triggerOn = false;
    _rfidTrigger.detach();
  }

  void _clearDraft() {
    final today = DateTime.now();
    _quotationId = 0;
    _quotationNo = '';
    _source = const {};
    _customer = null;
    _gstOn = true;
    _items.clear();
    _lookup.clear();
    _branch.clear();
    _reference.clear();
    _notes.clear();
    _suggestions = const [];
    _docDate = DateTime(today.year, today.month, today.day);
    _validUntil = _docDate.add(const Duration(days: 7));
  }

  void _loadQuotations({bool refresh = false}) {
    if (_clientCode.isEmpty) {
      _waitingList = false;
      _listError = tr('Sign in to load quotations.');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    final cached = Injection.quotations.quotationsMatching(_clientCode, _listQuery.text);
    if (cached.isNotEmpty) {
      _quotations = cached;
      _waitingList = false;
      _listError = null;
    }
    Injection.quotations.warmQuotations(_clientCode, _showQuotations, refresh: refresh).catchError((_) {
      if (!mounted || _quotations.isNotEmpty) return;
      setState(() {
        _waitingList = false;
        _listError = tr('Quotations could not be loaded.');
      });
    });
  }

  void _showQuotations() {
    if (!mounted) return;
    setState(() {
      _quotations = Injection.quotations.quotationsMatching(_clientCode, _listQuery.text);
      _waitingList = false;
      _listError = null;
    });
  }

  void _openNew() {
    if (Injection.settings.enablePos) {
      unawaited(_openPosForm());
      return;
    }
    _disarmTrigger();
    _clearDraft();
    _armTrigger();
    setState(() => _screen = _QuoteScreen.editor);
  }

  Future<void> _openPosForm({QuotationDetail? detail}) async {
    final saved = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => PosQuotationPage(detail: detail)),
    );
    if (!mounted) return;
    _loadQuotations(refresh: true);
    if (saved != null && saved.isNotEmpty) _toast(saved);
  }

  Future<void> _openExisting(QuotationSummary row) async {
    if (_opening || row.id == 0) return;
    setState(() => _opening = true);
    final result = await Injection.quotations.loadQuotation(
      clientCode: _clientCode,
      id: row.id,
    );
    if (!mounted) return;
    setState(() => _opening = false);
    if (Injection.settings.enablePos) {
      if (result case Success(:final data)) {
        final detail = data.customer.name.trim().isNotEmpty
            ? data
            : QuotationDetail(
                id: data.id,
                number: data.number,
                customer: CustomerRecord(
                  id: data.customer.id,
                  name: row.customerName,
                  mobile: data.customer.mobile,
                  email: data.customer.email,
                ),
                items: data.items,
                gstApplied: data.gstApplied,
                source: data.source,
              );
        await _openPosForm(detail: detail);
      } else if (result case Error(:final failure)) {
        _toast(failure.message);
      }
      return;
    }
    switch (result) {
      case Success(:final data):
        final detail = data.customer.name.trim().isNotEmpty
            ? data
            : QuotationDetail(
                id: data.id,
                number: data.number,
                customer: CustomerRecord(
                  id: data.customer.id,
                  name: row.customerName,
                  mobile: data.customer.mobile,
                  email: data.customer.email,
                ),
                items: data.items,
                gstApplied: data.gstApplied,
                source: data.source,
              );
        _disarmTrigger();
        _clearDraft();
        _applyDetail(detail);
        _armTrigger();
        setState(() => _screen = _QuoteScreen.editor);
      case Error(:final failure):
        _toast(failure.message);
    }
  }

  void _goList({bool refresh = true}) {
    _disarmTrigger();
    setState(() => _screen = _QuoteScreen.list);
    _loadQuotations(refresh: refresh);
  }

  void _back() {
    if (_screen == _QuoteScreen.editor && widget.detail == null) {
      _goList();
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadCustomers() async {
    if (_clientCode.isEmpty) return;
    setState(() => _loadingCustomers = true);
    final result = await Injection.quotations.loadCustomers(_clientCode);
    if (!mounted) return;
    setState(() {
      _loadingCustomers = false;
      if (result case Success(:final data)) _customers = data;
    });
  }

  void _onLookupChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      _lookupSuggestions(value);
    });
  }

  Future<void> _lookupSuggestions(String value) async {
    final query = value.trim();
    if (query.isEmpty || _clientCode.isEmpty) {
      if (mounted) setState(() => _suggestions = const []);
      return;
    }
    final token = ++_searchToken;
    final result = await Injection.quotations.searchStock(
      clientCode: _clientCode,
      query: query,
      branchId: AppSession.branchId,
    );
    if (!mounted || token != _searchToken) return;
    if (result case Success(:final data)) {
      setState(() => _suggestions = data);
    }
  }

  void _addItem(StockItem item) {
    if (_items.any((current) => current.identity == item.identity)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${item.identity} is already on this quotation')),
      );
      return;
    }
    setState(() {
      _items.add(_pricedPiece(item));
      _suggestions = const [];
      _lookup.clear();
    });
  }

  Future<void> _openPicker() async {
    final item = await showStockPicker(
      context: context,
      clientCode: _clientCode,
      initialQuery: _lookup.text,
    );
    if (item != null) _addItem(item);
  }

  Future<void> _scanCamera() async {
    final code = await scanItemCode(context);
    if (code == null || code.trim().isEmpty || !mounted) return;
    _lookup.text = code.trim();
    await _scanLookup();
  }

  Future<void> _scanLookup() async {
    final query = _lookup.text.trim();
    if (query.isEmpty) {
      await _readTagIntoQuotation();
      return;
    }
    await _findAndAdd(query);
  }

  Future<void> _readTagIntoQuotation() async {
    if (_readingTag || _saving) return;
    final typed = _lookup.text.trim();
    if (!RfidService.instance.isSupported) {
      if (typed.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter an RFID or item code, then scan or use +.')),
        );
        return;
      }
      await _findAndAdd(typed);
      return;
    }

    setState(() {
      _readingTag = true;
      _seenTags = 0;
    });
    await ReaderPower.apply(ReaderPower.quotation);
    final preferTray = await RfidService.instance.useConnectedTray();
    if (!mounted) return;
    var read = await _tray.collect(
      preferTray: preferTray,
      inventoryBank: kEpcInventoryMode,
      onCount: (count) {
        if (mounted) setState(() => _seenTags = count);
      },
    );
    if (!mounted) return;
    if (_needsTrayList(read.error)) {
      setState(() => _readingTag = false);
      final connected = await _chooseTray();
      if (!connected || !mounted) return;
      setState(() {
        _readingTag = true;
        _seenTags = 0;
      });
      read = await _tray.collect(
        preferTray: true,
        inventoryBank: kEpcInventoryMode,
        onCount: (count) {
          if (mounted) setState(() => _seenTags = count);
        },
      );
      if (!mounted) return;
    }
    if (read.error != null || read.codes.isEmpty) {
      setState(() => _readingTag = false);
      if (typed.isNotEmpty) {
        await _findAndAdd(typed);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(read.error ?? tr('No tag found'))),
      );
      return;
    }

    final matches = await Injection.quotations.stockForTags(_clientCode, read.codes, tags: read.tags);
    if (!mounted) return;
    var added = 0;
    setState(() {
      for (final item in matches) {
        if (_items.any((current) => current.identity == item.identity)) continue;
        _items.add(_pricedPiece(item));
        added++;
      }
      _suggestions = const [];
      _lookup.clear();
      _readingTag = false;
      _seenTags = matches.length;
    });
    if (added == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            matches.isEmpty ? 'Tags scanned but items were not found in stock.' : 'Already on this quotation',
          ),
        ),
      );
    }
  }

  bool _needsTrayList(String? error) {
    if (error == null) return false;
    final text = error.toLowerCase();
    return text.contains('rfid init') || text.contains('bluetooth');
  }

  Future<bool> _chooseTray() => showTrayConnectSheet(context);

  Future<void> _findAndAdd(String query) async {
    final result = await Injection.quotations.searchStock(
      clientCode: _clientCode,
      query: query,
      branchId: AppSession.branchId,
    );
    if (!mounted) return;
    switch (result) {
      case Success(:final data) when data.isNotEmpty:
        _addItem(data.first);
      case Success():
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('No matching item'))),
        );
      case Error(:final failure):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.message)),
        );
    }
  }

  double get _gross {
    var total = 0.0;
    for (final item in _items) {
      total += double.tryParse(item.gross) ?? 0;
    }
    return total;
  }

  double _purityRate(StockItem item) {
    final purityId = (item.extras['purityid'] ?? '').trim();
    if (purityId.isNotEmpty && purityId != '0') {
      final byId = _purityRates['id:$purityId'] ?? 0;
      if (byId > 0) return byId;
    }
    final purity = (item.extras['purity'] ?? item.extras['purityname'] ?? '').trim().toLowerCase();
    if (purity.isEmpty) return 0;
    return _purityRates[purity] ?? 0;
  }

  StockItem _withTodayRate(StockItem item) {
    final extras = Map<String, String>.from(item.extras);
    final rate = _purityRate(item);
    final rateText = rate > 0 ? rate.toStringAsFixed(2) : '0.00';
    extras['rate'] = rateText;
    extras['metalrate'] = rateText;
    extras['goldrate'] = rateText;
    extras['ratepergram'] = rateText;
    extras['todaysrate'] = rateText;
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

  StockItem _pricedPiece(StockItem item) {
    final priced = priceQuotationEdit(withDiamondAmount(_withTodayRate(item)));
    final extras = Map<String, String>.from(priced.extras);
    final line = priceLine(priced, applyGst: _gstOn, gstFraction: 0.03);
    final amount = line.mrp ? line.total : line.item;
    extras['metalamt'] = line.metal.toStringAsFixed(2);
    extras['metalamount'] = extras['metalamt']!;
    extras['makingamt'] = line.making.toStringAsFixed(2);
    extras['itemamt'] = amount.toStringAsFixed(2);
    extras['totalitemamount'] = extras['itemamt']!;
    extras['taxamt'] = line.gst.toStringAsFixed(2);
    extras['gstamt'] = extras['taxamt']!;
    extras['totalwithtax'] = (amount + line.gst).toStringAsFixed(2);
    extras['totalitemamountwithtax'] = extras['totalwithtax']!;
    return StockItem(
      itemCode: priced.itemCode,
      name: priced.name,
      rfid: priced.rfid,
      gross: priced.gross,
      net: priced.net,
      design: priced.design,
      extras: extras,
    );
  }

  double _quotationTax() {
    if (!_gstOn) return 0;
    var total = 0.0;
    for (final item in _items) {
      final line = priceLine(item, applyGst: true, gstFraction: 0.03);
      if (!line.mrp) total += line.gst;
    }
    return total;
  }

  StockItem _stampTax(StockItem item) {
    final extras = Map<String, String>.from(item.extras);
    final line = priceLine(item, applyGst: _gstOn, gstFraction: 0.03);
    final stored = double.tryParse((extras['itemamt'] ?? extras['totalitemamount'] ?? '').trim()) ?? 0;
    final amount = stored > 0 ? stored : (line.mrp ? line.total : line.item);
    final tax = _gstOn && !line.mrp ? amount * 0.03 : 0.0;
    extras['taxamt'] = tax.toStringAsFixed(2);
    extras['gstamt'] = extras['taxamt']!;
    extras['totalwithtax'] = (amount + tax).toStringAsFixed(2);
    extras['totalitemamountwithtax'] = extras['totalwithtax']!;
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

  @override
  Widget build(BuildContext context) {
    final editing = _screen == _QuoteScreen.editor;
    final title = editing
        ? (_quotationNo.isEmpty ? tr(AppStrings.newQuotation) : _quotationNo)
        : tr(AppStrings.quotations);
    final subtitle = editing ? tr(AppStrings.customerPath) : tr('All quotations');
    return OrderQuotationScope(
      child: PopScope(
        canPop: !editing || widget.detail != null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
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
                  _header(title, subtitle),
                  Expanded(child: editing ? _editor() : _list()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(String title, String subtitle) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _headLine)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Row(
          children: [
            IconButton(
              onPressed: _back,
              tooltip: tr(AppStrings.home),
              icon: const Icon(Icons.arrow_back, size: 21, color: _ink),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _qText(size: 21, weight: FontWeight.w600, letterSpacing: -0.7)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: _qText(size: 10, color: const Color(0xFF787166))),
                ],
              ),
            ),
            if (_screen == _QuoteScreen.list)
              IconButton(
                tooltip: tr('List fields'),
                onPressed: AppHaptics.press(_chooseQuoteFields),
                icon: const Icon(Icons.tune, size: 20, color: _ink),
              ),
            const LanguageButton(),
            if (_screen == _QuoteScreen.editor && !Injection.settings.enablePos) ...[
              const SizedBox(width: 4),
              const ModulePowerButton(powerKey: ReaderPower.quotation),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _list() {
    final rows = _quotations;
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
                          tr(AppStrings.quotations).toUpperCase(),
                          style: _qText(size: 10, weight: FontWeight.w600, color: const Color(0xFF80745B), letterSpacing: 0.5),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _listQuery,
                        style: _qText(size: 12),
                        decoration: InputDecoration(
                          hintText: tr('Search quotation or customer'),
                          hintStyle: _qText(size: 12, color: _searchIcon),
                          prefixIcon: const Icon(Icons.search, size: 18, color: _searchIcon),
                          filled: true,
                          fillColor: AppColors.white,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 14),
                          border: _qBorder(_searchLine),
                          enabledBorder: _qBorder(_searchLine),
                          focusedBorder: _qBorder(const Color(0xFF967431)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_listError != null)
                        _empty(tr('Quotations'), _listError!)
                      else if (_waitingList && rows.isEmpty)
                        const SkeletonList(count: 4, shrinkWrap: true, padding: EdgeInsets.zero)
                      else if (rows.isEmpty)
                        _empty(tr('No quotations found'), tr('Search quotation or customer'))
                      else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${rows.length} ${tr(AppStrings.quotations)}',
                              style: _qText(size: 11, color: const Color(0xFF8D7C5A)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (rows.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _quotationCard(rows[index]),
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
                onPressed: AppHaptics.press(_opening ? null : _openNew),
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr(AppStrings.newQuotation)),
                style: FilledButton.styleFrom(
                  backgroundColor: _ink,
                  foregroundColor: AppColors.white,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr(AppStrings.newOrderNote),
                textAlign: TextAlign.center,
                style: _qText(size: 9, color: _note),
              ),
            ],
          ),
        ),
      ],
    );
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

  Widget _quotationCard(QuotationSummary row) {
    final number = row.number.isEmpty ? '${row.id}' : row.number;
    final customer = row.customerName.isEmpty ? '—' : row.customerName;
    final when = _listDate(row.date);
    final branch = row.branch.trim().isEmpty ? '—' : row.branch.trim();
    final pieces = row.pieces;
    final gross = _weight(row.gross);
    final net = _weight(row.net);
    final amount = row.amount.trim();
    final extras = selectedListFields(
      columns: _quoteColumns,
      selected: _fieldKeys,
      values: row.fields,
      hiddenOnCard: _shownOnCard,
    );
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ItemThumb(
                  name: row.productName.trim().isEmpty ? customer : row.productName,
                  image: preferImage(
                    row.image,
                    Injection.quotations.labeledStockImage(
                      _clientCode,
                      [...row.codes, ...stockLookupCodes([row.fields])],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: AppHaptics.press(() => _openExisting(row)),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(customer, style: _qText(size: 15, weight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(
                          number,
                          style: _qText(size: 16, weight: FontWeight.w800, color: _gold),
                        ),
                        Text(
                          when.isEmpty ? branch : '$when · $branch',
                          style: _qText(size: 10, color: const Color(0xFF7B7467), height: 1.7),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: tr(AppStrings.moreActions),
                onPressed: AppHaptics.press(() => _rowActions(row)),
                icon: const Icon(Icons.more_horiz, size: 18),
              ),
            ],
          ),
          const Divider(height: 16, color: Color(0xFFEEE9DF)),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$pieces ${pieces == 1 ? tr(AppStrings.piece) : tr(AppStrings.pieces)}'
                  ' · ${tr(AppStrings.grossShort)} $gross g'
                  '${net == '—' ? '' : ' · ${tr(AppStrings.netWeight)} $net g'}',
                  style: _qText(size: 11, color: const Color(0xFF685F4E)),
                ),
              ),
              if (amount.isNotEmpty)
                Text(amount, style: _qText(size: 11, weight: FontWeight.w600, color: const Color(0xFF685F4E))),
            ],
          ),
          if (extras.isNotEmpty) ...[
            const SizedBox(height: 8),
            ListFieldBits(fields: extras),
          ],
        ],
      ),
    );
  }

  void _rowActions(QuotationSummary row) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surface,
      builder: (context) {
        return oqDirection(SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(tr('Edit'), style: _qText(size: 15, weight: FontWeight.w600)),
                onTap: AppHaptics.press(() {
                  Navigator.pop(context);
                  _openExisting(row);
                }),
              ),
              ListTile(
                title: Text(tr('Print'), style: _qText(size: 15, weight: FontWeight.w600)),
                onTap: AppHaptics.press(() {
                  Navigator.pop(context);
                  _print(row);
                }),
              ),
              ListTile(
                title: Text(tr('Convert to Invoice'), style: _qText(size: 15, weight: FontWeight.w600)),
                onTap: AppHaptics.press(() {
                  Navigator.pop(context);
                  _convertToInvoice(row);
                }),
              ),
              ListTile(
                title: Text(tr('Delete'), style: _qText(size: 15, weight: FontWeight.w600, color: const Color(0xFFB42318))),
                onTap: AppHaptics.press(() {
                  Navigator.pop(context);
                  _delete(row);
                }),
              ),
            ],
          ),
        ));
      },
    );
  }

  Future<void> _convertToInvoice(QuotationSummary row) async {
    if (_opening || row.id == 0) return;
    setState(() => _opening = true);
    final result = await Injection.quotations.loadQuotation(
      clientCode: _clientCode,
      id: row.id,
    );
    if (!mounted) return;
    setState(() => _opening = false);
    if (result case Error(:final failure)) {
      _toast(failure.message);
      return;
    }
    final loaded = (result as Success<QuotationDetail>).data;
    final invoiced = loaded.source['IsFullyInvoiced'];
    if (invoiced == true || '$invoiced'.toLowerCase() == 'true') {
      _toast(tr('All items of this quotation are already invoiced'));
      return;
    }
    final detail = loaded.customer.name.trim().isNotEmpty
        ? loaded
        : QuotationDetail(
            id: loaded.id,
            number: loaded.number.trim().isEmpty ? row.number : loaded.number,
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
    if (quotationItemRows(detail.source).isEmpty && detail.items.isEmpty) {
      _toast(tr('This quotation has no items'));
      return;
    }
    final chosen = await _chooseInvoiceItems(detail);
    if (chosen == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SparkleInvoiceFormPage(quotation: chosen),
      ),
    );
    if (mounted) _loadQuotations(refresh: true);
  }

  Future<QuotationDetail?> _chooseInvoiceItems(QuotationDetail detail) async {
    final rows = quotationItemRows(detail.source);
    final count = rows.isNotEmpty ? rows.length : detail.items.length;
    if (count <= 1) return detail;
    final selected = <int>{for (var index = 0; index < count; index++) index};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialog) {
            return AlertDialog(
              backgroundColor: AppColors.white,
              title: Text(tr('Choose items'), style: _qText(size: 18, weight: FontWeight.w700)),
              content: SizedBox(
                width: 360,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: count,
                  itemBuilder: (context, index) {
                    final label = rows.isNotEmpty
                        ? '${rows[index]['ItemCode'] ?? rows[index]['itemCode'] ?? (index < detail.items.length ? detail.items[index].itemCode : '')}'
                        : detail.items[index].itemCode;
                    final name = rows.isNotEmpty
                        ? '${rows[index]['ProductName'] ?? rows[index]['productName'] ?? ''}'
                        : detail.items[index].name;
                    return CheckboxListTile(
                      value: selected.contains(index),
                      activeColor: AppColors.charcoal,
                      title: Text(label.trim().isEmpty ? tr('Item') : label, style: _qText(size: 14, weight: FontWeight.w600)),
                      subtitle: name.trim().isEmpty ? null : Text(name, style: _qText(size: 12)),
                      onChanged: (value) => setDialog(() {
                        if (value == true) {
                          selected.add(index);
                        } else {
                          selected.remove(index);
                        }
                      }),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('Cancel')),
                ),
                FilledButton(
                  onPressed: selected.isEmpty ? null : () => Navigator.pop(context, true),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.charcoal),
                  child: Text(tr('Convert to Invoice')),
                ),
              ],
            );
          },
        );
      },
    );
    if (confirmed != true || selected.isEmpty) return null;
    final keptRows = [
      for (final index in selected.toList()..sort())
        if (index < rows.length) rows[index],
    ];
    final keptItems = [
      for (final index in selected.toList()..sort())
        if (index < detail.items.length) detail.items[index],
    ];
    final source = Map<String, dynamic>.from(detail.source);
    if (keptRows.isNotEmpty) source['QuotationItem'] = keptRows;
    return QuotationDetail(
      id: detail.id,
      number: detail.number,
      customer: detail.customer,
      items: keptItems.isNotEmpty ? keptItems : detail.items,
      gstApplied: detail.gstApplied,
      source: source,
    );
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
      _toast(failure.message);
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
        _toast(tr('Quotation sent to the POS printer'));
      }
    } catch (error) {
      if (!mounted) return;
      _toast('$error'.replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _delete(QuotationSummary row) async {
    if (_opening || row.id == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => oqDirection(AlertDialog(
        title: Text(tr('Delete quotation'), style: _qText(size: 18, weight: FontWeight.w700)),
        content: Text(
          '${tr('Delete quotation')} ${row.number.isEmpty ? row.id : row.number}?',
          style: _qText(size: 14),
        ),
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
        _showQuotations();
        _toast(tr('Quotation deleted'));
      case Error(:final failure):
        _toast(failure.message);
    }
  }

  Widget _editor() {
    final count = _items.length;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            children: [
              Text(
                _readingTag
                    ? (_seenTags == 0 ? tr('Scanning') : '${tr('Scan')} $_seenTags')
                    : tr('A price proposal. It does not move stock.'),
                style: _qText(size: 10, weight: FontWeight.w600, color: const Color(0xFF80745B), letterSpacing: 0.5),
              ),
              const SizedBox(height: 12),
              _CustomerChooser(
                customer: _customer,
                loading: _loadingCustomers,
                onTap: _chooseCustomer,
              ),
              const SizedBox(height: 10),
              _DetailsLink(
                branch: _branch.text,
                validUntil: _validUntil,
                onTap: _editDetails,
              ),
              Row(
                children: [
                  Expanded(child: _searchField()),
                  const SizedBox(width: 8),
                  Material(
                    color: const Color(0xFFEEE6D5),
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                      onTap: AppHaptics.press(_openPicker),
                      borderRadius: BorderRadius.circular(11),
                      child: const SizedBox(
                        width: 50,
                        height: 50,
                        child: Icon(Icons.add, color: _gold),
                      ),
                    ),
                  ),
                ],
              ),
              if (_suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final item in _suggestions) _suggestionTile(item),
              ],
              if (_readingTag) ...[
                const SizedBox(height: 10),
                Text(
                  _seenTags == 0 ? tr('Scanning') : '${tr('Scan')} $_seenTags',
                  style: _qText(size: 12, weight: FontWeight.w600, color: const Color(0xFF8A682B)),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    tr(AppStrings.selectedJewellery).toUpperCase(),
                    style: _qText(size: 12, weight: FontWeight.w700, letterSpacing: 0.4),
                  ),
                  const Spacer(),
                  Text(
                    '$count ${count == 1 ? tr(AppStrings.piece) : tr(AppStrings.pieces)}',
                    style: _qText(size: 12, color: _muted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_items.isEmpty)
                _empty(tr(AppStrings.noPiecesYet), tr(AppStrings.scanOrSelect))
              else
                for (final item in _items)
                  _pieceCard(item),
              TextButton.icon(
                onPressed: AppHaptics.press(_openPicker),
                icon: const Icon(Icons.add, size: 16),
                label: Text(tr(AppStrings.addAnotherPiece), style: _qText(size: 13, weight: FontWeight.w600)),
              ),
              const _PricePending(),
              const SizedBox(height: 8),
              Text(
                tr('A price proposal. It does not move stock.'),
                style: _qText(size: 12, color: _muted),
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
              Row(
                children: [
                  Text('$count', style: _qText(size: 14, weight: FontWeight.w700)),
                  Text(' ${tr(AppStrings.pieces)}', style: _qText(size: 13, color: _muted)),
                  const Spacer(),
                  Text(
                    '${tr(AppStrings.grossShort)} ${_gross.toStringAsFixed(3)} g',
                    style: _qText(size: 13),
                  ),
                ],
              ),
              Row(
                children: [
                  Checkbox(
                    value: _gstOn,
                    activeColor: _gold,
                    onChanged: (value) => setState(() {
                      _gstOn = value ?? false;
                      for (var i = 0; i < _items.length; i++) {
                        _items[i] = _stampTax(_items[i]);
                      }
                    }),
                  ),
                  Text(tr('GST 3%'), style: _qText(size: 12, weight: FontWeight.w700)),
                  const Spacer(),
                  Text(
                    '${tr('Tax Amt')} ${_quotationTax().toStringAsFixed(2)}',
                    style: _qText(size: 12),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 64,
                    height: 52,
                    child: OutlinedButton(
                      onPressed: AppHaptics.press(_readingTag ? null : _readTagIntoQuotation),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: const Color(0xFFEEE5D1),
                        foregroundColor: _gold,
                        side: const BorderSide(color: Color(0xFFDFCEA9)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                        padding: EdgeInsets.zero,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(_readingTag ? Icons.pause : Icons.document_scanner_outlined, size: 18),
                          Text(
                            _readingTag ? tr('Scanning') : tr(AppStrings.scan),
                            style: _qText(size: 9, weight: FontWeight.w600, color: _gold),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: AppHaptics.press(count == 0 ? null : _review),
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      label: Text(tr(AppStrings.reviewQuotation)),
                      style: FilledButton.styleFrom(
                        backgroundColor: _ink,
                        foregroundColor: AppColors.white,
                        disabledBackgroundColor: const Color(0xFFDDD8CC),
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tr('Draft only. No stock or order is changed.'),
                textAlign: TextAlign.center,
                style: _qText(size: 9, color: _note),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _lookup,
      onChanged: _onLookupChanged,
      onSubmitted: (_) => _scanLookup(),
      style: _qText(size: 12),
      decoration: InputDecoration(
        hintText: tr(AppStrings.rfidOrItem),
        hintStyle: _qText(size: 12, color: _searchIcon),
        prefixIcon: const Icon(Icons.search, size: 18, color: _searchIcon),
        suffixIcon: IconButton(
          tooltip: tr('Scan QR or barcode'),
          onPressed: AppHaptics.press(_scanCamera),
          icon: const Icon(Icons.qr_code_scanner, size: 20, color: _searchIcon),
        ),
        filled: true,
        fillColor: AppColors.white,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: _qBorder(_searchLine),
        enabledBorder: _qBorder(_searchLine),
        focusedBorder: _qBorder(const Color(0xFF967431)),
      ),
    );
  }

  Widget _suggestionTile(StockItem item) {
    final added = _items.any((current) => current.identity == item.identity);
    final name = item.name.isEmpty ? item.itemCode : item.name;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: !added,
      leading: _thumb(name),
      title: Text('${item.itemCode} · $name', style: _qText(size: 13, weight: FontWeight.w600)),
      subtitle: Text(
        '${tr(AppStrings.grossShort)} ${item.gross.isEmpty ? '—' : item.gross} g',
        style: _qText(size: 11, color: _muted),
      ),
      trailing: Icon(added ? Icons.check : Icons.add, color: _gold),
      onTap: AppHaptics.press(added ? null : () => _addItem(item)),
    );
  }

  Widget _pieceCard(StockItem item) {
    final name = item.name.isEmpty ? item.itemCode : item.name;
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: AppHaptics.press(() => _editPiece(item)),
              borderRadius: BorderRadius.circular(12),
              child: Row(
                children: [
                  ItemThumb(
                    name: name,
                    image: preferImage(
                      namedImage(item.extras),
                      Injection.quotations.labeledStockImage(_clientCode, [
                        item.itemCode,
                        item.rfid,
                        item.identity,
                        ...stockLookupCodes([item.extras]),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: _qText(size: 13, weight: FontWeight.w600)),
                        Text(
                          '${item.itemCode} · ${tr(AppStrings.grossShort)} ${item.gross.isEmpty ? '—' : item.gross} g\n'
                          '${tr(AppStrings.netWeight)} ${item.net.isEmpty ? '—' : item.net}${item.net.isEmpty ? '' : ' g'} · RFID ${item.rfid.isEmpty ? '—' : item.rfid}',
                          style: _qText(size: 10, color: const Color(0xFF7A705F), height: 1.6),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: tr(AppStrings.removeThisPiece),
            onPressed: () => setState(() => _items.remove(item)),
            icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFA27361)),
          ),
        ],
      ),
    );
  }

  String _pieceValue(StockItem item, List<String> keys, [String fallback = '']) {
    for (final key in keys) {
      final value = (item.extras[key] ?? '').trim();
      if (value.isNotEmpty && value.toLowerCase() != 'null') return value;
    }
    return fallback;
  }

  Future<void> _editPiece(StockItem item) async {
    final index = _items.indexWhere((current) => current.identity == item.identity);
    if (index < 0) return;
    var purityRates = const <String, double>{};
    if (_clientCode.isNotEmpty) {
      purityRates = await Injection.orders.dailyRates(_clientCode);
    }
    if (!mounted) return;
    final fields = <String, TextEditingController>{
      'category': TextEditingController(text: _pieceValue(item, const ['categoryname', 'category'])),
      'product': TextEditingController(text: _pieceValue(item, const ['productname', 'name'], item.name)),
      'branch': TextEditingController(text: _pieceValue(item, const ['branchname', 'branch'], _branch.text)),
      'design': TextEditingController(text: item.design.isNotEmpty ? item.design : _pieceValue(item, const ['designname', 'design'])),
      'purity': TextEditingController(text: _pieceValue(item, const ['purity', 'purityname'])),
      'pcs': TextEditingController(text: _pieceValue(item, const ['pieces', 'pcs', 'quantity'], '1')),
      'stonepcs': TextEditingController(text: _pieceValue(item, const ['stonepcs', 'stonepieces', 'totalstonepieces'])),
      'diamondpcs': TextEditingController(text: _pieceValue(item, const ['diamondpcs', 'diamondpieces', 'totaldiamondpieces'])),
      'total': TextEditingController(text: _pieceValue(item, const ['totalwt', 'totalweight'], item.gross)),
      'gross': TextEditingController(text: item.gross.isNotEmpty ? item.gross : _pieceValue(item, const ['grosswt', 'grossweight'])),
      'stone': TextEditingController(text: _pieceValue(item, const ['stonewt', 'stoneweight', 'totalstoneweight'])),
      'diamond': TextEditingController(text: _pieceValue(item, const ['diamondwt', 'diamondweight', 'totaldiamondweight'])),
      'diamondrate': TextEditingController(text: _pieceValue(item, const ['diamondrate', 'diamondsellrate', 'diasellrate'])),
      'net': TextEditingController(text: item.net.isNotEmpty ? item.net : _pieceValue(item, const ['netwt', 'netweight'])),
      'wastage': TextEditingController(text: _pieceValue(item, const ['wastage', 'makingpercent', 'makingpercentage'])),
      'makinggram': TextEditingController(text: _pieceValue(item, const ['makingpergram'])),
      'fixmaking': TextEditingController(text: _pieceValue(item, const ['makingfixedamt', 'fixmaking', 'makingfixed'])),
      'fine': TextEditingController(text: _pieceValue(item, const ['finepluswt', 'finewastagewt', 'fixedwt'])),
      'rate': TextEditingController(text: _pieceValue(item, const ['rate', 'metalrate', 'goldrate', 'todaysrate'])),
      'mrp': TextEditingController(text: _pieceValue(item, const ['mrp'])),
      'stoneamt': TextEditingController(text: _pieceValue(item, const ['stoneamt', 'stoneamount', 'totalstoneamount'])),
      'diamondamt': TextEditingController(text: _pieceValue(item, const ['diamondamt', 'diamondamount', 'totaldiamondamount'])),
      'metal': TextEditingController(text: _pieceValue(item, const ['metalamt', 'metalamount'])),
      'making': TextEditingController(text: _pieceValue(item, const ['makingamt', 'makingamount', 'makingcharg'])),
      'amount': TextEditingController(text: _pieceValue(item, const ['itemamt', 'itemamount', 'totalitemamount', 'amount'])),
      'tax': TextEditingController(text: _pieceValue(item, const ['taxamt', 'gstamt', 'taxamount'])),
      'withtax': TextEditingController(text: _pieceValue(item, const ['totalwithtax', 'totalitemamountwithtax'])),
    };
    var lockNet = false;
    var keepMaking = false;
    var keepAmount = false;
    var keepDiamondAmt = false;
    var keepFine = false;
    var purityChanged = false;
    var writing = false;

    void write(String key, String value) {
      final controller = fields[key]!;
      if (controller.text == value) return;
      writing = true;
      controller.text = value;
      writing = false;
    }

    StockItem draftItem() {
      final extras = Map<String, String>.from(item.extras);
      extras['categoryname'] = fields['category']!.text.trim();
      extras['productname'] = fields['product']!.text.trim();
      extras['branchname'] = fields['branch']!.text.trim();
      extras['designname'] = fields['design']!.text.trim();
      extras['purity'] = fields['purity']!.text.trim();
      extras['pieces'] = fields['pcs']!.text.trim();
      extras['stonepcs'] = fields['stonepcs']!.text.trim();
      extras['stonepieces'] = extras['stonepcs']!;
      extras['diamondpcs'] = fields['diamondpcs']!.text.trim();
      extras['diamondpieces'] = extras['diamondpcs']!;
      extras['totalwt'] = fields['total']!.text.trim();
      extras['grosswt'] = fields['gross']!.text.trim();
      extras['stonewt'] = fields['stone']!.text.trim();
      extras['diamondwt'] = fields['diamond']!.text.trim();
      extras['diamondrate'] = fields['diamondrate']!.text.trim();
      extras['netwt'] = fields['net']!.text.trim();
      extras['makingpercent'] = fields['wastage']!.text.trim();
      extras['wastage'] = fields['wastage']!.text.trim();
      extras['makingpergram'] = fields['makinggram']!.text.trim();
      extras['makingfixedamt'] = fields['fixmaking']!.text.trim();
      extras['finepluswt'] = fields['fine']!.text.trim();
      extras['rate'] = fields['rate']!.text.trim();
      extras['metalrate'] = extras['rate']!;
      extras['mrp'] = fields['mrp']!.text.trim();
      extras['stoneamt'] = fields['stoneamt']!.text.trim();
      extras['stoneamount'] = extras['stoneamt']!;
      extras['diamondamt'] = fields['diamondamt']!.text.trim();
      extras['diamondamount'] = extras['diamondamt']!;
      extras['metalamt'] = fields['metal']!.text.trim();
      extras['makingamt'] = fields['making']!.text.trim();
      extras['itemamt'] = fields['amount']!.text.trim();
      extras['taxamt'] = fields['tax']!.text.trim();
      extras['totalwithtax'] = fields['withtax']!.text.trim();
      return StockItem(
        itemCode: item.itemCode,
        name: fields['product']!.text.trim().isEmpty ? item.name : fields['product']!.text.trim(),
        rfid: item.rfid,
        gross: fields['gross']!.text.trim().isNotEmpty
            ? fields['gross']!.text.trim()
            : fields['total']!.text.trim(),
        net: fields['net']!.text.trim(),
        design: fields['design']!.text.trim(),
        extras: extras,
      );
    }

    void recalc() {
      if (writing) return;
      final purity = fields['purity']!.text.trim().toLowerCase();
      final purityId = (item.extras['purityid'] ?? '').trim();
      final idRate = purityId.isEmpty || purityId == '0' ? 0.0 : (purityRates['id:$purityId'] ?? 0);
      final purityRate = purityChanged ? (idRate > 0 ? idRate : (purityRates[purity] ?? 0)) : 0.0;
      var draft = keepDiamondAmt ? draftItem() : withDiamondAmount(draftItem());
      if (purityChanged && purityRate <= 0) {
        final extras = Map<String, String>.from(draft.extras);
        extras['rate'] = '0.00';
        extras['metalrate'] = '0.00';
        extras['goldrate'] = '0.00';
        extras['ratepergram'] = '0.00';
        extras['todaysrate'] = '0.00';
        draft = StockItem(
          itemCode: draft.itemCode,
          name: draft.name,
          rfid: draft.rfid,
          gross: draft.gross,
          net: draft.net,
          design: draft.design,
          extras: extras,
        );
      }
      var priced = priceQuotationEdit(draft, lockNet: lockNet, purityRate: purityRate);
      final line = priceLine(priced, applyGst: false, gstFraction: 0);
      var making = keepMaking
          ? (double.tryParse(fields['making']!.text.trim()) ?? line.making)
          : line.making;
      var amount = line.mrp ? line.total : line.stone + line.diamond + line.metal + making;
      if (!line.mrp && keepAmount) {
        final typed = double.tryParse(fields['amount']!.text.trim());
        if (typed != null && typed > 0) amount = typed;
      }
      final tax = _gstOn && !line.mrp ? amount * 0.03 : 0.0;
      write('metal', line.metal.toStringAsFixed(2));
      if (!keepDiamondAmt) write('diamondamt', line.diamond.toStringAsFixed(2));
      write('tax', tax.toStringAsFixed(2));
      write('withtax', (amount + tax).toStringAsFixed(2));
      final net = double.tryParse(priced.net) ?? line.net;
      final wastage = double.tryParse(fields['wastage']!.text.trim()) ?? 0;
      final finePer = double.tryParse(_pieceValue(item, const ['fineper', 'finepercentage'])) ?? 0;
      final typedFine = double.tryParse(fields['fine']!.text.trim()) ?? 0;
      final fine = keepFine
          ? typedFine
          : ((finePer > 0 || wastage > 0)
              ? net * ((finePer > 0 ? finePer : 100) + wastage) / 100
              : typedFine);
      write('net', priced.net);
      if (purityChanged) write('rate', purityRate > 0 ? purityRate.toStringAsFixed(2) : '0.00');
      if (!keepMaking) write('making', making.toStringAsFixed(2));
      if (!keepAmount) write('amount', amount.toStringAsFixed(2));
      if (!keepFine) write('fine', fine.toStringAsFixed(3));
      if (fields['total']!.text.trim().isEmpty) write('total', priced.gross);
    }

    if (fields['making']!.text.trim().isEmpty ||
        fields['amount']!.text.trim().isEmpty ||
        fields['fine']!.text.trim().isEmpty ||
        fields['metal']!.text.trim().isEmpty ||
        fields['tax']!.text.trim().isEmpty ||
        fields['withtax']!.text.trim().isEmpty) {
      recalc();
    }
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SheetInset(
          child: oqDirection(Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.82,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('Edit'), style: _qText(size: 18, weight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ItemThumb(
                        name: item.name.isEmpty ? item.itemCode : item.name,
                        image: preferImage(
                          namedImage(item.extras),
                          Injection.quotations.labeledStockImage(_clientCode, [
                            item.itemCode,
                            item.rfid,
                            item.identity,
                            ...stockLookupCodes([item.extras]),
                          ]),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          item.itemCode.isEmpty ? item.rfid : item.itemCode,
                          style: _qText(size: 13, color: _muted),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final entry in [
                          ('branch', tr('Branch'), false),
                          ('category', tr('Category'), false),
                          ('product', tr('Product'), false),
                          ('design', tr('Design'), false),
                          ('purity', tr('Purity'), false),
                          ('total', tr('Total Wt'), true),
                          ('gross', tr(AppStrings.grossShort), true),
                          ('stone', tr('Stone Wt'), true),
                          ('diamond', tr('Diamond Wt (ct)'), true),
                          ('diamondrate', tr('Diamond Rate'), true),
                          ('net', tr(AppStrings.netWeight), true),
                          ('pcs', tr('Pcs'), true),
                          ('stonepcs', tr('Stone Pcs'), true),
                          ('diamondpcs', tr('Diamond Pcs'), true),
                          ('rate', tr('Rate'), true),
                          ('wastage', tr('Wastage %'), true),
                          ('makinggram', tr('Making/gm'), true),
                          ('fixmaking', tr('Fix Making'), true),
                          ('metal', tr('Metal Amt'), true),
                          ('stoneamt', tr('Stone Amt'), true),
                          ('diamondamt', tr('Diamond Amt'), true),
                          ('making', tr('Making Amt'), true),
                          ('amount', tr('Total Item Amt'), true),
                          ('tax', tr('Tax Amt'), true),
                          ('withtax', tr('Total item amount'), true),
                          ('mrp', tr('MRP'), true),
                          ('fine', tr('Fine + Wastage'), true),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: TextField(
                              controller: fields[entry.$1],
                              readOnly: entry.$1 == 'tax' || entry.$1 == 'withtax',
                              style: _qText(size: 14),
                              keyboardType: entry.$3
                                  ? const TextInputType.numberWithOptions(decimal: true)
                                  : TextInputType.text,
                              decoration: _qInput(entry.$2),
                              onChanged: (_) {
                                if (writing) return;
                                if (entry.$1 == 'net') lockNet = true;
                                if (entry.$1 == 'gross' ||
                                    entry.$1 == 'total' ||
                                    entry.$1 == 'stone' ||
                                    entry.$1 == 'diamond') {
                                  lockNet = false;
                                }
                                if (entry.$1 == 'making') {
                                  keepMaking = true;
                                  keepAmount = false;
                                } else if (entry.$1 == 'amount') {
                                  keepAmount = true;
                                } else if (entry.$1 == 'diamondamt') {
                                  keepDiamondAmt = true;
                                } else if (entry.$1 != 'fine') {
                                  if (entry.$1 == 'diamond' || entry.$1 == 'diamondrate' || entry.$1 == 'rate') keepDiamondAmt = false;
                                  keepMaking = false;
                                  keepAmount = false;
                                }
                                if (entry.$1 == 'fine') {
                                  keepFine = true;
                                } else if (entry.$1 == 'gross' ||
                                    entry.$1 == 'stone' ||
                                    entry.$1 == 'diamond' ||
                                    entry.$1 == 'net' ||
                                    entry.$1 == 'wastage') {
                                  keepFine = false;
                                }
                                if (entry.$1 == 'purity') purityChanged = true;
                                if (entry.$1 == 'gross' ||
                                    entry.$1 == 'stone' ||
                                    entry.$1 == 'diamond' ||
                                    entry.$1 == 'net' ||
                                    entry.$1 == 'wastage' ||
                                    entry.$1 == 'makinggram' ||
                                    entry.$1 == 'fixmaking' ||
                                    entry.$1 == 'stoneamt' ||
                                    entry.$1 == 'diamondamt' ||
                                    entry.$1 == 'purity' ||
                                    entry.$1 == 'making' ||
                                    entry.$1 == 'rate' ||
                                    entry.$1 == 'mrp' ||
                                    entry.$1 == 'metal') {
                                  recalc();
                                }
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF20201E),
                      foregroundColor: AppColors.white,
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () {
                      recalc();
                      Navigator.pop(context, true);
                    },
                    child: Text(tr('Apply details')),
                  ),
                ],
              ),
            ),
          )),
        );
      },
    );
    if (saved == true && mounted) {
      recalc();
      final purity = fields['purity']!.text.trim().toLowerCase();
      var priced = priceQuotationEdit(
        draftItem(),
        lockNet: lockNet,
        purityRate: purityChanged ? (purityRates[purity] ?? 0) : 0,
      );
      final extras = Map<String, String>.from(priced.extras);
      extras['rate'] = fields['rate']!.text.trim();
      extras['metalrate'] = extras['rate']!;
      extras['mrp'] = fields['mrp']!.text.trim();
      extras['metalamt'] = fields['metal']!.text.trim();
      extras['metalamount'] = extras['metalamt']!;
      extras['makingamt'] = fields['making']!.text.trim();
      extras['itemamt'] = fields['amount']!.text.trim();
      extras['totalitemamount'] = extras['itemamt']!;
      extras['taxamt'] = fields['tax']!.text.trim();
      extras['gstamt'] = extras['taxamt']!;
      extras['totalwithtax'] = fields['withtax']!.text.trim();
      extras['totalitemamountwithtax'] = extras['totalwithtax']!;
      extras['finepluswt'] = fields['fine']!.text.trim();
      extras['totalwt'] = fields['total']!.text.trim();
      extras['categoryname'] = fields['category']!.text.trim();
      extras['productname'] = fields['product']!.text.trim();
      extras['branchname'] = fields['branch']!.text.trim();
      extras['purity'] = fields['purity']!.text.trim();
      extras['pieces'] = fields['pcs']!.text.trim();
      extras['wastage'] = fields['wastage']!.text.trim();
      extras['makingpercent'] = fields['wastage']!.text.trim();
      extras['stonewt'] = fields['stone']!.text.trim();
      extras['diamondwt'] = fields['diamond']!.text.trim();
      extras['diamondrate'] = fields['diamondrate']!.text.trim();
      extras['stonepcs'] = fields['stonepcs']!.text.trim();
      extras['stonepieces'] = extras['stonepcs']!;
      extras['diamondpcs'] = fields['diamondpcs']!.text.trim();
      extras['diamondpieces'] = extras['diamondpcs']!;
      extras['makingpergram'] = fields['makinggram']!.text.trim();
      extras['makingfixedamt'] = fields['fixmaking']!.text.trim();
      extras['stoneamt'] = fields['stoneamt']!.text.trim();
      extras['stoneamount'] = extras['stoneamt']!;
      extras['diamondamt'] = fields['diamondamt']!.text.trim();
      extras['diamondamount'] = extras['diamondamt']!;
      extras['grosswt'] = fields['gross']!.text.trim();
      extras['netwt'] = priced.net;
      setState(() {
        _items[index] = StockItem(
          itemCode: priced.itemCode,
          name: priced.name,
          rfid: priced.rfid,
          gross: priced.gross,
          net: priced.net,
          design: priced.design,
          extras: extras,
        );
      });
    }
    for (final controller in fields.values) {
      controller.dispose();
    }
  }

  Widget _empty(String title, String body) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Text(title, textAlign: TextAlign.center, style: _qText(size: 16, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center, style: _qText(size: 12, color: _muted, height: 1.5)),
        ],
      ),
    );
  }

  Widget _thumb(String name) {
    return Container(
      width: 41,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFF4EFE4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        name.isEmpty ? '?' : name.characters.first,
        style: _qText(size: 16, weight: FontWeight.w700, color: _gold),
      ),
    );
  }

  Future<void> _chooseCustomer() async {
    final selected = await showModalBottomSheet<CustomerRecord>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SheetInset(child: oqDirection(_CustomerSheet(
        index: _customers,
        clientCode: _clientCode,
        onCreated: (record) {
          setState(() => _customers = _customers.add(record));
        },
      ))),
    );
    if (selected != null) setState(() => _customer = selected);
  }

  Future<void> _editDetails() async {
    final branch = TextEditingController(text: _branch.text);
    final reference = TextEditingController(text: _reference.text);
    final notes = TextEditingController(text: _notes.text);
    var docDate = _docDate;
    var validUntil = _validUntil;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SheetInset(
          child: StatefulBuilder(
          builder: (context, setSheet) {
            return oqDirection(Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('Document details'), style: _qText(size: 18, weight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  TextField(controller: branch, style: _qText(size: 14), decoration: _qInput(tr('Branch'))),
                  TextField(
                    readOnly: true,
                    style: _qText(size: 14),
                    decoration: _qInput(tr('Document date'), hint: _formatDate(docDate)),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                        initialDate: docDate,
                      );
                      if (picked != null) setSheet(() => docDate = picked);
                    },
                  ),
                  TextField(
                    readOnly: true,
                    style: _qText(size: 14),
                    decoration: _qInput(tr('Valid until'), hint: _formatDate(validUntil)),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                        initialDate: validUntil,
                      );
                      if (picked != null) setSheet(() => validUntil = picked);
                    },
                  ),
                  TextField(controller: reference, style: _qText(size: 14), decoration: _qInput(tr('Reference'))),
                  TextField(controller: notes, style: _qText(size: 14), decoration: _qInput(tr('Notes'))),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF20201E),
                      foregroundColor: AppColors.white,
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () {
                      if (validUntil.isBefore(docDate)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('Valid-until date cannot be before the document date.'))),
                        );
                        return;
                      }
                      Navigator.pop(context, true);
                    },
                    child: Text(tr('Apply details')),
                  ),
                ],
              ),
            ));
          },
          ),
        );
      },
    );
    if (saved == true && mounted) {
      setState(() {
        _branch.text = branch.text.trim();
        _reference.text = reference.text.trim();
        _notes.text = notes.text.trim();
        _docDate = docDate;
        _validUntil = validUntil;
      });
    }
    branch.dispose();
    reference.dispose();
    notes.dispose();
  }

  void _review() {
    if (_customer == null || _items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Choose a customer and add at least one piece.'))),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SheetInset(child: oqDirection(Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Review quotation'), style: _qText(size: 18, weight: FontWeight.w700)),
              const SizedBox(height: 12),
              _reviewLine(tr('Customer'), _customer!.name),
              _reviewLine(tr('Branch'), _branch.text.isEmpty ? tr('Not set') : _branch.text),
              _reviewLine(tr('Valid until'), _formatDate(_validUntil)),
              _reviewLine(tr('Pieces / gross'), '${_items.length} / ${_gross.toStringAsFixed(3)} g'),
              const SizedBox(height: 8),
              const _PricePending(),
              const SizedBox(height: 8),
              Text(
                tr('A price proposal. It does not move stock.'),
                style: _qText(size: 12, color: const Color(0xFF6D6B66)),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF20201E),
                  foregroundColor: AppColors.white,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _saving ? null : _saveQuotation,
                child: Text(_quotationId > 0 ? tr('Update') : tr('Save')),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Draft only. No stock or order is changed.'),
                textAlign: TextAlign.center,
                style: _qText(size: 12, color: const Color(0xFF6D6B66)),
              ),
            ],
          ),
        )));
      },
    );
  }

  Future<void> _saveQuotation() async {
    final customer = _customer;
    if (customer == null || _items.isEmpty || _saving) return;
    final editing = _quotationId > 0;
    setState(() => _saving = true);
    final taxed = [for (final item in _items) _stampTax(item)];
    final result = await Injection.quotations.saveQuotation(
      clientCode: _clientCode,
      customer: customer,
      items: taxed,
      gstApplied: _gstOn,
      gstRate: _gstOn ? 0.03 : 0,
      id: _quotationId,
      number: _quotationNo,
      source: _source,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case Success(:final data):
        Injection.quotations.rememberQuotationCustomer(
          number: data,
          customerName: customer.name,
        );
        Injection.quotations.saveDraft(
          QuotationDraft(
            customerName: customer.name,
            items: List<StockItem>.from(_items),
            posMode: false,
            createdAt: DateTime.now(),
          ),
        );
        if (!mounted) return;
        final message = editing
            ? 'Quotation updated successfully'
            : (data.isEmpty ? 'Quotation saved' : 'Quotation $data saved');
        Navigator.pop(context);
        if (widget.detail != null) {
          Navigator.pop(context, message);
          return;
        }
        _clearDraft();
        _goList();
        _toast(message);
      case Error(:final failure):
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }
}

Widget _reviewLine(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label, style: _qText(size: 13, color: const Color(0xFF6D6B66)))),
        Text(value, style: _qText(size: 13, weight: FontWeight.w700)),
      ],
    ),
  );
}

String _formatDate(DateTime date) {
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}

class _CustomerChooser extends StatelessWidget {
  const _CustomerChooser({
    required this.customer,
    required this.loading,
    required this.onTap,
  });

  final CustomerRecord? customer;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = customer != null && customer!.name.isNotEmpty ? customer!.name : tr(AppStrings.chooseCustomer);
    return Material(
      color: const Color(0xFFF8F2E6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: const BorderSide(color: Color(0xFFDFD3B8)),
      ),
      child: InkWell(
        onTap: AppHaptics.press(onTap),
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
                    Text(tr(AppStrings.customerLabel), style: _qText(size: 9, color: const Color(0xFF80704F))),
                    Text(
                      loading ? tr(AppStrings.chooseCustomer) : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _qText(size: 14, weight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.expand_more, color: Color(0xFF8B6A2E)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailsLink extends StatelessWidget {
  const _DetailsLink({
    required this.branch,
    required this.validUntil,
    required this.onTap,
  });

  final String branch;
  final DateTime validUntil;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: AppHaptics.press(onTap),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    branch.isEmpty ? tr(AppStrings.chooseBranch) : branch,
                    style: _qText(size: 14, weight: FontWeight.w600),
                  ),
                  Text(
                    '${tr('Valid until')} ${_formatDate(validUntil)}',
                    style: _qText(size: 11, color: const Color(0xFF6D6B66)),
                  ),
                ],
              ),
            ),
            Text(tr('Details'), style: _qText(size: 12, color: const Color(0xFF85652C))),
            const Icon(Icons.tune, size: 16, color: Color(0xFF85652C)),
          ],
        ),
      ),
    );
  }
}

class _PricePending extends StatelessWidget {
  const _PricePending();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0EBE0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE3D9C4)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(tr('Document amount'), style: _qText(size: 13))),
          Text(tr('Pricing pending'), style: _qText(size: 13, weight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _CustomerSheet extends StatefulWidget {
  const _CustomerSheet({
    required this.index,
    required this.clientCode,
    required this.onCreated,
  });

  final CustomerIndex index;
  final String clientCode;
  final ValueChanged<CustomerRecord> onCreated;

  @override
  State<_CustomerSheet> createState() => _CustomerSheetState();
}

class _CustomerSheetState extends State<_CustomerSheet> {
  final TextEditingController _query = TextEditingController();
  late List<CustomerRecord> _matches;

  @override
  void initState() {
    super.initState();
    _matches = widget.index.search('');
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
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
              style: _qText(size: 12),
              decoration: InputDecoration(
                hintText: tr('Customer name'),
                hintStyle: _qText(size: 12, color: const Color(0xFF8C7B57)),
                prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF8C7B57)),
                filled: true,
                fillColor: AppColors.white,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: _qBorder(const Color(0xFFDAD5CA)),
                enabledBorder: _qBorder(const Color(0xFFDAD5CA)),
                focusedBorder: _qBorder(const Color(0xFF967431)),
              ),
              onChanged: (value) {
                setState(() {
                  _matches = widget.index.search(
                    value,
                    limit: AppConstants.customerResultLimit,
                  );
                });
              },
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _matches.length,
              itemBuilder: (context, index) {
                final customer = _matches[index];
                return ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(customer.name, style: _qText(size: 14, weight: FontWeight.w600)),
                  subtitle: Text(
                    customer.mobile.isEmpty ? tr('No mobile') : customer.mobile,
                    style: _qText(size: 11, color: const Color(0xFF6D6B66)),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: AppHaptics.press(() => Navigator.pop(context, customer)),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: TextButton.icon(
              onPressed: AppHaptics.press(() => _addCustomer(context)),
              icon: const Icon(Icons.add),
              label: Text(tr(AppStrings.addCustomer), style: _qText(size: 13, weight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addCustomer(BuildContext context) async {
    final created = await Navigator.push<CustomerRecord>(
      context,
      MaterialPageRoute(builder: (_) => const AddCustomerPage()),
    );
    if (created == null || !context.mounted) return;
    widget.onCreated(created);
    Navigator.pop(context, created);
  }
}

TextStyle _qText({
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

InputDecoration _qInput(String label, {String? hint}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: _qText(size: 12, color: const Color(0xFF6D6B66)),
    hintStyle: _qText(size: 14),
    filled: true,
    fillColor: AppColors.white,
    border: _qBorder(const Color(0xFFD5CBBC)),
    enabledBorder: _qBorder(const Color(0xFFD5CBBC)),
    focusedBorder: _qBorder(const Color(0xFF967431)),
  );
}

OutlineInputBorder _qBorder(Color color) {
  return OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(10)),
    borderSide: BorderSide(color: color),
  );
}
