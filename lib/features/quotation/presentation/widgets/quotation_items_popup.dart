import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/locale/oq_text.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/item_thumb.dart';
import '../../domain/entities/stock_item.dart';
import '../../domain/quotation_math.dart';
import '../../../../core/theme/app_haptics.dart';

/// RFID shown in the summary. A user tag with no RFID code stays blank.
/// TID is a hardware id, so it is not shown as the RFID code.
String _displayRfid(StockItem item) {
  final code = item.itemCode.trim().toLowerCase();
  final hardware = <String>{
    for (final key in const ['tidnumber', 'tid', 'tidvalue'])
      (item.extras[key] ?? '').trim().toLowerCase(),
  }..removeWhere((value) => value.isEmpty);
  for (final value in [item.extras['rfidcode'], item.extras['rfid'], item.rfid]) {
    final text = (value ?? '').trim();
    if (text.isEmpty || text.toLowerCase() == 'null') continue;
    final lower = text.toLowerCase();
    if (code.isNotEmpty && lower == code) continue;
    if (hardware.contains(lower)) continue;
    return text;
  }
  return '';
}

Future<void> showQuotationItemsPopup(
  BuildContext context, {
  required List<StockItem> items,
  required bool gstApplied,
  required double gstFraction,
  List<List<(String, String)>>? orderLines,
  ValueChanged<int>? onEdit,
  ValueChanged<int>? onDelete,
}) async {
  if (items.isEmpty) return;
  final clientCode = AppSession.clientCode.trim();
  if (clientCode.isNotEmpty) {
    try {
      await Injection.quotations.warmLabeledStock(clientCode, () {});
    } catch (_) {}
  }
  if (!context.mounted) return;
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    useRootNavigator: true,
    builder: (_) => oqDirection(_QuotationItemsPopup(
      items: items,
      gstApplied: gstApplied,
      gstFraction: gstFraction,
      orderLines: orderLines,
      onEdit: onEdit,
      onDelete: onDelete,
    )),
  );
}

class _QuotationItemsPopup extends StatefulWidget {
  const _QuotationItemsPopup({
    required this.items,
    required this.gstApplied,
    required this.gstFraction,
    this.orderLines,
    this.onEdit,
    this.onDelete,
  });

  final List<StockItem> items;
  final bool gstApplied;
  final double gstFraction;
  final List<List<(String, String)>>? orderLines;
  final ValueChanged<int>? onEdit;
  final ValueChanged<int>? onDelete;

  @override
  State<_QuotationItemsPopup> createState() => _QuotationItemsPopupState();
}

class _QuotationItemsPopupState extends State<_QuotationItemsPopup> {
  late List<StockItem> _items;
  late List<List<(String, String)>>? _orderLines;
  int? _detailIndex;
  PageController? _pages;

  bool get _canManage => widget.onEdit != null || widget.onDelete != null;

  bool get _showingDetail => _detailIndex != null || _items.length == 1;

  int get _activeIndex {
    if (_items.length == 1) return 0;
    return _detailIndex ?? 0;
  }

  @override
  void initState() {
    super.initState();
    _items = List<StockItem>.from(widget.items);
    final lines = widget.orderLines;
    _orderLines = lines == null ? null : [for (final line in lines) List<(String, String)>.from(line)];
  }

  void _open(int index) {
    _pages?.dispose();
    _pages = PageController(initialPage: index);
    setState(() => _detailIndex = index);
  }

  void _back() {
    _pages?.dispose();
    _pages = null;
    setState(() => _detailIndex = null);
  }

  void _edit(int index) {
    final edit = widget.onEdit;
    if (edit == null || index < 0 || index >= _items.length) return;
    Navigator.of(context).pop();
    edit(index);
  }

  void _delete(int index) {
    final remove = widget.onDelete;
    if (remove == null || index < 0 || index >= _items.length) return;
    remove(index);
    setState(() {
      _items.removeAt(index);
      final lines = _orderLines;
      if (lines != null && index < lines.length) lines.removeAt(index);
      if (_items.isEmpty) {
        Navigator.of(context).pop();
        return;
      }
      if (_items.length == 1) {
        _pages?.dispose();
        _pages = null;
        _detailIndex = null;
        return;
      }
      final detail = _detailIndex;
      if (detail == null) return;
      final next = detail >= _items.length ? _items.length - 1 : detail;
      _pages?.dispose();
      _pages = PageController(initialPage: next);
      _detailIndex = next;
    });
  }

