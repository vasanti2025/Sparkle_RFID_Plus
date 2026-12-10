import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rfid_flutter_android/rfid_flutter_android.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/rfid/reader_power.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/rfid/scan_sound.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/sheet_inset.dart';
import '../../../inventory/data/inventory_stock.dart';
import '../../../inventory/domain/inventory_catalog.dart';
import '../../data/stock_transfer.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../../../core/widgets/skeleton_list.dart';

class TransferPage extends StatefulWidget {
  const TransferPage({super.key});

  @override
  State<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends State<TransferPage> {
  static const _surface = Color(0xFFFAF9F7);
  static const _ink = Color(0xFF20201E);
  static const _headLine = Color(0xFFE8E3D9);
  static const _muted = Color(0xFF6D6B66);
  static const _gold = Color(0xFF85652C);
  static const _note = Color(0xFF817866);

  final _api = StockTransferApi();
  final _query = TextEditingController();
  final _selected = <String>{};
  var _loading = true;
  var _sending = false;
  var _capturing = false;
  var _single = false;
  var _onlySelected = false;
  var _shown = 60;
  List<TransferTypeOption> _types = const [];
  List<String> _categories = const [];
  Map<String, List<String>> _masters = const {};
  TransferTypeOption? _type;
  String _from = '';
  String _to = '';
  String? _category;
  String? _product;
  String? _design;
  String? _purity;
  DateTime _date = DateTime.now();
  StreamSubscription<List<RfidTagInfo>>? _tags;
  Timer? _singleTimer;

  @override
  void initState() {
    super.initState();
    _query.addListener(() {
      if (mounted) setState(() => _shown = 60);
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _singleTimer?.cancel();
    _tags?.cancel();
    unawaited(RfidService.instance.stopIfRunning());
    unawaited(ScanSound.stopAll());
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await InventoryStock.instance.load();
    try {
      _types = await _api.types();
    } catch (_) {
      _types = const [];
    }
    try {
      _categories = await _api.categories();
    } catch (_) {
      _categories = const [];
    }
    try {
      _masters = await _api.masterPlaces();
    } catch (_) {
      _masters = const {};
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  (String, String)? get _ends => _type?.ends;

  List<InventoryPiece> get _atSource {
    final ends = _ends;
    if (ends == null || _from.isEmpty) return InventoryStock.instance.pieces;
    final needle = _from.toLowerCase();
    final exact = InventoryStock.instance.pieces.where((item) {
      return (_place(item, ends.$1) ?? '').toLowerCase() == needle;
    }).toList();
    if (exact.isNotEmpty) return exact;
    return InventoryStock.instance.pieces.where((item) {
      return (_place(item, ends.$1) ?? '').toLowerCase().contains(needle);
    }).toList();
  }

  List<InventoryPiece> get _matched {
    final query = _query.text.trim().toLowerCase();
    final pool = _onlySelected
        ? InventoryStock.instance.pieces.where((item) => _selected.contains(item.id)).toList()
        : _atSource;
    return pool.where((item) {
      if (!_named(item.category, _category) ||
          !_named(item.product, _product) ||
          !_named(item.design, _design) ||
          !_named(item.purity, _purity)) {
        return false;
      }
      if (query.isEmpty) return true;
      return item.id.toLowerCase().contains(query) ||
          item.name.toLowerCase().contains(query) ||
          (item.rfid ?? '').toLowerCase().contains(query);
    }).toList();
  }

  bool _named(String? value, String? selected) {
    if (selected == null || selected.isEmpty) return true;
    return (value ?? '').toLowerCase() == selected.toLowerCase();
  }

  List<InventoryPiece> get _chosen {
    return InventoryStock.instance.pieces.where((item) => _selected.contains(item.id)).toList();
  }

  String? _place(InventoryPiece item, String kind) {
    return switch (kind) {
      'counter' => item.counter,
      'box' => item.box,
      'packet' => item.packet,
      'branch' => item.branch,
      _ => null,
    };
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _stopScan() async {
    _singleTimer?.cancel();
    _capturing = false;
    _single = false;
    await RfidService.instance.stopIfRunning();
    await ScanSound.stopAll();
  }

  Future<void> _toggleScan({required bool single}) async {
    if (_capturing) {
      await _stopScan();
      if (mounted) setState(() {});
      return;
    }
    if (_loading) {
      _toast(AppStrings.pleaseWaitItemsLoading);
      return;
    }
    if (_atSource.isEmpty) {
      _toast(AppStrings.noPiecesHere);
      return;
    }
    setState(() {
      _capturing = true;
      _single = single;
    });
    _tags ??= RfidService.instance.tagStream.listen(_onTags);
    final blocked = await RfidService.instance.init();
    if (!mounted) return;
    if (blocked != null) {
      setState(() {
        _capturing = false;
        _single = false;
      });
      _toast(blocked);
      return;
    }
    await RfidService.instance.stopIfRunning();
    await ReaderPower.apply(ReaderPower.transfer);
    await RfidService.instance.setInventoryMode(kEpcInventoryMode);
    final error = await RfidService.instance.startInventory();
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _capturing = false;
        _single = false;
      });
      _toast(error);
      return;
    }
    if (single) {
      _singleTimer = Timer(const Duration(seconds: 2), () {
        if (mounted && _single) {
          unawaited(_stopScan().then((_) {
            if (mounted) setState(() {});
          }));
        }
      });
    } else {
      unawaited(ScanSound.startInventory());
    }
  }

  void _onTags(List<RfidTagInfo> batch) {
    if (!_capturing) return;
    final allowed = _atSource.map((item) => item.id).toSet();
    var added = false;
    for (final tag in batch) {
      final id = InventoryStock.instance.match(tag.epc.isNotEmpty ? tag.epc : tag.tid);
      if (id == null || !allowed.contains(id) || !_selected.add(id)) continue;
      added = true;
      unawaited(ScanSound.beep());
      if (_single) {
        unawaited(_stopScan());
        break;
      }
    }
    if (added && mounted) setState(() {});
  }

  void _present(String title, Widget body) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      barrierColor: const Color(0x70151410),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(23)),
      ),
      builder: (context) {
        return SheetInset(
          child: Padding(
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
          ),
        );
      },
    );
  }

  void _menu() {
    _present(
      AppStrings.transferOptions,
      Column(
        children: [
          _menuRow(AppStrings.scanOne, Icons.center_focus_strong, () {
            Navigator.pop(context);
            unawaited(_toggleScan(single: true));
          }),
          _menuRow(AppStrings.gscan, Icons.crop_free, () {
            Navigator.pop(context);
            unawaited(_toggleScan(single: false));
          }),
          _menuRow(AppStrings.transferList, Icons.list_alt, () {
            Navigator.pop(context);
            _openList();
          }),
          _menuRow(AppStrings.filterStock, Icons.filter_alt_outlined, () {
            Navigator.pop(context);
            _filterStock();
          }),
          _menuRow(AppStrings.clearSelectedPieces, Icons.restart_alt, _clear),
        ],
      ),
    );
  }

  void _clear() {
    Navigator.pop(context);
    _present(
      AppStrings.clearThisSelection,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(AppStrings.clearTransferBody, style: _text(size: 13, color: _muted, height: 1.5)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _secondary(AppStrings.keep, () => Navigator.pop(context))),
              const SizedBox(width: 8),
              Expanded(
                child: _filled(AppStrings.clearPieces, () {
                  _selected.clear();
                  Navigator.pop(context);
                  setState(() {});
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _filterStock() {
    final stock = InventoryStock.instance;
    var category = _category ?? '';
    var product = _product ?? '';
    var design = _design ?? '';
    _present(
      AppStrings.filterStock,
      StatefulBuilder(
        builder: (context, setSheet) {
          List<String> names(String? Function(InventoryPiece piece) pick, bool Function(InventoryPiece piece) allow) {
            final values = <String>{};
            for (final piece in stock.pieces) {
              if (!allow(piece)) continue;
              final name = pick(piece)?.trim() ?? '';
              if (name.isNotEmpty) values.add(name);
            }
            return values.toList()..sort();
          }

          final products = names((piece) => piece.product, (piece) => category.isEmpty || piece.category == category);
          final designs = names(
            (piece) => piece.design,
            (piece) =>
                (category.isEmpty || piece.category == category) && (product.isEmpty || piece.product == product),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _choice(AppStrings.category, category, stock.categories, (value) {
                setSheet(() {
                  category = value;
                  product = '';
                  design = '';
                });
              }),
              const SizedBox(height: 10),
              _choice(AppStrings.product, product, products, (value) => setSheet(() {
                    product = value;
                    design = '';
                  })),
              const SizedBox(height: 10),
              _choice(AppStrings.design, design, designs, (value) => setSheet(() => design = value)),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _secondary(AppStrings.clearFilters, () {
                      Navigator.pop(context);
                      setState(() {
                        _category = null;
                        _product = null;
                        _design = null;
                        _shown = 60;
                      });
                    }),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _filled(AppStrings.filterStock, () {
                      Navigator.pop(context);
                      setState(() {
                        _category = category.isEmpty ? null : category;
                        _product = product.isEmpty ? null : product;
                        _design = design.isEmpty ? null : design;
                        _shown = 60;
                      });
                    }),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _choice(String label, String value, List<String> options, ValueChanged<String> onPick) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      items: [
        DropdownMenuItem(value: '', child: Text(label)),
        for (final option in options) DropdownMenuItem(value: option, child: Text(option)),
      ],
      onChanged: (next) => onPick(next ?? ''),
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: AppColors.white,
        border: _border(const Color(0xFFD5CBBC), 10),
      ),
    );
  }

  void _openList() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      barrierColor: const Color(0x70151410),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(23)),
      ),
      builder: (context) => SheetInset(child: _TransferList(api: _api, types: _types)),
    );
  }

  void _confirmSource(TransferTypeOption type, String from, String to) {
    _present(
      AppStrings.changeTheSource,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(AppStrings.sourceChangeWarning(_selected.length), style: _text(size: 13, color: _muted, height: 1.5)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _secondary(AppStrings.keep, () => Navigator.pop(context))),
              const SizedBox(width: 8),
              Expanded(
                child: _filled(AppStrings.changeSource, () {
                  Navigator.pop(context);
                  setState(() {
                    _selected.clear();
                    _type = type;
                    _from = from;
                    _to = to;
                  });
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _selectVisible() {
    final rows = _matched.take(_shown).toList();
    if (rows.isEmpty) return;
    final all = rows.every((piece) => _selected.contains(piece.id));
    setState(() {
      for (final piece in rows) {
        if (all) {
          _selected.remove(piece.id);
        } else {
          _selected.add(piece.id);
        }
      }
    });
  }

  Future<void> _review() async {
    if (_type == null) {
      _toast(AppStrings.validRoute);
      return;
    }
    final ends = _ends;
    if (ends != null && ends.$1 == ends.$2 && _from.toLowerCase() == _to.toLowerCase()) {
      _toast(AppStrings.sourceDestDifferent);
      return;
    }
    final items = _chosen;
    if (items.isEmpty) {
      _toast(AppStrings.selectOnePiece);
      return;
    }
    if (items.every((item) => transferStockId(item) <= 0)) {
      _toast(AppStrings.missingStockId);
      return;
    }
    final branchMove = _type!.id == 15 || (ends?.$1 == 'branch' && ends?.$2 == 'branch');
    var people = const <TransferEmployee>[];
    if (branchMove) {
      try {
        people = await _api.employees();
      } catch (_) {
        people = const [];
      }
    }
    if (!mounted) return;
    final gross = items.fold<int>(0, (sum, item) => sum + item.milligrams);
    final net = items.fold<int>(0, (sum, item) => sum + (item.netMilligrams ?? 0));
    final remarks = TextEditingController();
    String employee = people.isEmpty ? '' : people.first.id;
    _present(
      AppStrings.reviewTransfer,
      StatefulBuilder(
        builder: (context, setSheet) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _routeCard(),
              _reviewRow(AppStrings.selectedPieces, '${items.length}'),
              _reviewRow(AppStrings.grossWeight, '${InventoryCatalog.grams(gross)} g'),
              _reviewRow(AppStrings.netWeight, '${InventoryCatalog.grams(net)} g'),
              const SizedBox(height: 8),
              TextField(
                controller: remarks,
                decoration: InputDecoration(
                  labelText: AppStrings.remarks,
                  filled: true,
                  fillColor: AppColors.white,
                  border: _border(const Color(0xFFD5CBBC), 10),
                ),
              ),
              if (branchMove) ...[
                const SizedBox(height: 10),
                if (people.isEmpty)
                  TextField(
                    decoration: InputDecoration(
                      labelText: AppStrings.receivingEmployee,
                      filled: true,
                      fillColor: AppColors.white,
                      border: _border(const Color(0xFFD5CBBC), 10),
                    ),
                    onChanged: (value) => employee = value.trim(),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: employee,
                    items: [
                      for (final person in people)
                        DropdownMenuItem(value: person.id, child: Text(person.name)),
                    ],
                    onChanged: (value) => setSheet(() => employee = value ?? employee),
                    decoration: InputDecoration(
                      labelText: AppStrings.receivingEmployee,
                      filled: true,
                      fillColor: AppColors.white,
                      border: _border(const Color(0xFFD5CBBC), 10),
                    ),
                  ),
              ],
              const SizedBox(height: 8),
              Text(AppStrings.reviewTransferNote, style: _text(size: 12, color: _note, height: 1.4)),
              const SizedBox(height: 14),
              _filled(AppStrings.confirmTransfer, () => _send(remarks.text, employee)),
            ],
          );
        },
      ),
    );
  }

  Future<void> _send(String remarks, String employee) async {
    if (_sending || _type == null) return;
    setState(() => _sending = true);
    String? error;
    try {
      error = await _api.submit(
        type: _type!,
        fromName: _from,
        toName: _to,
        pieces: _chosen,
        remarks: remarks.trim(),
        transferToEmployee: employee,
        date: _date,
      );
    } catch (failure) {
      if (mounted) _toast(failure.toString());
      if (mounted) setState(() => _sending = false);
      return;
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (error != null) {
      _toast(error);
      return;
    }
    final count = _selected.length;
    final route = '$_from → $_to';
    _selected.clear();
    Navigator.pop(context);
    setState(() {});
    _present(
      AppStrings.demoTransferComplete,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 62,
            height: 62,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFFEDE6D6), borderRadius: BorderRadius.circular(18)),
            child: const Icon(Icons.check, color: Color(0xFF87652A)),
          ),
          const SizedBox(height: 12),
          Text('$count ${AppStrings.pieces}\n$route', style: _text(size: 14, weight: FontWeight.w600, height: 1.4)),
          const SizedBox(height: 8),
          Text(AppStrings.recordedInDemo, style: _text(size: 12, color: _note, height: 1.4)),
          const SizedBox(height: 14),
          _filled(AppStrings.returnToStock, () => Navigator.pop(context)),
          TextButton(
            onPressed: AppHaptics.press(() {
              Navigator.pop(context);
              _openList();
            }),
            child: const Text(AppStrings.viewTransferList),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    final gross = chosen.fold<int>(0, (sum, item) => sum + item.milligrams);
    final rows = _matched;
    final visible = rows.take(_shown).toList();
    final allVisible = visible.isNotEmpty && visible.every((piece) => _selected.contains(piece.id));
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(_stopScan());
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
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    children: [
                      _transferForm(),
                      Row(
                        children: [
                          Text(
                            AppStrings.moveStockClarity,
                            style: _text(size: 10, weight: FontWeight.w600, color: const Color(0xFF80745B), letterSpacing: 0.5),
                          ),
                          const Spacer(),
                          _tag(AppStrings.liveStock),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _query,
                        style: _text(size: 12),
                        decoration: InputDecoration(
                          hintText: AppStrings.searchItemCode,
                          hintStyle: _text(size: 12, color: const Color(0xFF8C7B57)),
                          prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF8C7B57)),
                          filled: true,
                          fillColor: AppColors.white,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 14),
                          border: _border(const Color(0xFFDAD5CA), 12),
                          enabledBorder: _border(const Color(0xFFDAD5CA), 12),
                          focusedBorder: _border(const Color(0xFF967431), 12),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _tabs(chosen.length, _atSource.length),
                      if (_loading) ...[
                        const SizedBox(height: 18),
                        const SkeletonList(count: 3, shrinkWrap: true, padding: EdgeInsets.zero),
                      ] else ...[
                        if (_capturing) ...[
                          const SizedBox(height: 8),
                          Text(
                            AppStrings.listeningForPieces,
                            style: _text(size: 12, weight: FontWeight.w600, color: const Color(0xFF8A682B)),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: Text(AppStrings.tickOrScan, style: _text(size: 10, color: const Color(0xFF847860)))),
                            TextButton(
                              onPressed: AppHaptics.press(visible.isEmpty ? null : _selectVisible),
                              child: Text(allVisible ? AppStrings.clearVisible : AppStrings.selectVisible),
                            ),
                          ],
                        ),
                        if (visible.isEmpty)
                          _empty(
                            _onlySelected ? AppStrings.noSelectedPieces : AppStrings.noPiecesHere,
                            _onlySelected ? AppStrings.switchToAllStock : AppStrings.checkSource,
                          )
                        else
                          for (final piece in visible) _stockRow(piece),
                        if (rows.length > visible.length)
                          TextButton(
                            onPressed: AppHaptics.press(() => setState(() => _shown += 60)),
                            child: Text('${AppStrings.showMoreItems} (${rows.length - visible.length})'),
                          ),
                      ],
                    ],
                  ),
                ),
                _footer(chosen.length, gross),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _transferForm() {
    final ends = _ends;
    final fromPlaces = ends == null ? const <String>[] : _placeNames(ends.$1);
    final toPlaces = ends == null ? const <String>[] : _placeNames(ends.$2);
    String two(int value) => value.toString().padLeft(2, '0');
    final dateLabel = '${two(_date.day)}/${two(_date.month)}/${_date.year}';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF5EEDF),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFDDCBA5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<int>(
            key: ValueKey('transfer-type-${_type?.id ?? 0}-${_types.length}'),
            initialValue: _types.any((type) => type.id == _type?.id) ? _type!.id : 0,
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: 0, child: Text(AppStrings.chooseTransferType)),
              for (final type in _types)
                DropdownMenuItem(
                  value: type.id,
                  child: Text(type.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) {
              if (id == null || id <= 0) return;
              final next = _types.where((type) => type.id == id).firstOrNull;
              if (next != null) _applyType(next);
            },
            decoration: InputDecoration(
              labelText: '${AppStrings.transferType} *',
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFFAF9F7),
              border: _border(const Color(0xFFD5CBBC), 10),
              enabledBorder: _border(const Color(0xFFD5CBBC), 10),
            ),
            style: _text(size: 12, color: _ink),
          ),
          const SizedBox(height: 10),
          _pair(
            _menuField<String>(
              label: '${AppStrings.fromDate} *',
              value: fromPlaces.contains(_from) ? _from : '',
              placeholder: AppStrings.fromDate,
              options: [for (final place in fromPlaces) (place, place)],
              onPick: _setFrom,
            ),
            _menuField<String>(
              label: '${AppStrings.toDate} *',
              value: toPlaces.contains(_to) ? _to : '',
              placeholder: AppStrings.toDate,
              options: [for (final place in toPlaces) (place, place)],
              onPick: (value) => setState(() => _to = value),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: AppHaptics.press(_resetForm),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text(AppStrings.reset),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF5C5854),
                foregroundColor: AppColors.white,
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _pair(
            _menuField<String>(
              label: AppStrings.category,
              value: _category ?? '',
              placeholder: AppStrings.chooseACategory,
              options: [
                for (final name in (_categories.isNotEmpty ? _categories : _facet((piece) => piece.category)))
                  (name, name),
              ],
              onPick: (value) => setState(() {
                _category = value;
                _product = null;
                _design = null;
                _shown = 60;
              }),
            ),
            _menuField<String>(
              label: AppStrings.product,
              value: _product ?? '',
              placeholder: AppStrings.chooseAProduct,
              options: [
                for (final name in _facet((piece) => piece.product, category: true)) (name, name),
              ],
              onPick: (value) => setState(() {
                _product = value;
                _design = null;
                _shown = 60;
              }),
            ),
          ),
          const SizedBox(height: 10),
          _pair(
            _menuField<String>(
              label: AppStrings.design,
              value: _design ?? '',
              placeholder: AppStrings.chooseADesign,
              options: [
                for (final name in _facet((piece) => piece.design, category: true, product: true)) (name, name),
              ],
              onPick: (value) => setState(() {
                _design = value;
                _shown = 60;
              }),
            ),
            _menuField<String>(
              label: AppStrings.purity,
              value: _purity ?? '',
              placeholder: AppStrings.chooseAPurity,
              options: [
                for (final name in _facet((piece) => piece.purity, category: true, product: true, design: true))
                  (name, name),
              ],
              onPick: (value) => setState(() {
                _purity = value;
                _shown = 60;
              }),
            ),
          ),
          const SizedBox(height: 10),
          Text(AppStrings.stockTransferDate, style: _text(size: 11, weight: FontWeight.w600, color: _muted)),
          const SizedBox(height: 6),
          Material(
            color: const Color(0xFFFAF9F7),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: AppHaptics.press(_pickDate),
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFD5CBBC)),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(dateLabel, style: _text(size: 13, weight: FontWeight.w600))),
                    const Icon(Icons.calendar_today_outlined, size: 16, color: Color(0xFF6D6B66)),
                  ],
                ),
              ),
            ),
          ),
        ],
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

  Widget _menuField<T>({
    required String label,
    required T value,
    required String placeholder,
    required List<(T, String)> options,
    required ValueChanged<T> onPick,
  }) {
    return DropdownButtonFormField<T>(
      key: ValueKey('$label-$value-${options.length}'),
      initialValue: value,
      isExpanded: true,
      items: [
        DropdownMenuItem<T>(value: value is int ? 0 as T : '' as T, child: Text(placeholder, overflow: TextOverflow.ellipsis)),
        for (final option in options)
          if (option.$1 != (value is int ? 0 : ''))
            DropdownMenuItem<T>(value: option.$1, child: Text(option.$2, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (next) {
        if (next == null) return;
        final empty = next is int ? next == 0 : next == '';
        if (empty) return;
        onPick(next);
      },
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFFAF9F7),
        border: _border(const Color(0xFFD5CBBC), 10),
        enabledBorder: _border(const Color(0xFFD5CBBC), 10),
      ),
      style: _text(size: 12),
    );
  }

  List<String> _placeNames(String kind) {
    String title(String value) => value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
    final names = <String>{
      ...InventoryStock.instance.places(title(kind)),
      ...?_masters[kind],
    };
    final list = names.toList()..sort();
    return list;
  }

  List<String> _facet(
    String? Function(InventoryPiece piece) pick, {
    bool category = false,
    bool product = false,
    bool design = false,
  }) {
    final values = <String>{};
    for (final piece in _atSource) {
      if (category && !_named(piece.category, _category)) continue;
      if (product && !_named(piece.product, _product)) continue;
      if (design && !_named(piece.design, _design)) continue;
      final name = pick(piece)?.trim() ?? '';
      if (name.isNotEmpty) values.add(name);
    }
    return values.toList()..sort();
  }

  void _applyType(TransferTypeOption type) {
    final ends = type.ends;
    final fromPlaces = ends == null ? const <String>[] : _placeNames(ends.$1);
    final toPlaces = ends == null ? const <String>[] : _placeNames(ends.$2);
    final from = fromPlaces.contains(_from) ? _from : (fromPlaces.isEmpty ? '' : fromPlaces.first);
    var to = toPlaces.contains(_to) ? _to : (toPlaces.isEmpty ? '' : toPlaces.first);
    if (ends != null && ends.$1 == ends.$2 && from == to && toPlaces.length > 1) {
      to = toPlaces.firstWhere((place) => place != from, orElse: () => to);
    }
    if (_selected.isNotEmpty && (_type?.id != type.id || _from != from)) {
      _confirmSource(type, from, to);
      return;
    }
    setState(() {
      _type = type;
      _from = from;
      _to = to;
      _shown = 60;
    });
  }

  void _setFrom(String value) {
    if (_type == null || value == _from) return;
    if (_selected.isNotEmpty) {
      _confirmSource(_type!, value, _to);
      return;
    }
    setState(() {
      _from = value;
      _shown = 60;
    });
  }

  void _resetForm() {
    _query.clear();
    setState(() {
      _type = null;
      _from = '';
      _to = '';
      _category = null;
      _product = null;
      _design = null;
      _purity = null;
      _date = DateTime.now();
      _selected.clear();
      _shown = 60;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
  }

  Widget _header() {
    return DecoratedBox(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _headLine))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Row(
          children: [
            IconButton(
              tooltip: AppStrings.home,
              onPressed: AppHaptics.press(() {
                unawaited(_stopScan());
                Navigator.of(context).maybePop();
              }),
              icon: const Icon(Icons.arrow_back, size: 21, color: _ink),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(AppStrings.stockTransfer, style: _text(size: 21, weight: FontWeight.w600, letterSpacing: -0.7)),
                  const SizedBox(height: 4),
                  Text(AppStrings.transferPath, style: _text(size: 10, color: const Color(0xFF787166))),
                ],
              ),
            ),
            IconButton(
              tooltip: AppStrings.moreActions,
              onPressed: AppHaptics.press(_menu),
              icon: const Icon(Icons.more_horiz, size: 21, color: _ink),
            ),
          ],
        ),
      ),
    );
  }

  Widget _routeCard() {
    final ends = _ends;
    final title = _type?.name ?? AppStrings.chooseTransferRoute;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFFF5EEDF),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFDDCBA5)),
      ),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              title.toUpperCase(),
              style: _text(size: 10, weight: FontWeight.w600, color: const Color(0xFF826537), letterSpacing: 0.4),
            ),
          ),
          Row(
            children: [
              Expanded(child: _placeLabel(ends == null ? AppStrings.fromDate : ends.$1, _from.isEmpty ? AppStrings.chooseSource : _from)),
              const Icon(Icons.arrow_right_alt, color: Color(0xFF917C53)),
              Expanded(child: _placeLabel(ends == null ? AppStrings.toDate : ends.$2, _to.isEmpty ? AppStrings.chooseDestination : _to)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _placeLabel(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: _text(size: 9, color: const Color(0xFF826537), letterSpacing: 0.4)),
        const SizedBox(height: 2),
        Text(value, style: _text(size: 14, weight: FontWeight.w700)),
      ],
    );
  }

  Widget _tabs(int selectedCount, int stockCount) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: const Color(0xFFEEEAE1), borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          _tab(AppStrings.allStock, stockCount, !_onlySelected, false),
          _tab(AppStrings.selectedScope, selectedCount, _onlySelected, true),
        ],
      ),
    );
  }

  Widget _tab(String label, int count, bool active, bool onlySelected) {
    return Expanded(
      child: Material(
        color: active ? AppColors.white : const Color(0x00000000),
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: AppHaptics.press(() => setState(() {
            _onlySelected = onlySelected;
            _shown = 60;
          })),
          child: Container(
            alignment: Alignment.center,
            constraints: const BoxConstraints(minHeight: 37),
            child: Text(
              '$label ($count)',
              style: _text(
                size: 11,
                weight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? const Color(0xFF71531E) : const Color(0xFF7C7059),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stockRow(InventoryPiece piece) {
    final on = _selected.contains(piece.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: on ? const Color(0xFFFAF5E9) : AppColors.white,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: AppHaptics.press(() => setState(() {
            if (on) {
              _selected.remove(piece.id);
            } else {
              _selected.add(piece.id);
            }
          })),
          child: Container(
            constraints: const BoxConstraints(minHeight: 74),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: on ? const Color(0xFFCBB17A) : const Color(0xFFE2DDD1)),
            ),
            child: Row(
              children: [
                IgnorePointer(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: Checkbox(value: on, activeColor: const Color(0xFF8A682C), onChanged: (_) {}),
                  ),
                ),
                const SizedBox(width: 10),
                _thumb(piece.name),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${piece.id} · ${piece.name}', style: _text(size: 13, weight: FontWeight.w700)),
                      Text(
                        '${AppStrings.grossWeight} ${InventoryCatalog.grams(piece.milligrams)} g\n${AppStrings.netWeight} ${InventoryCatalog.grams(piece.netMilligrams ?? 0)} g',
                        style: _text(size: 11, color: _muted, height: 1.35),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer(int count, int gross) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(top: BorderSide(color: Color(0xFFE3DDD1))),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text.rich(
                TextSpan(
                  style: _text(size: 12),
                  children: [
                    TextSpan(text: '$count', style: _text(size: 12, weight: FontWeight.w700)),
                    TextSpan(text: ' ${AppStrings.selectedScope.toLowerCase()}'),
                  ],
                ),
              ),
              const Spacer(),
              Text.rich(
                TextSpan(
                  style: _text(size: 12),
                  children: [
                    const TextSpan(text: 'Gross '),
                    TextSpan(text: InventoryCatalog.grams(gross), style: _text(size: 12, weight: FontWeight.w700)),
                    const TextSpan(text: ' g'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: AppHaptics.press(_sending ? null : () => _toggleScan(single: false)),
                  icon: Icon(_capturing && !_single ? Icons.pause : Icons.crop_free, size: 18),
                  label: Text(_capturing && !_single ? AppStrings.pause : AppStrings.scan),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFEEE5D1),
                    foregroundColor: const Color(0xFF85652C),
                    side: const BorderSide(color: Color(0xFFDFCEA9)),
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: AppHaptics.press(count == 0 || _sending ? null : _review),
                  icon: const Icon(Icons.arrow_forward, size: 18),
                  label: const Text(AppStrings.reviewTransfer),
                  style: FilledButton.styleFrom(
                    backgroundColor: _ink,
                    foregroundColor: AppColors.white,
                    disabledBackgroundColor: const Color(0xFFD9D4CB),
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(AppStrings.nothingMoves, textAlign: TextAlign.center, style: _text(size: 9, color: _note)),
        ],
      ),
    );
  }

  Widget _reviewRow(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE7DFD0)))),
      child: Row(
        children: [
          Expanded(child: Text(label, style: _text(size: 12, color: const Color(0xFF807254)))),
          Text(value, style: _text(size: 12, weight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _menuRow(String label, IconData icon, VoidCallback onTap) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: const Color(0xFF7B622F), size: 20),
      title: Text(label, style: _text(size: 13, weight: FontWeight.w600)),
      trailing: const Icon(Icons.chevron_right, color: Color(0xFF8F897B), size: 18),
      onTap: AppHaptics.press(onTap),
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
      width: 35,
      height: 39,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: const Color(0xFFF4EFE4), borderRadius: BorderRadius.circular(7)),
      child: Text(name.isEmpty ? '?' : name[0], style: _text(size: 14, weight: FontWeight.w700, color: _gold)),
    );
  }

  Widget _tag(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFEEE9DD),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: const Color(0xFFE3DAC6)),
      ),
      child: Text(label, style: _text(size: 9, color: const Color(0xFF837657), letterSpacing: 0.4)),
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

  Widget _secondary(String label, VoidCallback onPressed) {
    return OutlinedButton(
      onPressed: AppHaptics.press(onPressed),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF755722),
        backgroundColor: const Color(0xFFF2EEE4),
        side: const BorderSide(color: Color(0xFFE3D7BA)),
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(label),
    );
  }
}

class _TransferList extends StatefulWidget {
  const _TransferList({required this.api, required this.types});

  final StockTransferApi api;
  final List<TransferTypeOption> types;

  @override
  State<_TransferList> createState() => _TransferListState();
}

class _TransferListState extends State<_TransferList> {
  var _out = true;
  var _loading = true;
  var _busy = false;
  int? _typeId;
  String? _error;
  List<TransferRecord> _records = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _records = await widget.api.list(
        requestType: _out ? 'Out Request' : 'In Request',
        typeId: _typeId,
      );
    } catch (error) {
      _error = error.toString();
      _records = const [];
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _cancel(TransferRecord record) async {
    setState(() => _busy = true);
    try {
      final message = await widget.api.cancel(record.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message ?? AppStrings.transferUpdated)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
    if (mounted) await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _decide(TransferRecord record, List<TransferLine> lines, int status) async {
    setState(() => _busy = true);
    try {
      final message = await widget.api.decide(lines: lines, requestType: record.requestType, status: status);
      if (status == 1) {
        await widget.api.moveApproved(record: record, lines: lines);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message ?? AppStrings.transferUpdated)));
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
    if (mounted) {
      setState(() => _busy = false);
      await _load();
    }
  }

  void _open(TransferRecord record) {
    final picked = <int>{for (final line in record.lines) if (line.approveId > 0 && (line.status ?? 0) == 0) line.approveId};
    var status = 'pending';
    final incoming = record.requestType.toLowerCase().contains('in');
    final canAct = incoming || record.selfApproval;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFAF9F7),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(23))),
      builder: (context) {
        return SheetInset(
          child: StatefulBuilder(
          builder: (context, setSheet) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${record.typeName} · ${record.id}', style: _text(size: 16, weight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text('${record.from} → ${record.to}', style: _text(size: 12, color: const Color(0xFF6D6B66))),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final choice in ['all', 'pending', 'approved', 'rejected', 'lost'])
                        ChoiceChip(
                          label: Text(_statusLabel(choice), style: _text(size: 11)),
                          selected: status == choice,
                          onSelected: (_) => setSheet(() => status = choice),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final line in record.lines.where((line) => _shows(line, status)))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: picked.contains(line.approveId),
                      activeColor: const Color(0xFF8A682C),
                      onChanged: line.approveId <= 0
                          ? null
                          : (value) => setSheet(() {
                              if (value ?? false) {
                                picked.add(line.approveId);
                              } else {
                                picked.remove(line.approveId);
                              }
                            }),
                      title: Text('${line.itemCode} · ${line.name}', style: _text(size: 13, weight: FontWeight.w600)),
                      subtitle: Text(
                        [
                          if (line.gross.isNotEmpty) '${line.gross} g',
                          _statusLabel(_statusKey(line.status)),
                        ].join(' · '),
                        style: _text(size: 11),
                      ),
                    ),
                  if (canAct) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: AppHaptics.press(_busy
                                ? null
                                : () {
                                    final lines = record.lines.where((line) => picked.contains(line.approveId)).toList();
                                    if (lines.isEmpty) return;
                                    Navigator.pop(context);
                                    unawaited(_decide(record, lines, 1));
                                  }),
                            child: const Text(AppStrings.approve),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: AppHaptics.press(_busy
                                ? null
                                : () {
                                    final lines = record.lines.where((line) => picked.contains(line.approveId)).toList();
                                    if (lines.isEmpty) return;
                                    Navigator.pop(context);
                                    unawaited(_decide(record, lines, 2));
                                  }),
                            child: const Text(AppStrings.reject),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: AppHaptics.press(_busy
                          ? null
                          : () {
                              final lines = record.lines.where((line) => picked.contains(line.approveId)).toList();
                              if (lines.isEmpty) return;
                              Navigator.pop(context);
                              unawaited(_decide(record, lines, 3));
                            }),
                      child: const Text(AppStrings.lost),
                    ),
                  ],
                  if (record.pending > 0) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: AppHaptics.press(_busy
                          ? null
                          : () {
                              Navigator.pop(context);
                              unawaited(_cancel(record));
                            }),
                      child: const Text(AppStrings.cancelTransfer),
                    ),
                  ],
                ],
              ),
            );
          },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.82;
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(AppStrings.transferList, style: _text(size: 20, weight: FontWeight.w600)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _side(AppStrings.outgoing, _out, () => _switch(true))),
                const SizedBox(width: 8),
                Expanded(child: _side(AppStrings.incoming, !_out, () => _switch(false))),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.types.isNotEmpty) ...[
              DropdownButtonFormField<int>(
                key: ValueKey('${_out}_${_typeId ?? 0}'),
                initialValue: _typeId ?? 0,
                items: [
                  const DropdownMenuItem(value: 0, child: Text(AppStrings.transferType)),
                  for (final type in widget.types) DropdownMenuItem(value: type.id, child: Text(type.name)),
                ],
                onChanged: (value) {
                  setState(() => _typeId = value == null || value == 0 ? null : value);
                  unawaited(_load());
                },
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppColors.white,
                  border: _border(const Color(0xFFD5CBBC), 10),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Expanded(
              child: _loading
                  ? const SkeletonList(padding: EdgeInsets.zero)
                  : _error != null
                      ? Text(_error!, style: _text(size: 13, color: const Color(0xFF964A32)))
                      : _records.isEmpty
                          ? Text(AppStrings.transfersAppearHere, style: _text(size: 13, color: const Color(0xFF6D6B66)))
                          : ListView(
                              children: [
                                for (final record in _records)
                                  InkWell(
                                    onTap: AppHaptics.press(() => _open(record)),
                                    child: Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: AppColors.white,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: const Color(0xFFE3DDD1)),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('${record.typeName} · ${record.id}', style: _text(size: 14, weight: FontWeight.w700)),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${record.from} → ${record.to}\nP:${record.pending}  A:${record.approved}  R:${record.rejected}  L:${record.lost}',
                                            style: _text(size: 12, color: const Color(0xFF6D6B66), height: 1.4),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
            ),
          ],
        ),
      ),
    );
  }

  bool _shows(TransferLine line, String status) {
    return switch (status) {
      'pending' => line.status == null || line.status == 0,
      'approved' => line.status == 1,
      'rejected' => line.status == 2,
      'lost' => line.status == 3,
      _ => true,
    };
  }

  String _statusKey(int? status) {
    return switch (status) {
      1 => 'approved',
      2 => 'rejected',
      3 => 'lost',
      _ => 'pending',
    };
  }

  String _statusLabel(String key) {
    return switch (key) {
      'approved' => AppStrings.approve,
      'rejected' => AppStrings.reject,
      'lost' => AppStrings.lost,
      'pending' => AppStrings.pending,
      _ => 'All',
    };
  }

  void _switch(bool out) {
    if (_out == out) return;
    setState(() => _out = out);
    unawaited(_load());
  }

  Widget _side(String label, bool active, VoidCallback onTap) {
    return Material(
      color: active ? AppColors.white : const Color(0xFFEEEAE1),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: AppHaptics.press(onTap),
        child: Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minHeight: 40),
          child: Text(label, style: _text(size: 13, weight: FontWeight.w600)),
        ),
      ),
    );
  }
}

OutlineInputBorder _border(Color color, double radius) {
  return OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(radius)),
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
    fontFamilyFallback: const <String>[],
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
    decoration: TextDecoration.none,
  );
}
