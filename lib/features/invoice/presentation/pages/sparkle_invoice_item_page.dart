import 'package:flutter/material.dart';

import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../data/invoice_api.dart';
import '../../data/invoice_layout.dart';
import '../../domain/invoice_calc.dart';
import '../../invoice_models.dart';
import '../../../delivery/data/page_layout.dart';
import '../invoice_fields.dart';

/// SKU editor. Saves back into the same [InvoiceSku] the bill already holds.
class SparkleInvoiceItemPage extends StatefulWidget {
  const SparkleInvoiceItemPage({
    super.key,
    required this.sku,
    required this.isGstOnItem,
    required this.taxPercent,
    this.controls = const [],
    this.allowUrd = false,
  });

  final InvoiceSku sku;
  final bool isGstOnItem;
  final double taxPercent;
  final List<PageControl> controls;
  final bool allowUrd;

  @override
  State<SparkleInvoiceItemPage> createState() => _SparkleInvoiceItemPageState();
}

class _SparkleInvoiceItemPageState extends State<SparkleInvoiceItemPage> {
  final _api = InvoiceApi();
  late final Map<String, TextEditingController> _fields;
  var _loadingMasters = true;
  var _filling = false;
  late final List<PageControl> _controls;
  List<Map<String, dynamic>> _skus = const [];
  List<Map<String, dynamic>> _categories = const [];
  List<Map<String, dynamic>> _products = const [];
  List<Map<String, dynamic>> _designs = const [];
  List<Map<String, dynamic>> _purities = const [];