  Widget _manageButtons(int index) {
    if (!_canManage) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.onEdit != null)
          _manageIcon(
            tooltip: tr('Edit'),
            icon: Icons.edit_outlined,
            color: AppColors.goldText,
            onTap: () => _edit(index),
          ),
        if (widget.onDelete != null)
          _manageIcon(
            tooltip: tr('Delete'),
            icon: Icons.delete_outline,
            color: const Color(0xFFA27361),
            onTap: () => _delete(index),
          ),
      ],
    );
  }

  Widget _manageIcon({
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: AppHaptics.press(onTap),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final height = _showingDetail
        ? size.height * 0.86
        : size.height * (landscape ? 0.78 : (_canManage ? 0.68 : 0.58));
    return Dialog(
      backgroundColor: const Color(0xFFF7F5F6),
      insetPadding: EdgeInsets.symmetric(horizontal: landscape ? 12 : 14, vertical: landscape ? 12 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: size.width,
          height: height,
          child: Column(
            children: [
              _header(),
              Expanded(child: _showingDetail ? _detail() : _list()),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final canGoBack = _detailIndex != null && _items.length > 1;
    final item = _items[_activeIndex];
    final title = canGoBack
        ? tr('Item Details')
        : (_showingDetail ? tr('Scanned Item') : tr('Scanned Items'));
    final subtitle = _showingDetail
        ? (canGoBack
              ? '${_activeIndex + 1} / ${_items.length}  ·  ${_code(item)}'
              : _code(item))
        : '${_items.length} ${_items.length == 1 ? tr('item found') : tr('items found')}';
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Row(
        children: [
          if (canGoBack)
            IconButton(
              tooltip: tr('Back'),
              onPressed: AppHaptics.press(_back),
              icon: Icon(Icons.arrow_back_rounded, color: Colors.grey.shade800),
            )
          else
            Container(
              margin: const EdgeInsets.only(left: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.goldText.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.qr_code_scanner, color: AppColors.goldText, size: 20),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.goldText)),
                Text(subtitle, style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          if (_showingDetail) _manageButtons(_activeIndex),
          IconButton(
            tooltip: tr('Close'),
            onPressed: AppHaptics.press(() => Navigator.of(context).pop()),
            icon: Icon(Icons.close_rounded, color: Colors.grey.shade700),
          ),
        ],
      ),
    );
  }

  Widget _footer() {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: ElevatedButton(
        onPressed: AppHaptics.press(() => Navigator.of(context).pop()),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.charcoal,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(tr('Done'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      ),
    );
  }

  Widget _list() {
    final width = MediaQuery.sizeOf(context).width * 0.58;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          return SizedBox(
            width: width,
            child: _ItemCard(
              item: _items[index],
              gstApplied: widget.gstApplied,
              gstFraction: widget.gstFraction,
              lines: _withCarat(_linesFor(index) ?? _withRfid(_items[index], _ItemView(_items[index], gstApplied: widget.gstApplied, gstFraction: widget.gstFraction).cardRows)),
              onTap: () => _open(index),
              actions: _canManage ? _manageButtons(index) : null,
            ),
          );
        },
      ),
    );
  }

  Widget _detail() {
    if (_items.length == 1) {
      return _detailPage(_items.first);
    }
    final controller = _pages;
    if (controller == null) return _detailPage(_items[_activeIndex]);
    return PageView.builder(
      controller: controller,
      itemCount: _items.length,
      onPageChanged: (index) => setState(() => _detailIndex = index),
      itemBuilder: (context, index) => _detailPage(_items[index]),
    );
  }

  List<(String, String)>? _linesFor(int index) {
    final lines = _orderLines;
    if (lines == null || index < 0 || index >= lines.length) return null;
    return _withRfid(_items[index], lines[index]);
  }

  List<(String, String)> _withRfid(StockItem item, List<(String, String)> rows) {
    final rfid = _rfidOf(item);
    final shown = rfid;
    final hasRfid = rows.any((row) {
      final token = row.$1.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
      return token.contains('rfid');
    });
    if (hasRfid) {
      return [
        for (final row in rows)
          row.$1.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '').contains('rfid')
              ? (row.$1, shown)
              : row,
      ];
    }
    return [('RFID Code', shown), ...rows];
  }

  List<(String, String)> _withCarat(List<(String, String)> rows) {
    return [
      for (final row in rows)
        _isDiamondWeightLabel(row.$1) ? (row.$1, _caratValue(row.$2)) : row,
    ];
  }

  bool _isDiamondWeightLabel(String label) {
    final token = label.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    if (token.contains('pcs') || token.contains('piece') || token.contains('amt') || token.contains('amount') || token.contains('rate')) {
      return false;
    }
    return (token.contains('diamond') || token.contains('diawt')) &&
        (token.contains('wt') || token.contains('weight') || token.contains('diawt'));
  }

  String _caratValue(String raw) {
    final value = raw.trim();
    if (value.isEmpty || value == '—') return value;
    final lower = value.toLowerCase();
    if (lower.contains('ct') || lower.contains('carat')) return value;
    return '$value ct';
  }

  String _rfidOf(StockItem item) => _displayRfid(item);

  Widget _detailPage(StockItem item) {
    final view = _ItemView(item, gstApplied: widget.gstApplied, gstFraction: widget.gstFraction);
    final rows = [
      for (final row in _withCarat(_withRfid(item, _linesFor(_items.indexOf(item)) ?? view.details)))
        if (row.$1 != 'RFID Code') row,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        children: [
          SizedBox(height: _canManage ? 156 : 180, child: _ItemImage(url: view.imageUrl, expand: true)),
          const SizedBox(height: 8),
          Text(_code(item), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.goldText)),
          Text(
            '${tr('RFID Code')}: ${view.rfid}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade700),
          ),
          if (view.product.isNotEmpty)
            Text(view.product, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey.shade800)),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              padding: EdgeInsets.zero,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisExtent: 46,
                crossAxisSpacing: 8,
                mainAxisSpacing: 6,
              ),
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F5F6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(tr(row.$1), style: TextStyle(fontSize: 10, color: Colors.grey.shade600, height: 1)),
                      Text(
                        row.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.15),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          _totalBar(view.totalLabel),
        ],
      ),
    );
  }

  Widget _totalBar(String amount) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.goldText.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.goldText.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Text(tr('TOTAL AMT'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.goldText)),
          const Spacer(),
          Text(amount, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.goldText)),
        ],
      ),
    );
  }

  String _code(StockItem item) {
    final code = item.itemCode.trim();
    if (code.isEmpty) return item.rfid.trim();
    return code.split('/').first.trim();
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.gstApplied,
    required this.gstFraction,
    required this.onTap,
    this.lines,
    this.actions,
  });

  final StockItem item;
  final bool gstApplied;
  final double gstFraction;
  final VoidCallback onTap;
  final List<(String, String)>? lines;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final view = _ItemView(item, gstApplied: gstApplied, gstFraction: gstFraction);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: AppHaptics.press(onTap),
        borderRadius: BorderRadius.circular(14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.grey.shade200),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, 3)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 3,
                  child: ColoredBox(color: const Color(0xFFEDE8EA), child: _ItemImage(url: view.imageUrl)),
                ),
                Expanded(
                  flex: 4,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8, 4, 8, actions == null ? 6 : 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                view.code,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.goldText, height: 1.1),
                              ),
                            ),
                            ?actions,
                          ],
                        ),
                        Text(
                          '${tr('RFID Code')}: ${view.rfid}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.grey.shade700, height: 1.1),
                        ),
                        if (view.product.isNotEmpty)
                          Text(
                            view.product,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey.shade800, height: 1.1),
                          ),
                        const SizedBox(height: 2),
                        Expanded(
                          child: ListView(
                            physics: const BouncingScrollPhysics(),
                            padding: EdgeInsets.zero,
                            children: [
                              for (final row in lines ?? view.cardRows) _pair(tr(row.$1), row.$2),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            Text(tr('Total'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.goldText)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                view.totalLabel,
                                maxLines: 1,
                                textAlign: TextAlign.right,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.goldText),
                              ),
                            ),
                          ],
                        ),
                        if (actions == null)
                          Text(tr('Tap · swipe for next'), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.goldText, height: 1.1)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pair(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 10, color: Colors.grey.shade600))),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemImage extends StatelessWidget {
  const _ItemImage({required this.url, this.expand = false});

  final String? url;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final path = url?.trim() ?? '';
    if (path.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.image_outlined, size: 48, color: AppColors.muted),
            const SizedBox(height: 6),
            Text(tr('No image'), style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500)),
          ],
        ),
      );
    }
    final fit = expand ? BoxFit.contain : BoxFit.cover;
    final image = path.startsWith('http')
        ? Image.network(
            path,
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => const Center(
              child: Icon(Icons.image_outlined, size: 48, color: AppColors.muted),
            ),
          )
        : Image.file(
            File(path.startsWith('file://') ? path.substring(7) : path),
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => const Center(
              child: Icon(Icons.image_outlined, size: 48, color: AppColors.muted),
            ),
          );
    return expand ? SizedBox.expand(child: image) : image;
  }
}

