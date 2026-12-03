import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/session/app_session.dart';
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
  });

  final InvoiceSku sku;
  final bool isGstOnItem;
  final double taxPercent;
  final List<PageControl> controls;

  @override
  State<SparkleInvoiceItemPage> createState() => _SparkleInvoiceItemPageState();
}

class _SparkleInvoiceItemPageState extends State<SparkleInvoiceItemPage> {
  final _api = InvoiceApi();
  late final Map<String, TextEditingController> _fields;
  var _loadingMasters = true;
  var _filling = false;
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
    if (widget.controls.isNotEmpty) {
      _fields = {
        for (final control in widget.controls)
          if (!_masterKeys.contains(control.key) && !control.readOnly && !control.kind.contains('check') && !control.isAction)
            control.key: TextEditingController(text: skuControlText(sku, control.key, blankZero: true)),
      };
    } else {
      _fields = {
      'ItemCode': TextEditingController(text: sku.itemCode),
      'GrossWt': TextEditingController(text: _wt(sku.grossWt)),
      'StoneWt': TextEditingController(text: _wt(sku.stoneWt)),
      'StonePieces': TextEditingController(text: '${sku.stonePieces}'),
      'StoneAmount': TextEditingController(text: money(sku.stoneAmount)),
      'DiamondWeight': TextEditingController(text: _wt(sku.diamondWeight)),
      'DiamondPieces': TextEditingController(text: '${sku.diamondPieces}'),
      'DiamondAmount': TextEditingController(text: money(sku.diamondAmount)),
      'MetalRate': TextEditingController(text: money(sku.metalRate)),
      'FinePercent': TextEditingController(text: _wt(sku.finePercent)),
      'MakingPercent': TextEditingController(text: _wt(sku.makingPercent)),
      'MakingPerGram': TextEditingController(text: money(sku.makingPerGram)),
      'MakingFixedAmt': TextEditingController(text: money(sku.makingFixedAmt)),
      'MakingFixedWastage': TextEditingController(text: _wt(sku.makingFixedWastage)),
      'Qty': TextEditingController(text: sku.qty == 0 ? '1' : '${sku.qty}'),
      'MRP': TextEditingController(text: money(sku.mrp)),
      'HallmarkAmount': TextEditingController(text: money(sku.hallmarkAmount)),
      'discountPercent': TextEditingController(text: _wt(sku.discountPercent)),
      'Amount': TextEditingController(text: money(sku.amount)),
      'HUIDCode': TextEditingController(text: sku.huidCode),
      'soldBy': TextEditingController(text: sku.soldBy),
    };
    }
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
    if (widget.controls.isNotEmpty) {
      for (final control in widget.controls) {
        final controller = _fields[control.key];
        if (controller == null) continue;
        applySkuControl(widget.sku, control.key, controller.text);
      }
      return;
    }
    final sku = widget.sku;
    sku.itemCode = _fields['ItemCode']!.text.trim();
    sku.grossWt = readNum(_fields['GrossWt']!.text);
    sku.stoneWt = readNum(_fields['StoneWt']!.text);
    sku.stonePieces = readNum(_fields['StonePieces']!.text).round();
    sku.stoneAmount = readNum(_fields['StoneAmount']!.text);
    sku.diamondWeight = readNum(_fields['DiamondWeight']!.text);
    sku.diamondPieces = readNum(_fields['DiamondPieces']!.text).round();
    sku.diamondAmount = readNum(_fields['DiamondAmount']!.text);
    sku.metalRate = readNum(_fields['MetalRate']!.text);
    sku.finePercent = readNum(_fields['FinePercent']!.text);
    sku.makingPercent = readNum(_fields['MakingPercent']!.text);
    sku.makingPerGram = readNum(_fields['MakingPerGram']!.text);
    sku.makingFixedAmt = readNum(_fields['MakingFixedAmt']!.text);
    sku.makingFixedWastage = readNum(_fields['MakingFixedWastage']!.text);
    sku.qty = readNum(_fields['Qty']!.text);
    if (sku.qty <= 0) sku.qty = 1;
    sku.mrp = readNum(_fields['MRP']!.text);
    sku.hallmarkAmount = readNum(_fields['HallmarkAmount']!.text);
    sku.discountPercent = readNum(_fields['discountPercent']!.text);
    sku.amount = readNum(_fields['Amount']!.text);
    sku.huidCode = _fields['HUIDCode']!.text.trim();
    sku.soldBy = _fields['soldBy']!.text.trim();
    sku.rateCut = sku.metalRate > 0;
    if (sku.categoryId == 8) sku.description = 'Loose diamond';
    if (sku.categoryId == 13) sku.description = 'Loose stone';
  }

  String _wt(double value) => value == 0 ? '' : grams(value);

  @override
  Widget build(BuildContext context) {
    final sku = widget.sku;
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      appBar: AppBar(
        backgroundColor: InvoiceColors.primary,
        foregroundColor: Colors.white,
        title: Text(sku.oldGoldPurchase ? 'URD item' : 'Item', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          ..._masterFields(sku),
          ...widget.controls.isEmpty ? _fixedFields(sku) : _controlFields(sku),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            style: invoicePrimaryButton(),
            onPressed: () {
              _apply();
              calculateSku(sku, isGstOnItem: widget.isGstOnItem, taxPercent: widget.taxPercent);
              Navigator.pop(context, true);
            },
            child: const Text('Save item'),
          ),
        ),
      ),
    );
  }

  List<Widget> _masterFields(InvoiceSku sku) {
    if (_loadingMasters) {
      return const [
        Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: LinearProgressIndicator(color: InvoiceColors.title),
        ),
      ];
    }
    if (_skus.isEmpty && _categories.isEmpty && _products.isEmpty && _designs.isEmpty && _purities.isEmpty) {
      return const [];
    }
    final products = _linked(_products, 'CategoryId', sku.categoryId);
    final designs = _linked(_designs, 'ProductId', sku.productId);
    final skus = _linkedSkus(sku);
    return [
      ..._masterMenus(sku, skus, products, designs),
    ];
  }

  static const _masterKeys = {'SKU', 'Category', 'Product', 'Design', 'Purity'};

  List<Widget> _masterMenus(
    InvoiceSku sku,
    List<Map<String, dynamic>> skus,
    List<Map<String, dynamic>> products,
    List<Map<String, dynamic>> designs,
  ) {
    final directed = [for (final control in widget.controls) if (_masterKeys.contains(control.key)) control];
    if (directed.isEmpty) {
      return [
        _menu('SKU', sku.skuId, skus, const ['SKU', 'StockKeepingUnit', 'SKUName', 'Name'], _pickSku),
        _menu('Category', sku.categoryId, _categories, const ['CategoryName', 'Name'], _pickCategory),
        _menu('Product', sku.productId, products, const ['ProductName', 'Name'], _pickProduct),
        _menu('Design', sku.designId, designs, const ['DesignName', 'Name'], _pickDesign),
        _menu('Purity', sku.purityId, _purities, const ['PurityName', 'Name'], _pickPurity),
      ];
    }
    return [
      for (final control in directed)
        _menu(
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
        ),
    ];
  }

  Widget _menu(String label, int selected, List<Map<String, dynamic>> rows, List<String> names, ValueChanged<int?>? onChanged, {String hint = ''}) {
    final options = <({int value, String label})>[
      for (final row in rows)
        if (_rowId(row) > 0 && _rowName(row, names).isNotEmpty) (value: _rowId(row), label: _rowName(row, names)),
    ];
    return InvoiceSelect<int>(
      label: label,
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

  List<Widget> _controlFields(InvoiceSku sku) {
    return [
      for (final control in widget.controls)
        if (_masterKeys.contains(control.key))
          const SizedBox.shrink()
        else if (control.kind.contains('check'))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(control.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            value: skuFlag(sku, control.key),
            activeThumbColor: Colors.white,
            activeTrackColor: InvoiceColors.title,
            onChanged: control.readOnly
                ? null
                : (value) {
                    applySkuFlag(sku, control.key, value);
                    _preview();
                  },
          )
        else if (control.readOnly)
          _result(control.label, skuControlText(sku, control.key))
        else
          InvoiceBox(
            label: control.label,
            required: invoiceFieldRequired(control),
            hint: control.placeholder,
            controller: _fields[control.key],
            keyboardType: control.kind.contains('number')
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text,
          ),
    ];
  }

  List<Widget> _fixedFields(InvoiceSku sku) {
    return [
      _box('ItemCode', 'Item code / RFID', text: true),
      _pair(_box('GrossWt', 'GrossWt'), _box('Qty', 'Qty', digits: true)),
      _pair(_box('StoneWt', 'StoneWt'), _box('StonePieces', 'StonePieces', digits: true)),
      _box('StoneAmount', 'StoneAmount'),
      _pair(_box('DiamondWeight', 'DiamondWeight'), _box('DiamondPieces', 'DiamondPieces', digits: true)),
      _box('DiamondAmount', 'DiamondAmount'),
      _pair(_box('MetalRate', 'MetalRate'), _box('FinePercent', 'FinePercent')),
      _pair(_box('MakingPercent', 'MakingPercent'), _box('MakingPerGram', 'MakingPerGram')),
      _pair(_box('MakingFixedAmt', 'MakingFixedAmt'), _box('MakingFixedWastage', 'MakingFixedWastage')),
      _pair(_box('MRP', 'MRP'), _box('HallmarkAmount', 'HallmarkAmount')),
      _box('discountPercent', 'Discount %'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('IsMrpTaxInclusive', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        value: sku.isMrpTaxInclusive,
        activeThumbColor: Colors.white,
        activeTrackColor: InvoiceColors.title,
        onChanged: (value) {
          sku.isMrpTaxInclusive = value;
          _preview();
        },
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('OldGoldPurchase', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        value: sku.oldGoldPurchase,
        activeThumbColor: Colors.white,
        activeTrackColor: InvoiceColors.title,
        onChanged: (value) {
          sku.oldGoldPurchase = value;
          _preview();
        },
      ),
      if (sku.oldGoldPurchase) _box('Amount', 'URD Amount'),
      _pair(_box('HUIDCode', 'HUIDCode', text: true), _box('soldBy', 'soldBy', text: true)),
      const SizedBox(height: 8),
      _result('NetWt', grams(sku.netWt)),
      _result('FineWt', grams(sku.fineWt)),
      _result('WastageWt', grams(sku.wastageWt)),
      _result('FineWastageWt', grams(sku.fineWastageWt)),
      _result('ItemAmount', money(sku.itemAmount)),
      _result('ItemGSTAmount', money(sku.itemGSTAmount)),
      _result('TotalItemAmount', money(sku.totalItemAmount)),
      _result('BillType', sku.billType),
    ];
  }

  Widget _box(String key, String label, {bool text = false, bool digits = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InvoiceBox(
        label: label,
        controller: _fields[key],
        keyboardType: text ? TextInputType.text : TextInputType.numberWithOptions(decimal: !digits),
        inputFormatters: text ? null : [digits ? FilteringTextInputFormatter.digitsOnly : FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      ),
    );
  }

  Widget _pair(Widget left, Widget right) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 8),
        Expanded(child: right),
      ],
    );
  }

  Widget _result(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: InvoiceColors.muted, fontSize: 13))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}