  @override
  void initState() {
    super.initState();
    _loadMasters();
    final sku = widget.sku;
    _controls = invoiceItemFields(widget.controls);
    _fields = {
      for (final control in _controls)
        if (!_masterKeys.contains(control.key) &&
            control.key != 'DeliveryStatus' &&
            !control.readOnly &&
            !control.kind.contains('check') &&
            !control.isAction)
          control.key: TextEditingController(text: skuControlText(sku, control.key, blankZero: true)),
    };
    for (final controller in _fields.values) {
      controller.addListener(_preview);
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMasters() async {
    if (AppSession.clientCode.isEmpty || AppSession.token.isEmpty) {
      if (mounted) setState(() => _loadingMasters = false);
      return;
    }
    try {
      final masters = await _api.productMasters();
      if (!mounted) return;
      setState(() {
        _skus = masters.skus;
        _categories = masters.categories;
        _products = masters.products;
        _designs = masters.designs;
        _purities = masters.purities;
        _loadingMasters = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMasters = false);
    }
  }

  void _preview() {
    if (_filling) return;
    _filling = true;
    _sumLines();
    _apply();
    calculateSku(widget.sku, isGstOnItem: widget.isGstOnItem, taxPercent: widget.taxPercent);
    if (widget.sku.oldGoldPurchase) _showCalculated('Amount', money(widget.sku.amount));
    _filling = false;
    setState(() {});
  }

  void _showCalculated(String key, String value) {
    final controller = _fields[key];
    if (controller == null || controller.text == value) return;
    controller.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
  }

  void _apply() {
    for (final control in _controls) {
      final controller = _fields[control.key];
      if (controller == null) continue;
      applySkuControl(widget.sku, control.key, controller.text);
    }
    final sku = widget.sku;
    sku.rateCut = sku.metalRate > 0;
    if (sku.categoryId == 8) sku.description = 'Loose diamond';
    if (sku.categoryId == 13) sku.description = 'Loose stone';
  }

  void _sumLines() {
    final sku = widget.sku;
    if (sku.stones.isNotEmpty) {
      var weight = 0.0;
      var pieces = 0;
      var amount = 0.0;
      for (final stone in sku.stones) {
        weight += readNum('${stone['Weight'] ?? 0}');
        pieces += readNum('${stone['Pieces'] ?? 0}').round();
        amount += readNum('${stone['Amount'] ?? 0}');
      }
      sku.stoneWt = weight;
      sku.stonePieces = pieces;
      sku.stoneAmount = amount;
      _showCalculated('StoneWt', grams(weight));
      _showCalculated('StonePieces', '$pieces');
      _showCalculated('StoneAmount', money(amount));
    }
    if (sku.diamonds.isNotEmpty) {
      var weight = 0.0;
      var pieces = 0;
      var amount = 0.0;
      for (final stone in sku.diamonds) {
        weight += readNum('${stone['Weight'] ?? 0}');
        pieces += readNum('${stone['Pieces'] ?? 0}').round();
        amount += readNum('${stone['Amount'] ?? 0}');
      }
      sku.diamondWeight = weight;
      sku.diamondPieces = pieces;
      sku.diamondAmount = amount;
      _showCalculated('DiamondWeight', grams(weight));
      _showCalculated('DiamondPieces', '$pieces');
      _showCalculated('DiamondAmount', money(amount));
    }
  }

  Widget _gemButton(InvoiceSku sku, PageControl control) {
    final diamond = control.key == 'AddDiamond';
    final lines = diamond ? sku.diamonds : sku.stones;
    final nameKey = diamond ? 'DiamondName' : 'StoneName';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            style: invoiceOutlineButton(),
            onPressed: AppHaptics.press(() => _addGem(diamond: diamond)),
            icon: const Icon(Icons.add),
            label: Text(control.label),
          ),
          for (var index = 0; index < lines.length; index++)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${lines[index][nameKey] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              subtitle: Text('${lines[index]['Weight'] ?? 0} g · ${lines[index]['Pieces'] ?? 0} pcs'),
              trailing: IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: AppHaptics.press(() {
                  lines.removeAt(index);
                  _preview();
                }),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _addGem({required bool diamond}) async {
    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _GemDialog(diamond: diamond),
    );
    if (saved == null) return;
    final lines = diamond ? widget.sku.diamonds : widget.sku.stones;
    lines.add(saved);
    _preview();
  }

  @override
  Widget build(BuildContext context) {
    final sku = widget.sku;
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      appBar: AppBar(
        backgroundColor: InvoiceColors.primary,
        foregroundColor: Colors.white,
        title: Text(
          sku.oldGoldPurchase
              ? 'URD item'
              : sku.itemCode.isEmpty && sku.labelledStockId == 0
              ? 'Add Unlabelled stock'
              : 'Item',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (_loadingMasters)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(color: InvoiceColors.title),
            ),
          ..._pack(sku),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            style: invoicePrimaryButton(),
            onPressed: AppHaptics.press(() {
              _apply();
              calculateSku(sku, isGstOnItem: widget.isGstOnItem, taxPercent: widget.taxPercent);
              final missing = <String>[
                if (sku.categoryId <= 0) 'Category',
                if (sku.productId <= 0) 'Product',
                if (sku.designId <= 0) 'Design',
                if (sku.purityId <= 0) 'Purity',
                if (sku.totalWt <= 0 && sku.grossWt <= 0) 'Total Wt',
              ];
              if (sku.oldGoldPurchase) missing.remove('Design');
              if (missing.isNotEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Enter ${missing.join(', ')}')));
                return;
              }
              AppHaptics.success();
              Navigator.pop(context, true);
            }),
            child: const Text('Save item'),
          ),
        ),
      ),
    );
  }

  static const _masterKeys = {'SKU', 'Category', 'Product', 'Design', 'Purity'};

  /// Short weight, piece and percent fields. Amount fields stay two per row.
  static const _tripleKeys = {
    'GrossWt',
    'Qty',
    'StoneWt',
    'StonePieces',
    'DiamondWeight',
    'DiamondPieces',
    'FinePercent',
    'MakingPercent',
    'MakingFixedWastage',
    'NetWt',
    'FineWt',
    'WastageWt',
    'FineWastageWt',
    'TotalWt',
    'PackingWeight',
    'Pieces',
    'CutGrossWt',
    'CutNetWt',
  };