class _ItemView {
  _ItemView(this.item, {required this.gstApplied, required this.gstFraction})
    : line = priceLine(item, applyGst: gstApplied, gstFraction: gstFraction);

  final StockItem item;
  final bool gstApplied;
  final double gstFraction;
  final LinePrice line;

  String get code {
    final value = item.itemCode.trim();
    if (value.isEmpty) return rfid;
    return value.split('/').first.trim();
  }

  String get rfid => _displayRfid(item);

  String get product {
    final named = _text(const ['productname', 'name']);
    if (named.isNotEmpty) return named;
    return item.name.trim();
  }

  String? get imageUrl {
    final raw = preferImage(
      namedImage(item.extras),
      Injection.quotations.labeledStockImage(AppSession.clientCode, [
        item.itemCode,
        item.rfid,
        item.identity,
        ...stockLookupCodes([item.extras]),
      ]),
    );
    final path = picturePath(_plainPhoto(raw));
    return path.isEmpty ? null : path;
  }

  String _plainPhoto(String raw) {
    var text = raw.trim();
    if (text.length > 2 && text.startsWith('[') && text.endsWith(']')) {
      text = text.substring(1, text.length - 1).split(',').first.trim();
      if (text.length > 1 &&
          ((text.startsWith('"') && text.endsWith('"')) || (text.startsWith("'") && text.endsWith("'")))) {
        text = text.substring(1, text.length - 1).trim();
      }
    }
    return text;
  }

