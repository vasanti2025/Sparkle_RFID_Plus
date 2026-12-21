import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/locale/oq_text.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/rfid/module_power_button.dart';
import '../../../../core/rfid/reader_power.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/list_fields.dart';
import '../../../../core/widgets/item_thumb.dart';
import '../../../../core/widgets/list_field_sheet.dart';
import '../../../../core/widgets/skeleton_list.dart';
import '../../../../core/theme/sheet_inset.dart';
import '../../../../core/utils/result.dart';
import '../../../quotation/domain/entities/customer_record.dart';
import '../../../quotation/domain/entities/quotation_detail.dart';
import '../../../quotation/domain/entities/stock_item.dart';
import '../../../quotation/presentation/pages/pos_quotation_page.dart';
import '../../../quotation/presentation/quotation_output.dart';
import '../../domain/order_math.dart';
import '../demo/order_demo_session.dart';
import '../order_pdf.dart';
import '../sparkle_order_live.dart';
import '../../../../core/theme/app_haptics.dart';

enum _OrderPage { list, editor }

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  static const _surface = Color(0xFFFAF9F7);
  static const _ink = Color(0xFF20201E);
  static const _headLine = Color(0xFFE8E3D9);
  static const _line = Color(0xFFE3DDD1);
  static const _muted = Color(0xFF6D6B66);
  static const _gold = Color(0xFF85652C);
  static const _tagFill = Color(0xFFEEE9DD);
  static const _tagInk = Color(0xFF837657);
  static const _tagLine = Color(0xFFE3DAC6);
  static const _searchLine = Color(0xFFDAD5CA);
  static const _searchIcon = Color(0xFF8C7B57);
  static const _note = Color(0xFF817866);

  final _session = OrderDemoSession.instance;
  final _live = SparkleOrderLive();
  final _tray = RfidTrayScan();
  final _orderQuery = TextEditingController();
  final _itemQuery = TextEditingController();
  var _page = _OrderPage.list;
  static const _fieldPref = 'order_list_card_fields';
  static const _shownOnCard = {
    'customername',
    'name',
    'orderno',
    'ordernumber',
    'customorderno',
    'orderdate',
    'branchname',
    'branch',
  };

  var _loadingList = true;
  Set<String> _fieldKeys = const {};
  var _capturing = false;
  Timer? _timer;
  String? _removeId;

  @override
  void initState() {
    super.initState();
    _orderQuery.text = _session.query;
    _orderQuery.addListener(() {
      _session.query = _orderQuery.text;
      if (mounted && _page == _OrderPage.list) setState(() {});
    });
    _itemQuery.addListener(() {
      _rememberTypedStock();
      if (mounted && _page == _OrderPage.editor) setState(() {});
    });
    _live.open(_session, () {
      if (mounted) setState(() {});
    }).whenComplete(() {
      if (mounted) setState(() => _loadingList = false);
    });
    unawaited(_loadFieldKeys());
    if (AppSession.clientCode.isNotEmpty) {
      unawaited(Injection.quotations.warmLabeledStock(AppSession.clientCode, () {
        if (mounted) setState(() {});
      }));
    }
  }

  Future<void> _loadFieldKeys() async {
    final saved = await ListFieldChoice.read(_fieldPref, const {});
    if (!mounted) return;
    setState(() => _fieldKeys = saved);
  }

  List<(String, String)> get _orderColumns => listFieldColumns(_session.orders.map((order) => order.fields));

  Future<void> _chooseOrderFields() async {
    final chosen = await ListFieldChoice.show(context, columns: _orderColumns, selected: _fieldKeys);
    if (chosen == null || !mounted) return;
    setState(() => _fieldKeys = chosen);
    await ListFieldChoice.write(_fieldPref, chosen);
  }

  void _rememberTypedStock() {
    final query = _itemQuery.text.trim();
    if (query.isEmpty || AppSession.clientCode.isEmpty) return;
    final matches = Injection.quotations.labeledStockMatching(AppSession.clientCode, query);
    _session.rememberCatalog(matches.take(40).map(pieceFromStock));
  }

  @override
  void dispose() {
    _stopScan();
    _tray.cancel();
    _orderQuery.dispose();
    _itemQuery.dispose();
    super.dispose();
  }

  DemoOrder? get _draft => _session.draft;

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _stopScan() {
    _timer?.cancel();
    _timer = null;
    _capturing = false;
  }

  void _goList() {
    _stopScan();
    _itemQuery.clear();
    setState(() => _page = _OrderPage.list);
  }

  void _back() {
    if (_page == _OrderPage.editor && (_draft?.dirty ?? false)) {
      _leaveSheet();
      return;
    }
    if (_page == _OrderPage.editor) {
      _session.draft = null;
      _goList();
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _openNew() {
    if (Injection.settings.enablePos) {
      unawaited(_openPosOrder());
      return;
    }
    _stopScan();
    _session.startNew();
    _itemQuery.clear();
    setState(() => _page = _OrderPage.editor);
  }

  void _openEdit(String id) {
    if (Injection.settings.enablePos) {
      final order = _session.orders.cast<DemoOrder?>().firstWhere(
        (item) => item?.id == id,
        orElse: () => null,
      );
      final detail = order == null ? null : Injection.orders.detailFor(order.serverId);
      if (detail != null) {
        unawaited(_openPosOrder(detail));
        return;
      }
    }
    _stopScan();
    _session.startEdit(id);
    _itemQuery.clear();
    setState(() => _page = _OrderPage.editor);
  }

  Future<void> _openPosOrder([QuotationDetail? detail]) async {
    final saved = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => PosQuotationPage(detail: detail, orderMode: true),
      ),
    );
    if (!mounted) return;
    await _live.open(_session, () {
      if (mounted) setState(() {});
    });
    if (!mounted || saved == null || saved.isEmpty) return;
    _toast(saved);
  }

  Future<void> _toggleScan() async {
    if (_capturing) {
      _tray.cancel();
      setState(_stopScan);
      return;
    }
    if (!RfidService.instance.isSupported) {
      _toast(tr('RFID scanner is not available on this device'));
      return;
    }
    setState(() => _capturing = true);
    await ReaderPower.apply(ReaderPower.order);
    final read = await _tray.collect(fast: true);
    if (!mounted) return;
    setState(_stopScan);
    if (read.error != null || read.codes.isEmpty) {
      _toast(read.error ?? tr('No tag found'));
      return;
    }
    final matches = await Injection.quotations.stockForTags(
      AppSession.clientCode,
      read.codes,
      tags: read.tags,
    );
    if (!mounted) return;
    var added = 0;
    for (final item in matches) {
      if (_session.addPiece(pieceFromStock(item))) added++;
    }
    setState(() {});
    if (added == 0) {
      _toast(matches.isEmpty ? tr('Tags scanned but items were not found in stock.') : tr('Already on this order'));
    } else {
      _toast('$added ${added == 1 ? tr('item') : tr('items')} ${tr('added')}');
    }
  }

  Future<void> _downloadCsv() async {
    final rows = <List<String>>[
      [
        tr(AppStrings.orderWord),
        tr(AppStrings.customerLabel),
        tr(AppStrings.orderDate),
        tr(AppStrings.deliveryDate),
        tr(AppStrings.itemCode),
        'Gross g',
        'Net g',
      ],
    ];
    for (final order in _session.visible) {
      for (final item in order.items) {
        rows.add([
          order.id ?? '',
          order.customer,
          order.details.orderDate,
          order.details.deliveryDate,
          item.id,
          item.grossMg == null ? '' : (item.grossMg! / 1000).toStringAsFixed(3),
          item.netMg == null ? '' : (item.netMg! / 1000).toStringAsFixed(3),
        ]);
      }
    }
    final csv = rows.map((row) => row.map(_csv).join(',')).join('\r\n');
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/SPARKLE_Demo_Orders.csv');
      await file.writeAsString('\uFEFF$csv');
      if (mounted) _toast(tr(AppStrings.demoOrderCsv));
    } catch (_) {
      if (mounted) _toast(tr(AppStrings.cacheError));
    }
  }

  String _csv(String value) {
    final safe = RegExp(r'^[=+\-@]').hasMatch(value) ? "'$value" : value;
    return '"${safe.replaceAll('"', '""')}"';
  }

  @override
  Widget build(BuildContext context) {
    final dirty = _page == _OrderPage.editor && (_draft?.dirty ?? false);
    return OrderQuotationScope(
      child: PopScope(
      canPop: _page == _OrderPage.list && !dirty,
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
                _header(),
                Expanded(child: _page == _OrderPage.list ? _list() : _editor()),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _header() {
    final editing = _page == _OrderPage.editor;
    final title = editing
        ? (_draft?.id == null ? tr(AppStrings.newOrder) : tr(AppStrings.editOrder))
        : tr(AppStrings.orders);
    final subtitle = editing
        ? (_draft?.id ?? tr(AppStrings.customerPath))
        : tr(AppStrings.customerOrders);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _headLine)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Row(
          children: [
            IconButton(
              onPressed: AppHaptics.press(_back),
              tooltip: tr(AppStrings.home),
              icon: const Icon(Icons.arrow_back, size: 21, color: _ink),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: _text(size: 21, weight: FontWeight.w600, letterSpacing: -0.7),
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: _text(size: 10, color: const Color(0xFF787166))),
                ],
              ),
            ),
            if (!editing)
              IconButton(
                tooltip: tr('List fields'),
                onPressed: AppHaptics.press(_chooseOrderFields),
                icon: const Icon(Icons.tune, size: 20, color: _ink),
              ),
            const LanguageButton(),
            IconButton(
              tooltip: tr(AppStrings.moreActions),
              onPressed: AppHaptics.press(editing ? _editorMenu : _tools),
              icon: const Icon(Icons.more_horiz, size: 21, color: _ink),
            ),
            if (editing && !Injection.settings.enablePos) ...[
              const ModulePowerButton(powerKey: ReaderPower.order),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }

  bool get _waitingForOrders {
    if (!_loadingList) return false;
    final rows = _session.orders;
    if (rows.isEmpty) return true;
    return rows.every((order) => (order.id ?? '').startsWith('DEMO-'));
  }

  Widget _list() {
    final waiting = _waitingForOrders;
    final rows = waiting ? const <DemoOrder>[] : _session.visible;
    final names = rows.map((order) => order.customer).toSet().toList();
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
                          tr(AppStrings.orders).toUpperCase(),
                          style: _text(size: 10, weight: FontWeight.w600, color: const Color(0xFF80745B), letterSpacing: 0.5),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _search(_orderQuery, tr(AppStrings.searchOrders)),
                      const SizedBox(height: 12),
                      if (waiting)
                        const SkeletonList(count: 4, shrinkWrap: true, padding: EdgeInsets.zero)
                      else if (_session.view == 'sku')
                        _empty(tr(AppStrings.skuSummary), tr(AppStrings.skuSummaryBody))
                      else if (rows.isEmpty)
                        _empty(tr(AppStrings.noOrdersFound), tr(AppStrings.tryAnotherOrder))
                      else if (_session.view != 'customer')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${rows.length} ${tr(AppStrings.ordersInDemo)}',
                              style: _text(size: 11, color: const Color(0xFF8D7C5A)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (_session.view == 'customer' && rows.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _customerCard(names[index], rows),
                      childCount: names.length,
                    ),
                  ),
                )
              else if (_session.view != 'sku' && rows.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _orderCard(rows[index]),
                      childCount: rows.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
        _footer(
          label: tr(AppStrings.newOrder),
          icon: Icons.add,
          onPressed: _openNew,
          note: tr(AppStrings.newOrderNote),
        ),
      ],
    );
  }

  Widget _customerCard(String name, List<DemoOrder> rows) {
    final group = rows.where((order) => order.customer == name).toList();
    final pieces = group.expand((order) => order.items).toList();
    final totals = OrderDemoSession.totals(pieces);
    return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2DCCF)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: _text(size: 14, weight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text(
                    '${group.length} orders · ${totals.count} ${totals.count == 1 ? tr(AppStrings.piece) : tr(AppStrings.pieces)}\nGross ${OrderDemoSession.grams(totals.gross)} g',
                    style: _text(size: 11, color: const Color(0xFF796E59), height: 1.6),
                  ),
                ],
              ),
            );
  }

  Widget _orderCard(DemoOrder order) {
    final totals = OrderDemoSession.totals(order.items);
    final extras = selectedListFields(
      columns: _orderColumns,
      selected: _fieldKeys,
      values: order.fields,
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
                child: ItemThumb(name: _orderLeadName(order), image: _orderLeadImage(order)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: AppHaptics.press(() => _openEdit(order.id!)),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(order.customer, style: _text(size: 15, weight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(
                          '${order.id} · ${OrderDemoSession.formatDate(order.details.orderDate)}\n${order.details.branch}',
                          style: _text(size: 10, color: const Color(0xFF7B7467), height: 1.7),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: tr(AppStrings.orderActions),
                onPressed: AppHaptics.press(() => _actions(order.id!)),
                icon: const Icon(Icons.more_horiz, size: 18),
              ),
            ],
          ),
          const Divider(height: 16, color: Color(0xFFEEE9DF)),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${totals.count} ${totals.count == 1 ? tr(AppStrings.piece) : tr(AppStrings.pieces)}'
                  ' · ${tr(AppStrings.grossShort)} ${OrderDemoSession.grams(totals.gross)} g'
                  '${totals.net == null ? '' : ' · ${tr(AppStrings.netWeight)} ${OrderDemoSession.grams(totals.net)} g'}',
                  style: _text(size: 11, color: const Color(0xFF685F4E)),
                ),
              ),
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

  String _orderLeadName(DemoOrder order) {
    for (final item in order.items) {
      final name = item.name.trim();
      if (name.isNotEmpty && name.toLowerCase() != 'item') return name;
    }
    return order.customer.trim();
  }

  String _orderLeadImage(DemoOrder order) {
    for (final item in order.items) {
      final image = namedImage(item.extras);
      if (image.isNotEmpty) return image;
    }
    final codes = <String>[
      for (final item in order.items) ...[item.id, item.rfid],
      ...stockLookupCodes([
        for (final item in order.items) item.extras,
        order.fields,
      ]),
    ];
    return preferImage(
      preferImage(order.image, namedImage(order.fields)),
      Injection.quotations.labeledStockImage(AppSession.clientCode, codes),
    );
  }

  Widget _editor() {
    final draft = _draft;
    if (draft == null) return const SizedBox.shrink();
    final totals = OrderDemoSession.totals(draft.items);
    final suggestions = _itemQuery.text.trim().isEmpty
        ? const <OrderPiece>[]
        : _session.catalog.where((piece) {
            final haystack = '${piece.id} ${piece.name} ${piece.rfid}'.toLowerCase();
            return haystack.contains(_itemQuery.text.trim().toLowerCase());
          }).take(40).toList();
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _capturing
                          ? tr(AppStrings.capturingPieces)
                          : draft.dirty
                          ? tr(AppStrings.unsavedChanges)
                          : tr(AppStrings.buildTheOrder),
                      style: _text(size: 10, weight: FontWeight.w600, color: const Color(0xFF80745B), letterSpacing: 0.5),
                    ),
                  ),
                  _tag(tr(AppStrings.demoData)),
                ],
              ),
              const SizedBox(height: 12),
              Material(
                color: const Color(0xFFF8F2E6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                  side: const BorderSide(color: Color(0xFFDFD3B8)),
                ),
                child: InkWell(
                  onTap: AppHaptics.press(_customers),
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
                              Text(tr(AppStrings.customerLabel), style: _text(size: 9, color: const Color(0xFF80704F))),
                              Text(
                                draft.customer.isEmpty ? tr(AppStrings.chooseCustomer) : draft.customer,
                                style: _text(size: 14, weight: FontWeight.w600),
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
              const SizedBox(height: 10),
              InkWell(
                onTap: AppHaptics.press(_details),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              draft.details.branch.isEmpty ? tr(AppStrings.chooseBranch) : draft.details.branch,
                              style: _text(size: 14, weight: FontWeight.w600),
                            ),
                            Text(
                              '${tr(AppStrings.deliveryWord)} ${OrderDemoSession.formatDate(draft.details.deliveryDate)}',
                              style: _text(size: 11, color: _muted),
                            ),
                          ],
                        ),
                      ),
                      Text(tr(AppStrings.orderDetails), style: _text(size: 12, color: _gold)),
                      const Icon(Icons.tune, size: 16, color: _gold),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(child: _search(_itemQuery, tr(AppStrings.rfidOrItem))),
                  const SizedBox(width: 8),
                  Material(
                    color: const Color(0xFFEEE6D5),
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                      onTap: AppHaptics.press(_pick),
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
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final piece in suggestions) _pickTile(piece),
              ],
              if (_capturing) ...[
                const SizedBox(height: 10),
                Text(tr(AppStrings.readingOrderTags), style: _text(size: 12, weight: FontWeight.w600, color: const Color(0xFF8A682B))),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(tr(AppStrings.piecesInOrder), style: _text(size: 12, weight: FontWeight.w700, letterSpacing: 0.4)),
                  const Spacer(),
                  Text(
                    '${totals.count} ${totals.count == 1 ? tr(AppStrings.piece) : tr(AppStrings.pieces)}',
                    style: _text(size: 12, color: _muted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (draft.items.isEmpty)
                _empty(tr(AppStrings.addTheJewellery), tr(AppStrings.orderScanOrSelect))
              else
                for (final piece in draft.items) _pieceCard(piece),
              TextButton.icon(
                onPressed: AppHaptics.press(_pick),
                icon: const Icon(Icons.add, size: 16),
                label: Text(tr(AppStrings.addAnotherPiece)),
              ),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0EBE0),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE3D9C4)),
                ),
                child: Column(
                  children: [
                    _totalLine(tr(AppStrings.netWeight), totals.net),
                    _totalLine(tr(AppStrings.fwWeight), totals.fw),
                    _totalLine(tr(AppStrings.orderAmount), null, pending: true),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(tr(AppStrings.tapPiece), style: _text(size: 12, color: _muted)),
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
                  Text('${totals.count}', style: _text(size: 14, weight: FontWeight.w700)),
                  Text(' ${tr(AppStrings.pieces)}', style: _text(size: 13, color: _muted)),
                  const Spacer(),
                  Text(
                    '${tr(AppStrings.grossShort)} ${OrderDemoSession.grams(totals.gross)} g',
                    style: _text(size: 13),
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
                      onPressed: AppHaptics.press(_toggleScan),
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
                          Icon(_capturing ? Icons.pause : Icons.document_scanner_outlined, size: 18),
                          Text(
                            _capturing ? tr(AppStrings.pause) : tr(AppStrings.scan),
                            style: _text(size: 9, weight: FontWeight.w600, color: _gold),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: AppHaptics.press(draft.items.isEmpty ? null : _review),
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      label: Text(tr(AppStrings.reviewOrder)),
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
              Text(tr(AppStrings.scanningAdds), textAlign: TextAlign.center, style: _text(size: 9, color: _note)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pieceCard(OrderPiece piece) {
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
              onTap: AppHaptics.press(() => _pieceDetails(piece)),
              child: Row(
                children: [
                  _thumb(piece.name),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(piece.name, style: _text(size: 13, weight: FontWeight.w600)),
                        Text(
                          '${piece.id} · ${tr(AppStrings.grossShort)} ${OrderDemoSession.grams(piece.grossMg)} g\n${tr(AppStrings.netWeight)} ${OrderDemoSession.grams(piece.netMg)}${piece.netMg == null ? '' : ' g'} · F+W ${OrderDemoSession.grams(piece.fwMg)}${piece.fwMg == null ? '' : ' g'}',
                          style: _text(size: 10, color: const Color(0xFF7A705F), height: 1.6),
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
            onPressed: AppHaptics.press(() => _confirmRemove(piece.id)),
            icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFA27361)),
          ),
        ],
      ),
    );
  }

  Widget _pickTile(OrderPiece piece) {
    final added = _draft?.items.any((item) => item.id == piece.id) ?? false;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: !added,
      leading: _thumb(piece.name),
      title: Text('${piece.id} · ${piece.name}', style: _text(size: 13, weight: FontWeight.w600)),
      subtitle: Text(
        '${tr(AppStrings.grossShort)} ${OrderDemoSession.grams(piece.grossMg)} g${added ? ' · ${tr(AppStrings.alreadyAdded)}' : ''}',
        style: _text(size: 11, color: _muted),
      ),
      trailing: Icon(added ? Icons.check : Icons.add, color: _gold),
      onTap: AppHaptics.press(() {
        final ok = _session.addItem(piece.id);
        _itemQuery.clear();
        setState(() {});
        _toast(ok ? '${piece.id} added.' : tr(AppStrings.alreadyInOrder));
      }),
    );
  }

  void _review() {
    final draft = _draft;
    if (draft == null) return;
    final errors = _session.orderErrors(draft);
    if (errors.isNotEmpty) {
      _toast(errors.join(' '));
      if (draft.customer.trim().isEmpty) _customers();
      return;
    }
    final totals = OrderDemoSession.totals(draft.items);
    var gst = draft.gst;
    _openSheet(tr(AppStrings.reviewOrder), StatefulBuilder(
      builder: (context, setSheet) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(tr(AppStrings.customerLabel), draft.customer),
            _row(tr(AppStrings.branch), draft.details.branch),
            _row(tr(AppStrings.deliveryWord), OrderDemoSession.formatDate(draft.details.deliveryDate)),
            _row(tr(AppStrings.pieces), '${totals.count}'),
            _row(
              tr(AppStrings.grossSlashNet),
              '${OrderDemoSession.grams(totals.gross)} / ${OrderDemoSession.grams(totals.net)} g',
            ),
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF2EDE2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                draft.items.map((item) => '${item.id} · ${item.name}').join('\n'),
                style: _text(size: 11, color: const Color(0xFF7B705B), height: 1.7),
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: gst,
              onChanged: (value) => setSheet(() => gst = value ?? false),
              title: Text(tr(AppStrings.gstLabel), style: _text(size: 12)),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            _row(tr(AppStrings.orderAmount), tr(AppStrings.pricingPending)),
            const SizedBox(height: 8),
            Text(tr(AppStrings.checkCustomer), style: _text(size: 11, color: const Color(0xFF75603B), height: 1.6)),
            const SizedBox(height: 12),
            _filled(tr(AppStrings.saveDemoOrder), () {
              draft.gst = gst;
              Navigator.pop(context);
              _commit(draft);
            }),
            const SizedBox(height: 8),
            Text(tr(AppStrings.demoSaveOnly), style: _text(size: 12, color: _note)),
          ],
        );
      },
    ));
  }

  void _savedSheet(String id) {
    _openSheet(tr(AppStrings.orderSavedDemo), Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0xFFE9F1E7), shape: BoxShape.circle),
          child: const Icon(Icons.check, color: Color(0xFF3B744E)),
        ),
        const SizedBox(height: 12),
        Text('$id ${tr(AppStrings.readyInList)}', style: _text(size: 13, height: 1.5)),
        const SizedBox(height: 8),
        Text(tr(AppStrings.noLiveErp), style: _text(size: 12, color: _muted, height: 1.5)),
        const SizedBox(height: 12),
        _filled(tr(AppStrings.backToOrders), () => Navigator.pop(context)),
      ],
    ));
  }

  void _customers() {
    final query = TextEditingController();
    _openSheet(
      tr(AppStrings.chooseCustomer),
      StatefulBuilder(
        builder: (context, setSheet) {
          final names = _session.customers
              .where((name) => name.toLowerCase().contains(query.text.toLowerCase()))
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _search(query, tr(AppStrings.customerName), onChanged: (_) => setSheet(() {})),
              if (names.isEmpty)
                Text(tr(AppStrings.noCustomerMatch), style: _text(size: 13, color: _muted))
              else
                for (final name in names)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person_outline, color: _gold),
                    title: Text(name, style: _text(size: 14, weight: FontWeight.w600)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: AppHaptics.press(() {
                      final draft = _draft;
                      final customer = _live.customerNamed(name);
                      if (draft != null) {
                        draft.customer = name;
                        draft.customerId = customer?.id ?? 0;
                        draft.dirty = true;
                      }
                      Navigator.pop(context);
                      setState(() {});
                    }),
                  ),
              TextButton.icon(
                onPressed: AppHaptics.press(() {
                  Navigator.pop(context);
                  _addCustomer();
                }),
                icon: const Icon(Icons.add),
                label: Text(tr(AppStrings.addCustomer)),
              ),
            ],
          );
        },
      ),
    ).whenComplete(query.dispose);
  }

  void _addCustomer() {
    final name = TextEditingController();
    final mobile = TextEditingController();
    String? error;
    var saving = false;
    _openSheet(
      tr(AppStrings.addCustomer),
      StatefulBuilder(
        builder: (context, setSheet) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: name,
                decoration: _input(tr(AppStrings.customerName)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: mobile,
                keyboardType: TextInputType.phone,
                decoration: _input('Mobile'),
              ),
              if (error != null) Text(error!, style: _text(size: 12, color: AppColors.error)),
              const SizedBox(height: 12),
              _filled(saving ? 'Saving' : tr(AppStrings.useCustomer), () async {
                final value = name.text.trim();
                if (value.isEmpty) {
                  setSheet(() => error = tr(AppStrings.enterCustomerName));
                  return;
                }
                if (mobile.text.trim().isEmpty) {
                  setSheet(() => error = 'Enter a mobile number');
                  return;
                }
                setSheet(() => saving = true);
                final result = await Injection.quotations.addCustomer(
                  clientCode: AppSession.clientCode,
                  name: value,
                  mobile: mobile.text.trim(),
                  email: '',
                  branchId: AppSession.branchId,
                );
                if (!context.mounted) return;
                if (result case Error(:final failure)) {
                  setSheet(() {
                    saving = false;
                    error = failure.message;
                  });
                  return;
                }
                final created = (result as Success<CustomerRecord>).data;
                _live.remember(created);
                if (!_session.customers.contains(created.name)) {
                  _session.customers.add(created.name);
                }
                final draft = _draft;
                if (draft != null) {
                  draft.customer = created.name;
                  draft.customerId = created.id;
                  draft.dirty = true;
                }
                Navigator.pop(context);
                setState(() {});
              }),
              const SizedBox(height: 8),
              Text(tr(AppStrings.addsNameDemo), style: _text(size: 12, color: _note)),
            ],
          );
        },
      ),
    ).whenComplete(() {
      name.dispose();
      mobile.dispose();
    });
  }

  Future<void> _commit(DemoOrder draft) async {
    final message = await _live.save(_session, draft);
    if (!mounted) return;
    if (message != null && !message.startsWith('Saved on this device')) {
      _toast(message);
      return;
    }
    _goList();
    if (message != null) {
      _toast(message);
      return;
    }
    _savedSheet(draft.id ?? '');
  }

  void _pick() {
    final query = TextEditingController();
    _openSheet(
      tr(AppStrings.addAPiece),
      StatefulBuilder(
        builder: (context, setSheet) {
          final items = _session.catalog.where((piece) {
            final haystack = '${piece.id} ${piece.name} ${piece.rfid}'.toLowerCase();
            return haystack.contains(query.text.trim().toLowerCase());
          });
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _search(query, tr(AppStrings.rfidOrItem), onChanged: (_) => setSheet(() {})),
              if (items.isEmpty)
                Text(tr(AppStrings.noMatchingItem), style: _text(size: 13, color: _muted))
              else
                for (final piece in items) _sheetPick(piece),
            ],
          );
        },
      ),
    ).whenComplete(query.dispose);
  }

  Widget _sheetPick(OrderPiece piece) {
    final added = _draft?.items.any((item) => item.id == piece.id) ?? false;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: !added,
      title: Text('${piece.id} · ${piece.name}', style: _text(size: 14, weight: FontWeight.w600)),
      subtitle: Text(
        '${tr(AppStrings.grossShort)} ${OrderDemoSession.grams(piece.grossMg)} g${added ? ' · ${tr(AppStrings.alreadyAdded)}' : ''}',
        style: _text(size: 12, color: _muted),
      ),
      trailing: Icon(added ? Icons.check : Icons.add, color: _gold),
      onTap: AppHaptics.press(added
          ? null
          : () {
              final ok = _session.addItem(piece.id);
              Navigator.pop(context);
              setState(() {});
              _toast(ok ? '${piece.id} added.' : tr(AppStrings.alreadyInOrder));
            }),
    );
  }

  void _confirmRemove(String id) {
    _removeId = id;
    _openSheet(tr(AppStrings.removeThisPiece), Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Remove $id from this order? ${tr(AppStrings.stockUnchanged)}',
          style: _text(size: 13, color: _muted, height: 1.5),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: OutlinedButton(onPressed: AppHaptics.press(() => Navigator.pop(context)), child: Text(tr(AppStrings.keep)))),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: AppHaptics.press(() {
                  _session.removeItem(_removeId ?? id);
                  Navigator.pop(context);
                  setState(() {});
                }),
                style: FilledButton.styleFrom(backgroundColor: _ink),
                child: Text(tr(AppStrings.removePiece)),
              ),
            ),
          ],
        ),
      ],
    ));
  }

  void _details() {
    final details = _draft?.details;
    if (details == null) return;
    final fields = <String, TextEditingController>{
      'orderDate': TextEditingController(text: details.orderDate),
      'deliveryDate': TextEditingController(text: details.deliveryDate),
      'exhibition': TextEditingController(text: details.exhibition),
      'remark': TextEditingController(text: details.remark),
      'purity': TextEditingController(text: details.purity),
      'size': TextEditingController(text: details.size),
      'length': TextEditingController(text: details.length),
      'colour': TextEditingController(text: details.colour),
      'screw': TextEditingController(text: details.screw),
      'polish': TextEditingController(text: details.polish),
      'fine': TextEditingController(text: details.fine),
      'wastage': TextEditingController(text: details.wastage),
    };
    String? error;
    _openSheet(
      tr(AppStrings.orderDetails),
      StatefulBuilder(
        builder: (context, setSheet) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InputDecorator(
                decoration: _input(tr(AppStrings.branch)),
                child: Text(details.branch, style: _text(size: 14)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: fields['orderDate'], decoration: _input(tr(AppStrings.orderDate)))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: fields['deliveryDate'], decoration: _input(tr(AppStrings.deliveryDate)))),
                ],
              ),
              _group(tr(AppStrings.eventNotes), [
                TextField(controller: fields['exhibition'], decoration: _input(tr(AppStrings.exhibitionField))),
                const SizedBox(height: 8),
                TextField(controller: fields['remark'], decoration: _input(tr(AppStrings.remark))),
              ]),
              _group(tr(AppStrings.jewellerySpecs), [
                TextField(controller: fields['purity'], decoration: _input(tr(AppStrings.purity))),
                const SizedBox(height: 8),
                TextField(controller: fields['size'], decoration: _input(tr(AppStrings.size))),
                const SizedBox(height: 8),
                TextField(controller: fields['length'], decoration: _input(tr(AppStrings.lengthField))),
                const SizedBox(height: 8),
                TextField(controller: fields['colour'], decoration: _input(tr(AppStrings.colourType))),
                const SizedBox(height: 8),
                TextField(controller: fields['screw'], decoration: _input(tr(AppStrings.screwType))),
                const SizedBox(height: 8),
                TextField(controller: fields['polish'], decoration: _input(tr(AppStrings.polishType))),
              ]),
              _group(tr(AppStrings.fineWastage), [
                TextField(controller: fields['fine'], decoration: _input(tr(AppStrings.finePercent)), keyboardType: TextInputType.number),
                const SizedBox(height: 8),
                TextField(controller: fields['wastage'], decoration: _input(tr(AppStrings.wastagePercent)), keyboardType: TextInputType.number),
              ]),
              if (error != null) Text(error!, style: _text(size: 12, color: AppColors.error)),
              const SizedBox(height: 12),
              _filled(tr(AppStrings.applyDetails), () {
                final next = details.copy()
                  ..orderDate = fields['orderDate']!.text.trim()
                  ..deliveryDate = fields['deliveryDate']!.text.trim()
                  ..exhibition = fields['exhibition']!.text.trim()
                  ..remark = fields['remark']!.text.trim()
                  ..purity = fields['purity']!.text.trim()
                  ..size = fields['size']!.text.trim()
                  ..length = fields['length']!.text.trim()
                  ..colour = fields['colour']!.text.trim()
                  ..screw = fields['screw']!.text.trim()
                  ..polish = fields['polish']!.text.trim()
                  ..fine = fields['fine']!.text.trim()
                  ..wastage = fields['wastage']!.text.trim();
                final errors = _session.detailErrors(next);
                if (errors.isNotEmpty) {
                  setSheet(() => error = errors.join(' '));
                  return;
                }
                _draft?.details = next;
                _draft?.dirty = true;
                FocusManager.instance.primaryFocus?.unfocus();
                Navigator.pop(context);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() {});
                });
              }),
              const SizedBox(height: 8),
              Text(tr(AppStrings.appliesToOrder), style: _text(size: 12, color: _note)),
            ],
          );
        },
      ),
    ).whenComplete(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final controller in fields.values) {
          controller.dispose();
        }
      });
    });
  }

  void _pieceDetails(OrderPiece piece) {
    String textOf(int? milligrams) => milligrams == null ? '' : (milligrams / 1000).toStringAsFixed(3);
    String stored(List<String> keys, int? milligrams) {
      if (milligrams != null) return textOf(milligrams);
      final value = orderExtraNumber(piece.extras, keys);
      return value > 0 ? value.toStringAsFixed(3) : '';
    }

    String extraText(List<String> keys, [String fallback = '']) {
      for (final key in keys) {
        final value = (piece.extras[key] ?? '').trim();
        if (value.isNotEmpty && value.toLowerCase() != 'null') return value;
      }
      return fallback;
    }

    final branch = TextEditingController(text: piece.branch ?? _draft?.details.branch ?? '');
    final category = TextEditingController(text: extraText(const ['categoryname', 'category']));
    final product = TextEditingController(text: extraText(const ['productname', 'name'], piece.name));
    final design = TextEditingController(text: extraText(const ['designname', 'design']));
    final purity = TextEditingController(text: extraText(const ['purity', 'purityname'], _draft?.details.purity ?? ''));
    final pcs = TextEditingController(text: extraText(const ['pieces', 'pcs', 'quantity'], '1'));
    final stoneWt = TextEditingController(text: extraText(const ['stonewt', 'stoneweight', 'totalstoneweight']));
    final diamondWt = TextEditingController(text: extraText(const ['diamondwt', 'diamondweight', 'totaldiamondweight']));
    final wastage = TextEditingController(text: extraText(const ['wastage', 'makingpercent', 'makingpercentage'], _draft?.details.wastage ?? ''));
    final rate = TextEditingController(text: extraText(const ['rate', 'ratepergram', 'metalrate', 'goldrate', 'todaysrate']));
    final mrp = TextEditingController(text: extraText(const ['mrp']));
    final metalAmt = TextEditingController(text: extraText(const ['metalamt', 'metalamount']));
    final making = TextEditingController(text: extraText(const ['makingamt', 'makingamount', 'totalmakingamount']));
    final amount = TextEditingController(text: extraText(const ['itemamt', 'itemamount', 'totalitemamount', 'amount']));
    final tax = TextEditingController(text: extraText(const ['taxamt', 'gstamt', 'taxamount']));
    final withTax = TextEditingController(text: extraText(const ['totalwithtax', 'totalitemamountwithtax']));
    final weights = {
      'total': TextEditingController(text: stored(const ['totalwt', 'totalweight'], piece.totalMg)),
      'packing': TextEditingController(text: stored(const ['packingwt', 'packingweight'], piece.packingMg)),
      'gross': TextEditingController(text: textOf(piece.grossMg)),
      'net': TextEditingController(text: textOf(piece.netMg)),
      'fw': TextEditingController(text: textOf(piece.fwMg)),
    };
    final grossFocus = FocusNode();
    final finePercent = orderExtraNumber(piece.extras, const ['fineper', 'finepercentage']);
    var closed = false;
    var writing = false;
    var queued = false;
    var lockGross = false;
    var lockNet = false;
    var keepMaking = false;
    var keepAmount = false;
    var keepMetal = false;
    var keepFw = false;
    var purityChanged = false;
    var purityRates = <String, double>{};
    String? error;
    unawaited(Injection.orders.dailyRates(AppSession.clientCode).then((rates) {
      if (!closed) purityRates = rates;
    }));

    void writeWeight(String key, double value) {
      final text = value.toStringAsFixed(3);
      final controller = weights[key]!;
      if (controller.text == text) return;
      writing = true;
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      writing = false;
    }

    void recalc({required bool keepGross}) {
      if (writing || closed) return;
      double read(String key) => double.tryParse(weights[key]!.text.trim()) ?? 0;
      final stone = double.tryParse(stoneWt.text.trim()) ?? 0;
      final diamond = double.tryParse(diamondWt.text.trim()) ?? 0;
      final wastagePercent = double.tryParse(wastage.text.trim()) ?? 0;
      final next = orderWeightEdit(
        total: read('total'),
        packing: read('packing'),
        gross: read('gross'),
        stone: stone,
        diamond: diamond,
        finePercent: finePercent,
        wastagePercent: wastagePercent,
        lockGross: keepGross,
      );
      if (!keepGross) writeWeight('gross', next.gross);
      final typedNet = double.tryParse(weights['net']!.text.trim());
      final net = lockNet && typedNet != null ? typedNet : next.net;
      if (!lockNet) writeWeight('net', next.net);
      final typedFw = double.tryParse(weights['fw']!.text.trim());
      final fine = keepFw && typedFw != null ? typedFw : net * (finePercent + wastagePercent) / 100;
      if (!keepFw) writeWeight('fw', fine);
      final extras = Map<String, String>.from(piece.extras);
      extras['grosswt'] = next.gross.toStringAsFixed(3);
      extras['netwt'] = net.toStringAsFixed(3);
      extras['stonewt'] = stone.toStringAsFixed(3);
      extras['diamondwt'] = diamond.toStringAsFixed(3);
      extras['wastage'] = wastage.text.trim();
      extras['makingpercent'] = wastage.text.trim();
      extras['purity'] = purity.text.trim();
      extras['finepluswt'] = fine.toStringAsFixed(3);
      extras['rate'] = rate.text.trim();
      extras['ratepergram'] = extras['rate']!;
      extras['mrp'] = mrp.text.trim();
      if (purityChanged) {
        final purityRate = purityRates[purity.text.trim().toLowerCase()] ?? 0;
        if (purityRate > 0) {
          final rateText = purityRate.toStringAsFixed(2);
          extras['rate'] = rateText;
          extras['ratepergram'] = rateText;
          extras['todaysrate'] = rateText;
          writing = true;
          rate.text = rateText;
          writing = false;
        }
      }
      final priced = priceOrderEdit(
        StockItem(
          itemCode: piece.id,
          name: product.text.trim().isEmpty ? piece.name : product.text.trim(),
          rfid: piece.rfid,
          gross: next.gross.toStringAsFixed(3),
          net: net.toStringAsFixed(3),
          extras: extras,
        ),
        lockGross: keepGross,
      );
      final makingValue = keepMaking
          ? (double.tryParse(making.text.trim()) ?? 0)
          : orderExtraNumber(priced.extras, const ['makingpergram']) +
              orderExtraNumber(priced.extras, const ['makingfixedamt', 'fixmaking']) +
              (net * wastagePercent / 100) +
              orderExtraNumber(priced.extras, const ['makingfixedwastage', 'fixwastage']);
      final typedRate = double.tryParse(rate.text.trim()) ?? 0;
      final metal = keepMetal
          ? (double.tryParse(metalAmt.text.trim()) ?? 0)
          : (typedRate > 0 ? net * typedRate : orderExtraNumber(priced.extras, const ['metalamt', 'metalamount']));
      final stoneAmt = orderExtraNumber(priced.extras, const ['stoneamt', 'stoneamount']);
      final diamondAmt = orderExtraNumber(priced.extras, const ['diamondamt', 'diamondamount']);
      final hallmark = orderExtraNumber(priced.extras, const ['hallmarkamt', 'hallmarkamount']);
      final mrpValue = double.tryParse(mrp.text.trim()) ?? 0;
      var itemAmount = mrpValue > 0 ? mrpValue : metal + stoneAmt + diamondAmt + hallmark + makingValue;
      if (mrpValue <= 0 && keepAmount) {
        final typed = double.tryParse(amount.text.trim());
        if (typed != null && typed > 0) itemAmount = typed;
      }
      final gstOn = _draft?.gst ?? false;
      final taxValue = gstOn && mrpValue <= 0 ? itemAmount * 0.03 : 0.0;
      if (!keepMaking) {
        writing = true;
        making.text = makingValue.toStringAsFixed(2);
        writing = false;
      }
      if (!keepMetal) {
        writing = true;
        metalAmt.text = metal.toStringAsFixed(2);
        writing = false;
      }
      if (!keepAmount || mrpValue > 0) {
        writing = true;
        amount.text = itemAmount.toStringAsFixed(2);
        writing = false;
      }
      writing = true;
      tax.text = taxValue.toStringAsFixed(2);
      withTax.text = (itemAmount + taxValue).toStringAsFixed(2);
      writing = false;
    }

    void queueRecalc({required bool keepGross}) {
      lockGross = keepGross;
      if (queued) return;
      queued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        queued = false;
        if (closed) return;
        recalc(keepGross: lockGross);
      });
    }

    if (making.text.trim().isEmpty ||
        amount.text.trim().isEmpty ||
        metalAmt.text.trim().isEmpty ||
        tax.text.trim().isEmpty ||
        withTax.text.trim().isEmpty) {
      recalc(keepGross: true);
    }

    _openSheet(
      tr(AppStrings.pieceDetails),
      StatefulBuilder(
        builder: (context, setSheet) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _row(tr(AppStrings.itemCode), piece.id),
              TextField(controller: category, decoration: _input(tr('Category'))),
              const SizedBox(height: 8),
              TextField(controller: product, decoration: _input(tr(AppStrings.product))),
              const SizedBox(height: 8),
              TextField(controller: branch, decoration: _input(tr(AppStrings.branch))),
              const SizedBox(height: 8),
              TextField(controller: design, decoration: _input(tr('Design'))),
              const SizedBox(height: 8),
              TextField(
                controller: purity,
                decoration: _input(tr(AppStrings.purity)),
                onChanged: (_) {
                  purityChanged = true;
                  queueRecalc(keepGross: grossFocus.hasFocus);
                },
              ),
              const SizedBox(height: 8),
              TextField(controller: pcs, decoration: _input(tr('Pcs')), keyboardType: TextInputType.number),
              const SizedBox(height: 8),
              Text(tr(AppStrings.weightsAndPacking), style: _text(size: 13, weight: FontWeight.w600)),
              const SizedBox(height: 8),
              TextField(
                controller: weights['total'],
                decoration: _input(tr(AppStrings.totalWeightG)),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  lockNet = false;
                  keepFw = false;
                  queueRecalc(keepGross: grossFocus.hasFocus);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: weights['packing'],
                decoration: _input(tr(AppStrings.packingWeightG)),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  lockNet = false;
                  keepFw = false;
                  queueRecalc(keepGross: grossFocus.hasFocus);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: weights['gross'],
                focusNode: grossFocus,
                decoration: _input(tr(AppStrings.grossWeightG)),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  lockNet = false;
                  keepFw = false;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: stoneWt,
                decoration: _input(tr('Stone wt')),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  lockNet = false;
                  keepFw = false;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: diamondWt,
                decoration: _input(tr('Diamond Wt (ct)')),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  lockNet = false;
                  keepFw = false;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: weights['net'],
                decoration: _input(tr(AppStrings.netWeightG)),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  lockNet = true;
                  keepFw = false;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: wastage,
                decoration: _input(tr(AppStrings.wastagePercent)),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  keepFw = false;
                  queueRecalc(keepGross: grossFocus.hasFocus);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: weights['fw'],
                decoration: _input(tr('F+W weight (g)')),
                keyboardType: TextInputType.number,
                onChanged: (_) => keepFw = true,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: rate,
                decoration: _input(tr('Rate')),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  keepMetal = false;
                  keepAmount = false;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: mrp,
                decoration: _input(tr('MRP')),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  keepAmount = false;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: metalAmt,
                decoration: _input(tr('Metal Amt')),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  keepMetal = true;
                  keepAmount = false;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: making,
                decoration: _input(tr('Making Amt')),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  keepMaking = true;
                  keepAmount = false;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amount,
                decoration: _input(tr('Total Item Amt')),
                keyboardType: TextInputType.number,
                onChanged: (_) {
                  keepAmount = true;
                  queueRecalc(keepGross: true);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: tax,
                readOnly: true,
                decoration: _input(tr('Tax Amt')),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: withTax,
                readOnly: true,
                decoration: _input(tr('Total with Tax')),
              ),
              if (error != null) Text(error!, style: _text(size: 12, color: AppColors.error)),
              const SizedBox(height: 12),
              _filled(tr(AppStrings.applyToPiece), () {
                recalc(keepGross: lockGross || grossFocus.hasFocus);
                int? read(String key) {
                  final raw = weights[key]!.text.trim();
                  if (raw.isEmpty) return null;
                  final value = num.tryParse(raw);
                  if (value == null || value < 0) return -1;
                  return (value * 1000).round();
                }

                final parsed = {for (final key in weights.keys) key: read(key)};
                if (parsed.values.any((value) => value == -1)) {
                  setSheet(() => error = tr(AppStrings.weightsNonNegative));
                  return;
                }
                piece
                  ..totalMg = parsed['total']
                  ..packingMg = parsed['packing']
                  ..grossMg = parsed['gross']
                  ..netMg = parsed['net']
                  ..fwMg = parsed['fw']
                  ..branch = branch.text.trim();
                final extras = Map<String, String>.from(piece.extras);
                void put(String key, String? value) {
                  if (value == null || value.isEmpty) return;
                  extras[key] = value;
                }

                put('totalwt', weights['total']!.text.trim());
                put('packingwt', weights['packing']!.text.trim());
                put('grosswt', weights['gross']!.text.trim());
                put('netwt', weights['net']!.text.trim());
                put('finepluswt', weights['fw']!.text.trim());
                put('stonewt', stoneWt.text.trim());
                put('diamondwt', diamondWt.text.trim());
                put('categoryname', category.text.trim());
                put('productname', product.text.trim());
                put('designname', design.text.trim());
                put('purity', purity.text.trim());
                put('pieces', pcs.text.trim());
                put('wastage', wastage.text.trim());
                put('makingpercent', wastage.text.trim());
                put('rate', rate.text.trim());
                put('ratepergram', rate.text.trim());
                extras['mrp'] = mrp.text.trim();
                put('metalamt', metalAmt.text.trim());
                put('metalamount', metalAmt.text.trim());
                put('makingamt', making.text.trim());
                put('makingamount', making.text.trim());
                put('itemamt', amount.text.trim());
                put('totalitemamount', amount.text.trim());
                put('taxamt', tax.text.trim());
                put('gstamt', tax.text.trim());
                put('totalwithtax', withTax.text.trim());
                put('totalitemamountwithtax', withTax.text.trim());
                if (purityChanged) {
                  final purityRate = purityRates[purity.text.trim().toLowerCase()] ?? 0;
                  if (purityRate > 0 && rate.text.trim().isEmpty) {
                    final rateText = purityRate.toStringAsFixed(2);
                    extras['rate'] = rateText;
                    extras['ratepergram'] = rateText;
                    extras['todaysrate'] = rateText;
                  }
                }
                final nextName = product.text.trim().isEmpty ? piece.name : product.text.trim();
                final items = _draft?.items;
                final pieceIndex = items?.indexWhere((current) => current.id == piece.id) ?? -1;
                if (pieceIndex >= 0 && items != null) {
                  items[pieceIndex] = OrderPiece(
                    id: piece.id,
                    name: nextName,
                    rfid: piece.rfid,
                    grossMg: piece.grossMg,
                    netMg: piece.netMg,
                    fwMg: piece.fwMg,
                    totalMg: piece.totalMg,
                    packingMg: piece.packingMg,
                    branch: piece.branch,
                    extras: extras,
                  );
                }
                _draft?.dirty = true;
                FocusManager.instance.primaryFocus?.unfocus();
                Navigator.pop(context);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() {});
                });
              }),
              const SizedBox(height: 8),
              Text(tr(AppStrings.missingWeights), style: _text(size: 12, color: _note)),
            ],
          );
        },
      ),
    ).whenComplete(() {
      closed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        branch.dispose();
        category.dispose();
        product.dispose();
        design.dispose();
        purity.dispose();
        pcs.dispose();
        stoneWt.dispose();
        diamondWt.dispose();
        wastage.dispose();
        rate.dispose();
        mrp.dispose();
        metalAmt.dispose();
        making.dispose();
        amount.dispose();
        tax.dispose();
        withTax.dispose();
        grossFocus.dispose();
        for (final controller in weights.values) {
          controller.dispose();
        }
      });
    });
  }

  void _views() {
    _openSheet(tr(AppStrings.viewOrders), Column(
      children: [
        _menu(tr(AppStrings.allOrders), () => _setView('orders')),
        _menu(tr(AppStrings.skuSummary), () => _setView('sku')),
        _menu(tr(AppStrings.customerSummary), () => _setView('customer')),
      ],
    ));
  }

  void _setView(String view) {
    _session.view = view;
    Navigator.pop(context);
    setState(() {});
  }

  void _filters() {
    var field = _session.dateField;
    final from = TextEditingController(text: _session.from);
    final to = TextEditingController(text: _session.to);
    String? error;
    _openSheet(
      tr(AppStrings.filterOrders),
      StatefulBuilder(
        builder: (context, setSheet) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: field,
                decoration: _input(tr(AppStrings.dateField)),
                items: [
                  DropdownMenuItem(value: 'orderDate', child: Text(tr(AppStrings.orderDate))),
                  DropdownMenuItem(value: 'deliveryDate', child: Text(tr(AppStrings.deliveryDate))),
                ],
                onChanged: (value) => setSheet(() => field = value ?? field),
              ),
              const SizedBox(height: 8),
              TextField(controller: from, decoration: _input(tr(AppStrings.fromDate))),
              const SizedBox(height: 8),
              TextField(controller: to, decoration: _input(tr(AppStrings.toDate))),
              const SizedBox(height: 8),
              Text(tr(AppStrings.allStatuses), style: _text(size: 14, weight: FontWeight.w600)),
              Text(tr(AppStrings.noStatusValues), style: _text(size: 12, color: _note)),
              if (error != null) Text(error!, style: _text(size: 12, color: AppColors.error)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: AppHaptics.press(() {
                        _session
                          ..dateField = 'orderDate'
                          ..from = ''
                          ..to = '';
                        Navigator.pop(context);
                        setState(() {});
                      }),
                      child: Text(tr(AppStrings.reset)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: AppHaptics.press(() {
                        final start = from.text.trim();
                        final end = to.text.trim();
                        if (start.isNotEmpty && end.isNotEmpty && start.compareTo(end) > 0) {
                          setSheet(() => error = tr(AppStrings.endDateAfter));
                          return;
                        }
                        _session
                          ..dateField = field
                          ..from = start
                          ..to = end;
                        Navigator.pop(context);
                        setState(() {});
                      }),
                      style: FilledButton.styleFrom(backgroundColor: _ink),
                      child: Text(tr(AppStrings.applyFilters)),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      from.dispose();
      to.dispose();
    });
  }

  void _actions(String id) {
    _openSheet(tr(AppStrings.orderActions), Column(
      children: [
        _menu(tr(AppStrings.editOrder), () {
          Navigator.pop(context);
          _openEdit(id);
        }),
        _menu(tr(AppStrings.printPreview), () {
          Navigator.pop(context);
          _print(id);
        }),
        _menu(tr(AppStrings.deleteOrder), () {
          Navigator.pop(context);
          _delete(id);
        }),
      ],
    ));
  }

  Future<void> _print(String id) async {
    final order = _session.orders.cast<DemoOrder?>().firstWhere(
      (item) => item?.id == id,
      orElse: () => null,
    );
    if (order == null || !mounted) return;
    await _printOrder(order);
  }

  Future<void> _printOrder(DemoOrder order) async {
    final choice = await askPrintChoice(context, title: tr('Print order'));
    if (choice == null || !mounted) return;
    final payload = _pdfOrder(order);
    try {
      if (choice == 'pdf') {
        await printOrderPdf(payload);
        return;
      }
      final company = await Injection.quotations.companyProfile(AppSession.clientCode);
      if (!mounted) return;
      final profile = company is Success<({String name, String address, String gst})>
          ? company.data
          : (name: '', address: '', gst: '');
      await printOrderOnPos(
        payload,
        companyName: profile.name,
        companyAddress: profile.address,
        gstNumber: profile.gst,
      );
      if (!mounted) return;
      _toast(tr('Order sent to the POS printer'));
    } catch (error) {
      if (!mounted) return;
      _toast('$error'.replaceFirst('Exception: ', ''));
    }
  }

  Map<String, dynamic> _pdfOrder(DemoOrder order) {
    if (order.serverId > 0) {
      final loaded = Injection.orders.detailFor(order.serverId);
      if (loaded != null && loaded.source.isNotEmpty) {
        final source = Map<String, dynamic>.from(loaded.source);
        if ('${source['OrderNo'] ?? ''}'.trim().isEmpty) source['OrderNo'] = order.id ?? '';
        if ('${source['CustomerName'] ?? ''}'.trim().isEmpty) source['CustomerName'] = order.customer;
        final customer = _live.customerNamed(order.customer);
        if (customer != null) {
          if ('${source['Mobile'] ?? ''}'.trim().isEmpty) source['Mobile'] = customer.mobile;
          if ('${source['Email'] ?? ''}'.trim().isEmpty) source['Email'] = customer.email;
        }
        return source;
      }
    }
    final customer = _live.customerNamed(order.customer);
    return {
      'OrderNo': order.id ?? '',
      'CustomerName': order.customer,
      'Mobile': customer?.mobile ?? '',
      'Email': customer?.email ?? '',
      'OrderDate': order.details.orderDate,
      'Remark': order.details.remark,
      'CustomOrderItem': [
        for (final item in order.items)
          {
            'ItemCode': item.id,
            'ProductName': item.name,
            'RFIDCode': item.rfid,
            'GrossWt': _grams(item.grossMg),
            'NetWt': _grams(item.netMg),
            'DesignName': item.extras['designname'] ?? order.details.colour,
            'Quantity': item.extras['quantity'] ?? '1',
            'StoneWt': item.extras['stonewt'],
            'DiamondWt': item.extras['diamondwt'],
            'HallmarkAmount': item.extras['hallmarkamount'],
            'Size': item.extras['size'] ?? order.details.size,
            'Remark': item.extras['remark'] ?? order.details.remark,
            'Image': item.extras['image'] ?? item.extras['images'],
          },
      ],
    };
  }

  String _grams(int? milligrams) {
    if (milligrams == null) return '';
    return (milligrams / 1000).toStringAsFixed(3);
  }

  void _delete(String id) {
    _openSheet(tr(AppStrings.deleteDemoOrder), Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Remove $id ${tr(AppStrings.removeFromDemoList)}',
          style: _text(size: 13, color: _muted, height: 1.5),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: OutlinedButton(onPressed: AppHaptics.press(() => Navigator.pop(context)), child: Text(tr(AppStrings.keep)))),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: AppHaptics.press(() async {
                  final message = await _live.remove(_session, id);
                  if (!mounted) return;
                  Navigator.pop(context);
                  setState(() {});
                  if (message != null) _toast(message);
                }),
                style: FilledButton.styleFrom(backgroundColor: _ink),
                child: Text(tr(AppStrings.deleteDemoOrderAction)),
              ),
            ),
          ],
        ),
      ],
    ));
  }

  void _tools() {
    _openSheet(tr(AppStrings.orderTools), Column(
      children: [
        _menu(tr(AppStrings.syncOrders), () {
          Navigator.pop(context);
          _sync();
        }),
        _menu(tr(AppStrings.reportView), () {
          Navigator.pop(context);
          _views();
        }),
        _menu(tr(AppStrings.filterOrders), () {
          Navigator.pop(context);
          _filters();
        }),
        _menu(tr(AppStrings.downloadDemoCsv), () {
          Navigator.pop(context);
          _downloadCsv();
        }),
      ],
    ));
  }

  Future<void> _sync() async {
    if (_session.orders.isEmpty) setState(() => _loadingList = true);
    await Injection.orders.syncQueued();
    final pending = await _live.syncPending(AppSession.clientCode, _session);
    if (!mounted) return;
    if (pending.isEmpty) {
      await _live.open(_session, () {
        if (mounted) setState(() {});
      });
    }
    if (!mounted) return;
    setState(() => _loadingList = false);
    _openSheet(tr(AppStrings.syncOrders), Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.cloud_upload_outlined, size: 32, color: _gold),
        const SizedBox(height: 8),
        Text(
          '${_session.orders.length} ${tr(AppStrings.sampleOrdersNote)}',
          style: _text(size: 13, height: 1.5),
        ),
        const SizedBox(height: 8),
        Text(tr(AppStrings.notConnectedErp), style: _text(size: 12, color: _note, height: 1.5)),
        const SizedBox(height: 12),
        _filled(tr(AppStrings.understood), () => Navigator.pop(context)),
      ],
    ));
  }

  void _editorMenu() {
    _openSheet(tr(AppStrings.orderOptions), Column(
      children: [
        _menu(tr(AppStrings.gscan), () {
          Navigator.pop(context);
          _gscan();
        }),
        _menu(tr(AppStrings.orderDetails), () {
          Navigator.pop(context);
          _details();
        }),
        _menu(tr('Print'), () {
          Navigator.pop(context);
          final draft = _draft;
          if (draft == null) return;
          unawaited(_printOrder(draft));
        }),
        _menu(tr(AppStrings.clearPieces), () {
          Navigator.pop(context);
          _clearPieces();
        }),
      ],
    ));
  }

  void _gscan() {
    _openSheet(tr(AppStrings.gscan), Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr(AppStrings.gscanStays), style: _text(size: 13, height: 1.5)),
        const SizedBox(height: 8),
        Text(tr(AppStrings.gscanNotShown), style: _text(size: 12, color: _note, height: 1.5)),
        const SizedBox(height: 12),
        _filled(tr(AppStrings.backToOrders), () => Navigator.pop(context)),
      ],
    ));
  }

  void _clearPieces() {
    _openSheet(tr(AppStrings.clearThisSelection), Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr(AppStrings.clearPiecesBody), style: _text(size: 13, color: _muted, height: 1.5)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: OutlinedButton(onPressed: AppHaptics.press(() => Navigator.pop(context)), child: Text(tr(AppStrings.keep)))),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: AppHaptics.press(() {
                  _draft?.items.clear();
                  _draft?.dirty = true;
                  Navigator.pop(context);
                  setState(() {});
                }),
                style: FilledButton.styleFrom(backgroundColor: _ink),
                child: Text(tr(AppStrings.clearPieces)),
              ),
            ),
          ],
        ),
      ],
    ));
  }

  void _leaveSheet() {
    _openSheet(tr(AppStrings.leaveOrder), Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr(AppStrings.leaveOrderBody), style: _text(size: 13, color: _muted, height: 1.5)),
        const SizedBox(height: 12),
        _filled(tr(AppStrings.keepEditing), () => Navigator.pop(context)),
        TextButton(
          onPressed: AppHaptics.press(() {
            _session.draft = null;
            Navigator.pop(context);
            _goList();
          }),
          child: Text(tr(AppStrings.discardChanges)),
        ),
      ],
    ));
  }

  Future<void> _openSheet(String title, Widget body) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      barrierColor: const Color(0x70151410),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(23)),
      ),
      builder: (context) {
        return SheetInset(child: oqDirection(Padding(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 11),
                Center(
                  child: Container(
                    width: 33,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD3CFC6),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(title, style: _text(size: 20, weight: FontWeight.w600, letterSpacing: -0.6)),
                    ),
                    IconButton(
                      onPressed: AppHaptics.press(() => Navigator.pop(context)),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
                body,
              ],
            ),
          ),
        )));
      },
    );
  }

  Widget _menu(String label, VoidCallback onTap) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: _text(size: 15, weight: FontWeight.w600)),
      trailing: const Icon(Icons.chevron_right, color: Color(0xFF917C53)),
      onTap: AppHaptics.press(onTap),
    );
  }

  Widget _row(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE7DFD0))),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: _text(size: 12, color: const Color(0xFF807254)))),
          Flexible(
            child: Text(value, textAlign: TextAlign.end, style: _text(size: 12, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _totalLine(String label, int? milligrams, {bool pending = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: _text(size: 11))),
          Text(
            pending ? tr(AppStrings.pricingPending) : '${OrderDemoSession.grams(milligrams)}${milligrams == null ? '' : ' g'}',
            style: _text(size: 11, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _group(String title, List<Widget> children) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(title, style: _text(size: 13, weight: FontWeight.w600)),
        children: children,
      ),
    );
  }

  Widget _search(TextEditingController controller, String hint, {ValueChanged<String>? onChanged}) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      style: _text(size: 12),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: _text(size: 12, color: _searchIcon),
        prefixIcon: const Icon(Icons.search, size: 18, color: _searchIcon),
        filled: true,
        fillColor: AppColors.white,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: _border(_searchLine),
        enabledBorder: _border(_searchLine),
        focusedBorder: _border(const Color(0xFF967431)),
      ),
    );
  }

  Widget _filled(String label, VoidCallback onPressed) {
    return FilledButton(
      onPressed: AppHaptics.press(onPressed),
      style: FilledButton.styleFrom(
        backgroundColor: _ink,
        foregroundColor: AppColors.white,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(label),
    );
  }

  Widget _footer({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
    required String note,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(top: BorderSide(color: _line)),
      ),
      child: Column(
        children: [
          FilledButton.icon(
            onPressed: AppHaptics.press(onPressed),
            icon: Icon(icon, size: 18),
            label: Text(label),
            style: FilledButton.styleFrom(
              backgroundColor: _ink,
              foregroundColor: AppColors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 6),
          Text(note, textAlign: TextAlign.center, style: _text(size: 9, color: _note)),
        ],
      ),
    );
  }

  Widget _empty(String title, String body) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Text(title, textAlign: TextAlign.center, style: _text(size: 16, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center, style: _text(size: 12, color: _muted, height: 1.5)),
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
        style: _text(size: 16, weight: FontWeight.w700, color: _gold),
      ),
    );
  }

  Widget _tag(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: _tagFill,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: _tagLine),
      ),
      child: Text(label, style: _text(size: 9, color: _tagInk, letterSpacing: 0.4)),
    );
  }
}

InputDecoration _input(String label) {
  return InputDecoration(
    labelText: label,
    filled: true,
    fillColor: AppColors.white,
    border: _border(const Color(0xFFD5CBBC)),
    enabledBorder: _border(const Color(0xFFD5CBBC)),
    focusedBorder: _border(const Color(0xFF967431)),
  );
}

OutlineInputBorder _border(Color color) {
  return OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(10)),
    borderSide: BorderSide(color: color),
  );
}

TextStyle _text({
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