  List<Widget> _pack(InvoiceSku sku) {
    final slots = <({Widget child, int columns})>[];
    final products = _linked(_products, 'CategoryId', sku.categoryId);
    final designs = _linked(_designs, 'ProductId', sku.productId);
    final skus = _linkedSkus(sku);
    const urdKeys = {
      'OldGoldPurchase',
      'Category',
      'Product',
      'Purity',
      'Qty',
      'TotalWt',
      'PackingWeight',
      'GrossWt',
      'StoneWt',
      'NetWt',
      'FinePercent',
      'FineWt',
      'MetalRate',
      'Amount',
      'URDDescription',
    };
    const makingKeys = {
      'MakingPercent',
      'MakingPerGram',
      'MakingFixedAmt',
      'MakingFixedWastage',
      'HallmarkAmount',
      'MRP',
      'MrpWithoutGst',
      'IsMrpTaxInclusive',
      'discountPercent',
      'DiscountPerGm',
      'ItemWiseDiscount',
      'AddStone',
      'AddDiamond',
    };
    for (final control in _controls) {
      if (sku.oldGoldPurchase && !urdKeys.contains(control.key)) continue;
      if (!sku.oldGoldPurchase && (control.key == 'Amount' || control.key == 'URDDescription')) continue;
      if (sku.oldGoldPurchase && (control.key == 'discountPercent' || control.key == 'DiscountPerGm' || control.key == 'ItemWiseDiscount')) continue;
      if (sku.categoryId == 8 && (makingKeys.contains(control.key) || control.key.startsWith('Stone') || control.key == 'AddStone')) continue;
      if (sku.categoryId == 13 && (control.key.startsWith('Diamond') || control.key == 'AddDiamond')) continue;
      if (_masterKeys.contains(control.key)) {
        if (_loadingMasters) continue;
        slots.add((child: _masterControl(sku, control, skus, products, designs), columns: 2));
        continue;
      }
      final columns = switch (control.key) {
        'OldGoldPurchase' || 'IsMrpTaxInclusive' => 1,
        _ when _tripleKeys.contains(control.key) => 3,
        _ => 2,
      };
      slots.add((child: _controlField(sku, control), columns: columns));
    }
    return _rows(slots);
  }