  String get totalLabel {
    final hallmark = _num(const ['hallmarkamt', 'hallmarkamount']);
    final total = line.mrp ? line.total : line.total + hallmark;
    return '₹ ${total.toStringAsFixed(2)}';
  }

  List<(String, String)> get details {
    final rows = <(String, String)>[
      ('RFID Code', rfid),
      ('Category', _text(const ['categoryname', 'category'])),
      ('Design', item.design.trim().isNotEmpty ? item.design.trim() : _text(const ['designname', 'design'])),
      ('Purity', _text(const ['purity', 'purityname'])),
      ('Gr. Wt', _weight(_text(const ['grosswt', 'grossweight']), item.gross, 'g')),
      ('Net Wt', '${line.weight(line.net)} g'),
      ('Stone Wt', _weight(_text(const ['stonewt', 'stoneweight', 'totalstoneweight']), '', 'g')),
      ('Diamond Wt', _weight(_text(const ['diamondwt', 'diamondweight', 'totaldiamondweight']), '', 'ct')),
      ('Metal Amt', _money(line.metal)),
      ('Stone Amt', _money(line.stone)),
      ('Diamond Amt', _money(line.diamond)),
      ('Rate', _money(_num(const ['rate', 'metalrate', 'goldrate', 'todaysrate', 'ratepergram']))),
      ('Making Amt', _money(line.making)),
      ('Hallmark Amt', _money(_num(const ['hallmarkamt', 'hallmarkamount']))),
      ('Tax Amt', _money(line.gst)),
      ('Total item amount', _money(line.mrp ? line.total : line.total)),
    ];
    return [
      for (final row in rows)
        if (row.$1 == 'RFID Code' || (row.$2.isNotEmpty && row.$2 != '₹ 0.00'))
          row,
    ];
  }

  List<(String, String)> get cardRows {
    final wanted = {'Category', 'Design', 'Purity', 'Gr. Wt', 'Net Wt', 'Metal Amt', 'Making Amt', 'Tax Amt', 'Total item amount'};
    return [
      for (final row in details)
        if (wanted.contains(row.$1) && row.$2.isNotEmpty && row.$2 != '₹ 0.00')
          row,
    ];
  }

  String _text(List<String> keys) {
    for (final key in keys) {
      final value = item.extras[key];
      if (value != null && value.trim().isNotEmpty && value.trim().toLowerCase() != 'null') {
        return value.trim();
      }
    }
    return '';
  }

  double _num(List<String> keys) => double.tryParse(_text(keys).replaceAll(',', '')) ?? 0;

  String _money(double value) => '₹ ${value.toStringAsFixed(2)}';

  String _weight(String raw, String fallback, String unit) {
    final value = raw.isNotEmpty ? raw : fallback.trim();
    if (value.isEmpty) return '';
    return value.toLowerCase().contains(unit) ? value : '$value $unit';
  }
}