  List<Widget> _rows(List<({Widget child, int columns})> slots) {
    final rows = <Widget>[];
    final wide = <Widget>[];
    final narrow = <Widget>[];

    void rowOf(List<Widget> fields, int columns) {
      if (fields.isEmpty) return;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < columns; index++) ...[
              if (index > 0) const SizedBox(width: 8),
              Expanded(child: index < fields.length ? fields[index] : const SizedBox.shrink()),
            ],
          ],
        ),
      );
    }

    void flushNarrow({bool single = false}) {
      while (narrow.length >= 2) {
        rowOf(narrow.sublist(0, 2), 2);
        narrow.removeRange(0, 2);
      }
      if (single && narrow.isNotEmpty) {
        rowOf(narrow, 2);
        narrow.clear();
      }
    }

    void flushWide() {
      while (wide.length >= 3) {
        rowOf(wide.sublist(0, 3), 3);
        wide.removeRange(0, 3);
      }
      narrow.insertAll(0, wide);
      wide.clear();
    }

    for (final slot in slots) {
      if (slot.columns == 1) {
        flushNarrow(single: true);
        flushWide();
        rows.add(slot.child);
        continue;
      }
      if (slot.columns == 3) {
        flushNarrow(single: true);
        wide.add(slot.child);
        continue;
      }
      flushWide();
      narrow.add(slot.child);
      flushNarrow();
    }
    flushWide();
    flushNarrow(single: true);
    return rows;
  }

  Widget _masterControl(
    InvoiceSku sku,
    PageControl control,
    List<Map<String, dynamic>> skus,
    List<Map<String, dynamic>> products,
    List<Map<String, dynamic>> designs,
  ) {
    return _menu(
      control.label,
      switch (control.key) {
        'SKU' => sku.skuId,
        'Category' => sku.categoryId,
        'Product' => sku.productId,
        'Design' => sku.designId,
        _ => sku.purityId,
      },
      switch (control.key) {
        'SKU' => skus,
        'Category' => _categories,
        'Product' => products,
        'Design' => designs,
        _ => _purities,
      },
      switch (control.key) {
        'SKU' => const ['SKU', 'StockKeepingUnit', 'SKUName', 'Name'],
        'Category' => const ['CategoryName', 'Name'],
        'Product' => const ['ProductName', 'Name'],
        'Design' => const ['DesignName', 'Name'],
        _ => const ['PurityName', 'Name'],
      },
      control.readOnly
          ? null
          : switch (control.key) {
              'SKU' => _pickSku,
              'Category' => _pickCategory,
              'Product' => _pickProduct,
              'Design' => _pickDesign,
              _ => _pickPurity,
            },
      hint: control.placeholder,
      required: control.mandatory,
    );
  }

  Widget _menu(
    String label,
    int selected,
    List<Map<String, dynamic>> rows,
    List<String> names,
    ValueChanged<int?>? onChanged, {
    String hint = '',
    bool required = false,
  }) {
    final options = <({int value, String label})>[
      for (final row in rows)
        if (_rowId(row) > 0 && _rowName(row, names).isNotEmpty) (value: _rowId(row), label: _rowName(row, names)),
    ];
    return InvoiceSelect<int>(
      label: label,
      required: required,
      value: options.any((option) => option.value == selected) ? selected : null,
      options: options,
      hint: hint.isEmpty ? 'Select $label' : hint,
      onChanged: onChanged,
    );
  }

  List<Map<String, dynamic>> _linked(List<Map<String, dynamic>> rows, String key, int parent) {
    if (parent <= 0) return rows;
    final matched = [for (final row in rows) if (_intOf(row[key]) == parent) row];
    return matched.isEmpty ? rows : matched;
  }

  List<Map<String, dynamic>> _linkedSkus(InvoiceSku sku) {
    final matched = [
      for (final row in _skus)
        if ((sku.categoryId <= 0 || _intOf(row['CategoryId']) == 0 || _intOf(row['CategoryId']) == sku.categoryId) &&
            (sku.productId <= 0 || _intOf(row['ProductId']) == 0 || _intOf(row['ProductId']) == sku.productId) &&
            (sku.designId <= 0 || _intOf(row['DesignId']) == 0 || _intOf(row['DesignId']) == sku.designId))
          row,
    ];
    return matched.isEmpty ? _skus : matched;
  }

  void _pickSku(int? id) {
    final sku = widget.sku;
    final row = _find(_skus, id);
    sku.skuId = id ?? 0;
    sku.stockKeepingUnit = row == null ? '' : _rowName(row, const ['SKU', 'StockKeepingUnit', 'SKUName', 'Name']);
    if (sku.itemCode.isEmpty) sku.itemCode = sku.stockKeepingUnit;
    _assign(row, 'CategoryId', _categories, const ['CategoryName', 'Name'], (found, name) {
      sku.categoryId = found;
      sku.categoryName = name;
    });
    _assign(row, 'ProductId', _products, const ['ProductName', 'Name'], (found, name) {
      sku.productId = found;
      sku.productName = name;
    });
    _assign(row, 'DesignId', _designs, const ['DesignName', 'Name'], (found, name) {
      sku.designId = found;
      sku.designName = name;
    });
    _assign(row, 'PurityId', _purities, const ['PurityName', 'Name'], (found, name) {
      sku.purityId = found;
      sku.purityName = name;
    });
    _fillNumber('FinePercent', row, const ['FinePercent', 'FinePercentage']);
    _fillNumber('MakingPercent', row, const ['MakingPercent', 'MakingPercentage']);
    _fillNumber('MakingPerGram', row, const ['MakingPerGram']);
    _fillNumber('MakingFixedAmt', row, const ['MakingFixedAmt']);
    _fillNumber('MakingFixedWastage', row, const ['MakingFixedWastage']);
    _fillText('ItemCode', sku.itemCode);
    _preview();
  }

  void _pickCategory(int? id) {
    final sku = widget.sku;
    sku.categoryId = id ?? 0;
    sku.categoryName = _nameOf(_categories, id, const ['CategoryName', 'Name']);
    if (!_linked(_products, 'CategoryId', sku.categoryId).any((row) => _rowId(row) == sku.productId)) {
      sku.productId = 0;
      sku.productName = '';
      sku.designId = 0;
      sku.designName = '';
    }
    setState(() {});
  }

  void _pickProduct(int? id) {
    final sku = widget.sku;
    sku.productId = id ?? 0;
    sku.productName = _nameOf(_products, id, const ['ProductName', 'Name']);
    if (!_linked(_designs, 'ProductId', sku.productId).any((row) => _rowId(row) == sku.designId)) {
      sku.designId = 0;
      sku.designName = '';
    }
    setState(() {});
  }

  void _pickDesign(int? id) {
    widget.sku.designId = id ?? 0;
    widget.sku.designName = _nameOf(_designs, id, const ['DesignName', 'Name']);
    setState(() {});
  }

  void _pickPurity(int? id) {
    final sku = widget.sku;
    final row = _find(_purities, id);
    sku.purityId = id ?? 0;
    sku.purityName = row == null ? '' : _rowName(row, const ['PurityName', 'Name']);
    _fillNumber('FinePercent', row, const ['FinePercent', 'FinePercentage', 'Purity']);
    _preview();
  }

  void _assign(Map<String, dynamic>? source, String key, List<Map<String, dynamic>> rows, List<String> names, void Function(int id, String name) write) {
    final id = _intOf(source?[key]);
    if (id <= 0) return;
    write(id, _nameOf(rows, id, names));
  }

  void _fillNumber(String field, Map<String, dynamic>? row, List<String> keys) {
    final controller = _fields[field];
    if (controller == null || row == null) return;
    for (final key in keys) {
      final number = double.tryParse('${row[key] ?? ''}'.trim());
      if (number != null && number > 0) {
        controller.text = field == 'FinePercent' || field == 'MakingPercent' || field == 'MakingFixedWastage' ? grams(number) : money(number);
        return;
      }
    }
  }

  void _fillText(String field, String value) {
    final controller = _fields[field];
    if (controller == null || value.trim().isEmpty) return;
    controller.text = value.trim();
  }

  Map<String, dynamic>? _find(List<Map<String, dynamic>> rows, int? id) {
    if (id == null || id <= 0) return null;
    for (final row in rows) {
      if (_rowId(row) == id) return row;
    }
    return null;
  }

  String _nameOf(List<Map<String, dynamic>> rows, int? id, List<String> names) {
    final row = _find(rows, id);
    return row == null ? '' : _rowName(row, names);
  }

  int _rowId(Map<String, dynamic> row) => _intOf(row['Id'] ?? row['id']);

  int _intOf(Object? value) => int.tryParse('$value') ?? 0;

  String _rowName(Map<String, dynamic> row, List<String> keys) {
    for (final key in keys) {
      final text = '${row[key] ?? ''}'.trim();
      if (text.isNotEmpty && text != 'null') return text;
    }
    return '';
  }

  Widget _controlField(InvoiceSku sku, PageControl control) {
    if (control.key == 'AddStone' || control.key == 'AddDiamond') return _gemButton(sku, control);
    if (control.key == 'DeliveryStatus') {
      final options = control.options.isEmpty ? const ['Delivered', 'Pending', 'Partial'] : control.options;
      final selected = options.contains(sku.deliveryStatus) ? sku.deliveryStatus : options.first;
      return InvoiceSelect<String>(
        label: control.label,
        value: selected,
        options: [for (final option in options) (value: option, label: option)],
        onChanged: control.readOnly
            ? null
            : (value) => setState(() => sku.deliveryStatus = value ?? 'Delivered'),
      );
    }
    if (control.kind.contains('check')) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(control.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        value: skuFlag(sku, control.key),
        activeThumbColor: Colors.white,
        activeTrackColor: InvoiceColors.title,
        onChanged: control.readOnly || (control.key == 'OldGoldPurchase' && !widget.allowUrd)
            ? null
            : (value) {
                applySkuFlag(sku, control.key, value);
                _preview();
              },
      );
    }
    if (control.readOnly) {
      return InvoiceBox(label: control.label, value: skuControlText(sku, control.key), readOnly: true);
    }
    return InvoiceBox(
      label: sku.oldGoldPurchase && control.key == 'MetalRate' ? 'Gold Rate' : control.label,
      required: control.mandatory || invoiceFieldRequired(control),
      hint: control.placeholder,
      controller: _fields[control.key],
      keyboardType: control.kind.contains('number') ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
    );
  }

}

class _GemDialog extends StatefulWidget {
  const _GemDialog({required this.diamond});

  final bool diamond;

  @override
  State<_GemDialog> createState() => _GemDialogState();
}

class _GemDialogState extends State<_GemDialog> {
  final _name = TextEditingController();
  final _color = TextEditingController();
  final _shape = TextEditingController();
  final _size = TextEditingController();
  final _weight = TextEditingController(text: '0.000');
  final _pieces = TextEditingController(text: '0');
  final _ratePiece = TextEditingController(text: '0.00');
  final _rateCarat = TextEditingController(text: '0.00');

  @override
  void dispose() {
    _name.dispose();
    _color.dispose();
    _shape.dispose();
    _size.dispose();
    _weight.dispose();
    _pieces.dispose();
    _ratePiece.dispose();
    _rateCarat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.diamond ? 'Add Diamond Details' : 'Add Stone Details';
    final nameLabel = widget.diamond ? 'Diamond Name' : 'Stone Name';
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                  IconButton(onPressed: AppHaptics.press(() => Navigator.pop(context)), icon: const Icon(Icons.close)),
                ],
              ),
              InvoiceBox(label: nameLabel, controller: _name),
              InvoiceBox(label: 'Color', controller: _color),
              InvoiceBox(label: 'Shape', hint: 'Select Shape', controller: _shape),
              InvoiceBox(label: 'Size', hint: 'Select Size', controller: _size),
              Row(
                children: [
                  Expanded(child: InvoiceBox(label: 'Weight', controller: _weight, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                  const SizedBox(width: 8),
                  Expanded(child: InvoiceBox(label: 'Pieces', controller: _pieces, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                ],
              ),
              Row(
                children: [
                  Expanded(child: InvoiceBox(label: 'Rate/Pieces', controller: _ratePiece, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                  const SizedBox(width: 8),
                  Expanded(child: InvoiceBox(label: 'Rate/Karat', controller: _rateCarat, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: invoiceOutlineButton(),
                      onPressed: AppHaptics.press(() => Navigator.pop(context)),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      style: invoicePrimaryButton(),
                      onPressed: AppHaptics.press(_save),
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _save() {
    final weight = readNum(_weight.text);
    final pieces = readNum(_pieces.text);
    final ratePiece = readNum(_ratePiece.text);
    final rateCarat = readNum(_rateCarat.text);
    final amount = pieces * ratePiece + weight * rateCarat;
    final name = _name.text.trim();
    Navigator.pop(context, {
      if (widget.diamond) 'DiamondName': name else 'StoneName': name,
      'Color': _color.text.trim(),
      'Shape': _shape.text.trim(),
      'Size': _size.text.trim(),
      if (widget.diamond) 'DiamondWeight': weight else 'StoneWeight': weight,
      'Weight': weight,
      'Pieces': pieces.round(),
      if (widget.diamond) 'DiamondPieces': pieces.round() else 'StonePieces': pieces.round(),
      'RatePerPiece': ratePiece,
      'RatePerCarat': rateCarat,
      'Amount': amount,
      if (widget.diamond) 'DiamondDeduct': 'Yes' else 'StoneDeduct': 'Yes',
    });
  }
}
