import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:rfid_flutter_android/rfid_flutter_android.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_host.dart';
import '../../../../core/rfid/radar_dial.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/rfid/reader_power.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/rfid/scan_sound.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/sheet_inset.dart';
import '../../../../core/theme/app_typography.dart';
import '../../data/inventory_scan_store.dart';
import '../../data/inventory_stock.dart';
import '../../data/inventory_verification.dart';
import '../../domain/inventory_catalog.dart';
import '../../../../core/theme/app_haptics.dart';

enum _InvPage { scopes, setup, list, search, locate, details, save, saved }

class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key});

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  static const _surface = Color(0xFFFAF9F7);
  static const _line = Color(0xFFE4D7C4);
  static const _countFill = Color(0xFF262622);
  static const _track = Color(0xFFDCC180);

  _InvPage _page = _InvPage.scopes;
  String _mode = 'Display';
  String _scope = 'All labelled stock';
  var _loadingStock = true;
  var _uiQueued = false;
  StreamSubscription<List<RfidTagInfo>>? _tags;
  final Set<String> _categories = {};
  final Set<String> _products = {};
  final Set<String> _designs = {};
  final Set<String> _reads = {};
  final List<InventoryPiece> _unlabelled = [];
  String _status = 'ready';
  String _listTab = 'unmatched';
  String _query = '';
  String _searchQuery = '';
  int _limit = 20;
  bool _saved = false;
  bool _saving = false;
  String _note = '';
  bool _acknowledged = false;
  String? _ackError;
  String? _detailId;
  String? _searchId;
  _InvPage _detailBack = _InvPage.list;
  _InvPage _locateBack = _InvPage.list;
  int _signal = 0;
  int _searchPercent = 0;
  bool _searching = false;
  bool _multiSearching = false;
  bool _radarSearch = false;
  int _heading = 0;
  List<RadarHit> _radarHits = const [];
  StreamSubscription<RadarUpdate>? _radar;
  final Map<String, int> _signals = {};
  final Map<String, int> _percents = {};
  final Set<String> _found = {};
  Timer? _timer;
  final _scanStore = InventoryScanStore();
  InventoryScanSnapshot? _snapshot;
  final _noteController = TextEditingController();
  final _listQuery = TextEditingController();
  final _findQuery = TextEditingController();

  List<String> get _categoryOptions => InventoryStock.instance.categories;

  List<String> get _productOptions => InventoryStock.instance.products;

  List<String> get _designOptions => InventoryStock.instance.designs;

  @override
  void initState() {
    super.initState();
    unawaited(_loadStock());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tags?.cancel();
    _radar?.cancel();
    unawaited(RfidService.instance.stopIfRunning());
    unawaited(ScanSound.stopAll());
    _noteController.dispose();
    _listQuery.dispose();
    _findQuery.dispose();
    super.dispose();
  }

  List<InventoryPiece> get _expected => InventoryStock.instance.select(
    mode: _mode,
    scope: _scope,
    categoriesSelected: _categories,
    productsSelected: _products,
    designsSelected: _designs,
  );

  List<InventoryPiece> get _matched =>
      _expected.where((item) => _reads.contains(item.id)).toList();

  List<InventoryPiece> get _unmatched =>
      _expected.where((item) => !_reads.contains(item.id)).toList();

  int get _gross => _expected.fold(0, (sum, item) => sum + item.milligrams);

  int get _matchedGross =>
      _matched.fold(0, (sum, item) => sum + item.milligrams);

  String get _modeTitle => _mode == 'Exhibition'
      ? AppStrings.exhibition
      : 'Scan ${_mode.toLowerCase()}';

  void _pauseScan() {
    _timer?.cancel();
    _timer = null;
    if (_status == 'scanning' || _status == 'arming') {
      _status = 'paused';
      unawaited(RfidService.instance.stopInventory());
    }
    _searching = false;
    _multiSearching = false;
    _radarSearch = false;
    unawaited(RfidService.instance.stopRadar());
    unawaited(ScanSound.stopAll());
  }

  Future<void> _loadStock() async {
    await InventoryStock.instance.load();
    final snapshot = await _scanStore.load(AppSession.clientCode);
    if (!mounted) return;
    setState(() {
      _loadingStock = false;
      _snapshot = snapshot;
      _categories
        ..clear()
        ..addAll(_categoryOptions);
      _products
        ..clear()
        ..addAll(_productOptions);
      _designs
        ..clear()
        ..addAll(_designOptions);
    });
  }

  void _open(_InvPage page) {
    _pauseScan();
    setState(() => _page = page);
  }

  Future<void> _chooseMode(String mode) async {
    if (_loadingStock) {
      _toast(AppStrings.pleaseWaitItemsLoading);
      return;
    }
    if (!InventoryStock.instance.ready || InventoryStock.instance.pieces.isEmpty) {
      _toast(AppStrings.syncProductsFirst);
      return;
    }
    final places = InventoryStock.instance.places(mode);
    if (mode != 'Display' && places.isEmpty) {
      _toast(AppStrings.noScopeValues);
      return;
    }
    setState(() {
      _mode = mode;
      _scope = mode == 'Display' ? 'All labelled stock' : places.first;
      _page = _InvPage.setup;
      _saved = false;
      _categories
        ..clear()
        ..addAll(_categoryOptions);
      _products
        ..clear()
        ..addAll(_productOptions);
      _designs
        ..clear()
        ..addAll(_designOptions);
    });
  }

  Future<void> _ensureReader() async {
    _tags ??= RfidService.instance.tagStream.listen(_onTags);
  }

  void _queueUi() {
    if (_uiQueued) return;
    _uiQueued = true;
    Future<void>.delayed(const Duration(milliseconds: 80), () {
      _uiQueued = false;
      if (mounted) setState(() {});
    });
  }

  void _onRadar(RadarUpdate update) {
    if (!_radarSearch || !_multiSearching) return;
    final heading = update.heading;
    if (heading != null && (heading - _heading).abs() >= 2) _heading = heading;
    final hits = update.hits;
    if (hits != null) {
      _radarHits = hits;
      final expectedIds = _expected.map((item) => item.id).toSet();
      RadarHit? strongest;
      for (final hit in hits) {
        if (hit.value <= 0) continue;
        final id = InventoryStock.instance.match(hit.epc);
        if (id == null || !expectedIds.contains(id) || _reads.contains(id)) continue;
        final shown = hit.value.clamp(0, 100);
        final bars = barsFromPercent(shown);
        if (_found.add(id) || (_signals[id] ?? 0) != bars || (_percents[id] ?? -1) != shown) {
          _signals[id] = bars;
          _percents[id] = shown;
        }
        if (strongest == null || hit.value > strongest.value) strongest = hit;
      }
      if (strongest != null) unawaited(ScanSound.playForUnmatched('', strongest.value));
    }
    _queueUi();
  }

  void _onTags(List<RfidTagInfo> batch) {
    if (_status != 'scanning' && _status != 'arming' && !_searching && !_multiSearching) return;
    final expectedIds = _expected.map((item) => item.id).toSet();
    var stillOpen = expectedIds.difference(_reads).length;
    var changed = false;
    for (final tag in batch) {
      final id = _matchedId(tag);
      final bars = signalBars(tag.rssi);
      final percent = proximityPercent(tag.rssi);
      final target = _searching ? _piece(_searchId) : null;
      if (target != null && _hears(target, tag.epc, tag.tid)) {
        final next = signalBars(tag.rssi);
        final shown = (next * 10).clamp(0, 100);
        if (next != _signal || shown != _searchPercent) {
          _signal = next;
          _searchPercent = shown;
          changed = true;
        }
        unawaited(ScanSound.playForRssi(tag.rssi));
      }
      if (id != null && expectedIds.contains(id)) {
        if (_multiSearching && !_reads.contains(id)) {
          final next = signalBars(tag.rssi);
          final shown = (next * 10).clamp(0, 100);
          if (_found.add(id) || (_signals[id] ?? 0) != next || (_percents[id] ?? -1) != shown) {
            _signals[id] = next;
            _percents[id] = shown;
            changed = true;
          }
          unawaited(ScanSound.playForRssi(tag.rssi));
        } else if (!_multiSearching && (_signals[id] ?? 0) != bars) {
          _signals[id] = bars;
          changed = true;
        }
        if (_status == 'scanning' && !_searching && !_multiSearching && _reads.add(id)) {
          changed = true;
          stillOpen -= 1;
          if (!_multiSearching) unawaited(ScanSound.beep());
          if (stillOpen <= 0) {
            _status = 'paused';
            unawaited(RfidService.instance.stopInventory());
            unawaited(ScanSound.stopAll());
            _toast(AppStrings.allItemsMatchedScanStopped);
          }
        }
        if (_searchId == id && percent > 0 && (_signal != barsFromPercent(percent) || _searchPercent != percent)) {
          _signal = barsFromPercent(percent);
          _searchPercent = percent;
          changed = true;
        } else if (_searchId == id && percent < 0 && _signal != bars) {
          _signal = bars;
          changed = true;
        }
        continue;
      }
      if (id != null) continue;
      final epc = tag.epc.trim();
      if (epc.isEmpty || epc.toUpperCase().startsWith('0000') || _unlabelled.any((item) => item.epc == epc)) continue;
      _unlabelled.add(
        InventoryPiece(
          id: epc,
          category: null,
          product: 'Unlabelled tag',
          design: null,
          milligrams: 0,
          epc: epc,
          rfid: epc,
          weightKnown: false,
        ),
      );
      changed = true;
    }
    if (changed) {
      _saved = false;
      _queueUi();
    }
  }

  Future<void> _startScan() async {
    if (_status == 'arming') return;
    if (_loadingStock) {
      _stopSearchFlags();
      _toast(AppStrings.pleaseWaitItemsLoading);
      return;
    }
    if (_expected.isEmpty && !_searching) {
      _stopSearchFlags();
      _toast(AppStrings.noItemsInCurrentScope);
      return;
    }
    if (!_searching && !_multiSearching && _unmatched.isEmpty && _expected.isNotEmpty) {
      _toast(AppStrings.allItemsMatchedScanStopped);
      return;
    }
    setState(() => _status = 'arming');
    await _ensureReader();
    final blocked = await RfidService.instance.init();
    if (!mounted) return;
    if (blocked != null) {
      setState(() {
        _status = 'paused';
        _searching = false;
        _multiSearching = false;
      });
      _toast(blocked);
      return;
    }
    await RfidService.instance.stopIfRunning();
    await ReaderPower.apply(ReaderPower.inventory);
    final searching = _searching || _multiSearching;
    if (_multiSearching && Injection.ready && Injection.settings.radarEnabled) {
      _radar ??= RfidService.instance.radarStream.listen(_onRadar);
      await ScanSound.prepare();
      final radarError = await RfidService.instance.startRadar('');
      if (!mounted) return;
      if (radarError != null) {
        setState(() {
          _status = 'paused';
          _searching = false;
          _multiSearching = false;
          _radarSearch = false;
        });
        _toast(radarError);
        return;
      }
      setState(() {
        _status = 'scanning';
        _radarSearch = true;
        _radarHits = const [];
      });
      return;
    }
    _radarSearch = false;
    await RfidService.instance.setInventoryMode(searching ? kEpcInventoryMode : 1);
    if (searching) await ScanSound.prepare();
    final error = await RfidService.instance.startInventory();
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _status = 'paused';
        _searching = false;
        _multiSearching = false;
      });
      _toast(error);
      return;
    }
    setState(() => _status = 'scanning');
    unawaited(_beginScanSound());
  }

  Future<void> _beginScanSound() async {
    if (_searching || _multiSearching) {
      await ScanSound.prepare();
    } else {
      await ScanSound.startInventory();
    }
    if (!mounted || _status != 'scanning') await ScanSound.stopAll();
  }

  void _reset() {
    _timer?.cancel();
    unawaited(RfidService.instance.stopIfRunning());
    unawaited(ScanSound.stopAll());
    setState(() {
      _reads.clear();
      _unlabelled.clear();
      _status = 'ready';
      _saved = false;
      _saving = false;
      _note = '';
      _noteController.clear();
      _acknowledged = false;
      _ackError = null;
      _signal = 0;
      _searchPercent = 0;
      _signals.clear();
      _percents.clear();
      _found.clear();
      _searchId = null;
      _detailId = null;
      _page = _InvPage.setup;
    });
  }

  bool get _hasScanResult => _reads.isNotEmpty || _unlabelled.isNotEmpty;

  void _stopSearchFlags() {
    if (!_searching && !_multiSearching) return;
    setState(() {
      _searching = false;
      _multiSearching = false;
    });
  }

  String? _matchedId(RfidTagInfo tag) {
    final epc = tag.epc.trim();
    final tid = tag.tid.trim();
    if (epc.isNotEmpty && !epc.toUpperCase().startsWith('0000')) {
      final id = InventoryStock.instance.match(epc);
      if (id != null) return id;
    }
    if (tid.isEmpty) return null;
    return InventoryStock.instance.match(tid);
  }

  Set<String> _radarHighlights() {
    final marks = <String>{};
    for (final hit in _radarHits) {
      final epc = hit.epc.trim();
      if (epc.isEmpty) continue;
      final id = InventoryStock.instance.match(epc);
      if (id != null && _unmatched.any((item) => item.id == id)) {
        marks.add(epc.toLowerCase());
      }
    }
    return marks;
  }

  bool _hears(InventoryPiece item, String epc, String tid) {
    final heardEpc = epc.trim();
    final heard = <String>{
      if (heardEpc.isNotEmpty && !heardEpc.toUpperCase().startsWith('0000')) heardEpc.toUpperCase(),
      if (tid.trim().isNotEmpty) tid.trim().toUpperCase(),
    };
    final keys = <String>{
      item.id.toUpperCase(),
      if (item.rfid != null && item.rfid!.isNotEmpty) item.rfid!.trim().toUpperCase(),
      if (item.epc != null && item.epc!.isNotEmpty) item.epc!.trim().toUpperCase(),
      if (item.tid != null && item.tid!.isNotEmpty) item.tid!.trim().toUpperCase(),
    };
    if (heard.any(keys.contains)) return true;
    final epcId = heardEpc.isEmpty || heardEpc.toUpperCase().startsWith('0000') ? null : InventoryStock.instance.match(heardEpc);
    if (epcId == item.id) return true;
    return tid.trim().isNotEmpty && InventoryStock.instance.match(tid) == item.id;
  }

  void _openSave() {
    if (!_hasScanResult) {
      _toast(AppStrings.nothingToSave);
      return;
    }
    _open(_InvPage.save);
  }

  Future<void> _confirmSave() async {
    if (_saving) return;
    if (!_acknowledged) {
      setState(() => _ackError = AppStrings.ackRequired);
      return;
    }
    if (!_hasScanResult) {
      _toast(AppStrings.nothingToSave);
      return;
    }
    final clientCode = AppSession.clientCode;
    if (clientCode.isEmpty) {
      _toast(AppStrings.signInToSave);
      return;
    }
    setState(() => _saving = true);
    unawaited(RfidService.instance.stopIfRunning());
    final snapshot = _currentSnapshot();
    try {
      await _scanStore.save(snapshot);
      if (mounted) setState(() => _snapshot = snapshot);
    } catch (_) {}
    if (!mounted) return;
    try {
      await InventoryVerification().upload(
        clientCode: clientCode,
        items: _expected,
        reads: _reads,
        branchId: AppSession.branchId,
        branchName: AppSession.branchName,
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _note = _noteController.text.trim();
        _saved = true;
        _status = 'paused';
        _page = _InvPage.saved;
        _ackError = null;
      });
      _toast(AppStrings.reportUploaded);
    } on ServerException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast('$error');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _askReset() async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.resetCheckTitle),
        content: const Text(AppStrings.resetCheckBody),
        actions: [
          TextButton(
            onPressed: AppHaptics.press(() => Navigator.pop(context, false)),
            child: const Text(AppStrings.cancel),
          ),
          TextButton(
            onPressed: AppHaptics.press(() => Navigator.pop(context, true)),
            child: const Text(AppStrings.reset),
          ),
        ],
      ),
    );
    if (clear ?? false) _reset();
  }

  void _copyEpc(String value) {
    Clipboard.setData(ClipboardData(text: value));
    _toast(AppStrings.copied);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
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
                child: switch (_page) {
                  _InvPage.scopes => _scopes(),
                  _InvPage.setup => _setup(),
                  _InvPage.list => _list(),
                  _InvPage.search => _searchMany(),
                  _InvPage.locate => _locate(),
                  _InvPage.details => _details(),
                  _InvPage.save => _save(),
                  _InvPage.saved => _savedView(),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final (title, subtitle, back) = switch (_page) {
      _InvPage.scopes => (
        AppStrings.inventory,
        AppStrings.inventoryScope,
        null as VoidCallback?,
      ),
      _InvPage.setup => (_modeTitle, '${AppStrings.inventorySlash} / $_mode', () => _open(_InvPage.scopes)),
      _InvPage.list => (AppStrings.results, _scope, () => _open(_InvPage.setup)),
      _InvPage.search => (
        AppStrings.findUnmatched,
        _scope,
        () => _open(_InvPage.list),
      ),
      _InvPage.locate => (
        AppStrings.findJewelleryTitle,
        AppStrings.focusSelected,
        () => _open(_locateBack),
      ),
      _InvPage.details => (
        AppStrings.itemDetails,
        _scope,
        () => _open(_detailBack),
      ),
      _InvPage.save => (
        AppStrings.saveScanReport,
        _modeTitle,
        () => _open(_InvPage.setup),
      ),
      _InvPage.saved => (
        AppStrings.reportSaved,
        AppStrings.demonstrationResult,
        () => _open(_InvPage.setup),
      ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: AppHaptics.press(() {
              if (back == null) {
                Navigator.of(context).maybePop();
              } else {
                back();
              }
            }),
            icon: const Icon(Icons.arrow_back, size: 22),
            color: AppColors.charcoal,
            tooltip: AppStrings.home,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _text(size: 20, weight: FontWeight.w700)),
                Text(
                  subtitle,
                  style: _text(size: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          if (_page != _InvPage.scopes)
            IconButton(
              onPressed: AppHaptics.press(_askReset),
              icon: const Icon(Icons.more_horiz, size: 22),
              color: AppColors.charcoal,
            ),
        ],
      ),
    );
  }

  Widget _scopes() {
    const modes = [
      ('Display', Icons.grid_view_rounded, AppStrings.scanDisplay, AppStrings.scanDisplayHint),
      ('Counter', Icons.point_of_sale_outlined, AppStrings.scanCounter, AppStrings.scanCounterHint),
      ('Box', Icons.inventory_2_outlined, AppStrings.scanBox, AppStrings.scanBoxHint),
      ('Branch', Icons.storefront_outlined, AppStrings.scanBranch, AppStrings.scanBranchHint),
      ('Exhibition', Icons.diamond_outlined, AppStrings.exhibition, AppStrings.exhibitionHint),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      children: [
        Text(
          AppStrings.clearerStockCheck,
          style: _text(
            size: 12,
            weight: FontWeight.w700,
            color: AppColors.goldText,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          AppStrings.whereAreYouCounting,
          style: _text(size: 34, weight: FontWeight.w700, height: 1.05),
        ),
        const SizedBox(height: 12),
        Text(
          AppStrings.chooseAScope,
          style: _text(size: 16, color: AppColors.muted, height: 1.35),
        ),
        if (_loadingStock) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(color: AppColors.goldText, backgroundColor: Color(0xFFE8E0D2)),
          const SizedBox(height: 8),
          Text(AppStrings.startingReader, style: _text(size: 13, color: AppColors.muted)),
        ],
        if (_reads.isNotEmpty) ...[
          const SizedBox(height: 16),
          _card(
            onTap: () => _open(_InvPage.setup),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${AppStrings.continueCheck} · ${_mode.toLowerCase()}',
                        style: _text(size: 15, weight: FontWeight.w700),
                      ),
                      Text(
                        '${_matched.length} ${AppStrings.matchedOf} · ${_unmatched.length} ${AppStrings.notYetRead}',
                        style: _text(size: 13, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Color(0xFFC4B08A)),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        for (final mode in modes) ...[
          _card(
            onTap: () => _chooseMode(mode.$1),
            child: Row(
              children: [
                _symbol(mode.$2),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        mode.$3,
                        style: _text(size: 16, weight: FontWeight.w700),
                      ),
                      Text(
                        mode.$4,
                        style: _text(size: 14, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Color(0xFFC4B08A)),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 4),
        Row(
          children: [
            const Icon(Icons.check_circle_outline, size: 16, color: AppColors.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppStrings.oneWorkflow,
                style: _text(size: 14, color: AppColors.muted),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _setup() {
    final expected = _expected;
    final scanning = _status == 'scanning' || _status == 'arming';
    final hasReads = _reads.isNotEmpty || _unlabelled.isNotEmpty;
    final label = scanning
        ? AppStrings.pauseScan
        : hasReads
        ? AppStrings.resumeScan
        : AppStrings.startScan;
    final stateText = _status == 'arming'
        ? AppStrings.startingReader
        : scanning
        ? AppStrings.scanningNow
        : _saved
        ? AppStrings.reportSaved
        : hasReads
        ? AppStrings.scanPausedReview
        : AppStrings.readyToScan;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            children: [
              Row(
                children: [
                  _statusPill(stateText, live: scanning, review: hasReads),
                  const Spacer(),
                  if (_status == 'arming')
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.goldText),
                    )
                  else
                    _tag(AppStrings.localStock),
                ],
              ),
              const SizedBox(height: 14),
              _card(
                onTap: _pickScope,
                child: Row(
                  children: [
                    _symbol(_modeIcon),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${AppStrings.selectedScope} ${_mode.toLowerCase()}',
                            style: _text(size: 12, color: AppColors.muted),
                          ),
                          Text(
                            _scope,
                            style: _text(size: 16, weight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.expand_more, color: AppColors.muted),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _filterChip(AppStrings.category, _filterLabel(_categories, _categoryOptions), () => _openFilters('category')),
                  const SizedBox(width: 8),
                  _filterChip(AppStrings.product, _filterLabel(_products, _productOptions), () => _openFilters('product')),
                  const SizedBox(width: 8),
                  _filterChip(AppStrings.design, _filterLabel(_designs, _designOptions), () => _openFilters('design')),
                ],
              ),
              const SizedBox(height: 16),
              if (expected.isEmpty)
                _empty(
                  Icons.tune,
                  AppStrings.noStockInSelection,
                  AppStrings.changeFilters,
                  action: AppStrings.clearFilters,
                  onAction: _clearFilters,
                )
              else ...[
                _countCard(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _miniCount(
                        _unmatched.length,
                        AppStrings.unmatchedNotYetRead,
                        amber: true,
                        onTap: () => _openList('unmatched'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _miniCount(
                        _unlabelled.length,
                        AppStrings.unlabelledItems,
                        onTap: () => _openList('unlabelled'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.help_outline, size: 16, color: AppColors.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppStrings.notYetReadCaution,
                        style: _text(size: 13, color: AppColors.muted, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        _footer(
          primary: label,
          icon: scanning
              ? Icons.pause
              : hasReads
              ? Icons.play_arrow
              : Icons.document_scanner_outlined,
          enabled: expected.isNotEmpty,
          onPrimary: scanning ? () => setState(_pauseScan) : _startScan,
          tools: [
            _tool(Icons.filter_list, AppStrings.results, () => _openList('matched')),
            _tool(Icons.save_outlined, AppStrings.save, _openSave),
            _tool(Icons.mail_outline, AppStrings.email, _emailReport),
            _tool(Icons.replay, AppStrings.reset, _askReset, danger: true),
          ],
        ),
      ],
    );
  }

  Widget _countCard() {
    final expected = _expected.length;
    final matched = _matched.length;
    final fraction = expected == 0 ? 0.0 : matched / expected;
    final caption = _status == 'scanning'
        ? AppStrings.readingTagged
        : matched > 0
        ? AppStrings.scanPausedHint
        : AppStrings.readyWhenYouAre;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _countFill,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                AppStrings.matchedItems,
                style: _text(size: 13, color: const Color(0xFFD9D3C7)),
              ),
              const Spacer(),
              const Icon(Icons.document_scanner_outlined, color: Color(0xFFE6C477), size: 18),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$matched',
                style: _text(size: 40, weight: FontWeight.w700, color: AppColors.white, height: 1),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '/ $expected ${AppStrings.expected}',
                  style: _text(size: 14, color: const Color(0xFFC8C2B6)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(caption, style: _text(size: 13, color: const Color(0xFFC8C2B6))),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
              backgroundColor: const Color(0xFF3A3936),
              color: _track,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '${_unmatched.length} ${AppStrings.notYetRead}',
                style: _text(size: 12, color: const Color(0xFFC8C2B6)),
              ),
              const Spacer(),
              Text(
                _saved ? AppStrings.reportSaved : AppStrings.notSaved,
                style: _text(size: 12, color: const Color(0xFFC8C2B6)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _weightStat(AppStrings.systemGrossWeight, _gross)),
              const SizedBox(width: 10),
              Expanded(child: _weightStat(AppStrings.matchedGrossWeight, _matchedGross)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _weightStat(String label, int milligrams) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _text(size: 11, color: const Color(0xFFB7B1A6))),
        const SizedBox(height: 2),
        Text(
          '${InventoryCatalog.grams(milligrams)} g',
          style: _text(size: 14, weight: FontWeight.w700, color: AppColors.white),
        ),
      ],
    );
  }

  Widget _list() {
    final source = switch (_listTab) {
      'matched' => _matched,
      'unlabelled' => _unlabelled,
      _ => _unmatched,
    };
    final items = _filterQuery(source, _query);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Column(
            children: [
              if (_listTab != 'search') ...[
                _searchBox(
                  _listQuery,
                  AppStrings.searchItems,
                  (value) => setState(() {
                    _query = value;
                    _limit = 20;
                  }),
                ),
                const SizedBox(height: 12),
              ],
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _serialTab(AppStrings.matched, 'matched', _matched.length),
                    _serialTab(AppStrings.unmatched, 'unmatched', _unmatched.length),
                    _serialTab(AppStrings.unmatchSearch, 'search', _unmatched.length),
                    _serialTab(AppStrings.resumeScan, 'resume', _snapshot == null ? 0 : _snapshot!.reads.length),
                    _serialTab(AppStrings.unlabelled, 'unlabelled', _unlabelled.length),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _listTab == 'search'
              ? _searchMany()
              : _listTab == 'resume'
              ? _resumeBody()
              : items.isEmpty
              ? _empty(Icons.search, _emptyTitle(), _emptyBody())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  children: [
                    for (final item in items.take(_limit)) _resultRow(item),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '${math.min(_limit, items.length)} of ${items.length} items',
                        textAlign: TextAlign.center,
                        style: _text(size: 12, color: AppColors.muted),
                      ),
                    ),
                    if (items.length > _limit)
                      OutlinedButton(
                        onPressed: AppHaptics.press(() => setState(() => _limit += 20)),
                        child: const Text(AppStrings.showMoreItems),
                      ),
                    if (_listTab == 'unmatched' && _unmatched.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: OutlinedButton.icon(
                          onPressed: AppHaptics.press(() => setState(() => _listTab = 'search')),
                          icon: const Icon(Icons.search),
                          label: const Text(AppStrings.unmatchSearch),
                        ),
                      ),
                  ],
                ),
        ),
        if (_listTab != 'search')
          _footer(
            primary: AppStrings.backToScan,
            icon: Icons.arrow_back,
            onPrimary: () => _open(_InvPage.setup),
            tools: [
              _tool(Icons.save_outlined, AppStrings.save, _openSave),
              _tool(Icons.mail_outline, AppStrings.email, _emailReport),
              _tool(Icons.replay, AppStrings.reset, _askReset, danger: true),
            ],
          ),
      ],
    );
  }

  InventoryScanSnapshot _currentSnapshot() {
    final filtersAll = _categories.length == _categoryOptions.length &&
        _products.length == _productOptions.length &&
        _designs.length == _designOptions.length;
    return InventoryScanSnapshot(
      savedAt: DateTime.now(),
      clientCode: AppSession.clientCode,
      mode: _mode,
      scope: _scope,
      filtersAll: filtersAll,
      categories: _categories.toList(),
      products: _products.toList(),
      designs: _designs.toList(),
      reads: _reads.toList(),
      unlabelled: List<InventoryPiece>.of(_unlabelled),
      note: _noteController.text.trim(),
    );
  }

  Widget _resumeBody() {
    final snapshot = _snapshot;
    if (snapshot == null) {
      return _empty(Icons.history, AppStrings.resumeScan, AppStrings.noSavedScan);
    }
    final when = _savedWhen(snapshot.savedAt);
    final matched = snapshot.reads.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      children: [
        Text(AppStrings.savedScanOn, style: _text(size: 12, color: AppColors.muted)),
        const SizedBox(height: 4),
        Text(when, style: _text(size: 18, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('${snapshot.mode} · ${snapshot.scope}', style: _text(size: 13, color: AppColors.muted)),
        const SizedBox(height: 14),
        _summaryLine(AppStrings.matched, '$matched'),
        _summaryLine(AppStrings.unlabelled, '${snapshot.unlabelled.length}'),
        const SizedBox(height: 12),
        for (final item in _savedPieces(snapshot).take(40))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _card(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Row(
                children: [
                  _thumb(item),
                  const SizedBox(width: 10),
                  Expanded(child: _itemInfo(item)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: AppHaptics.press(_loadingStock ? null : _applyResume),
          icon: const Icon(Icons.play_arrow),
          label: Text(AppStrings.resumeScan),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.charcoal,
            minimumSize: const Size.fromHeight(52),
          ),
        ),
      ],
    );
  }

  List<InventoryPiece> _savedPieces(InventoryScanSnapshot snapshot) {
    final stock = InventoryStock.instance;
    final pieces = <InventoryPiece>[];
    for (final id in snapshot.reads) {
      final piece = stock.byId(id);
      if (piece != null) pieces.add(piece);
    }
    return pieces;
  }

  String _savedWhen(DateTime time) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '${time.day} ${months[time.month - 1]} ${time.year}  $hour:$minute';
  }

  Future<void> _applyResume() async {
    final snapshot = _snapshot;
    if (snapshot == null || _loadingStock) return;
    final places = InventoryStock.instance.places(snapshot.mode);
    final scope = snapshot.mode == 'Display' || places.contains(snapshot.scope)
        ? snapshot.scope
        : (places.isEmpty ? snapshot.scope : places.first);
    setState(() {
      _mode = snapshot.mode;
      _scope = scope;
      _categories
        ..clear()
        ..addAll(snapshot.filtersAll ? _categoryOptions : snapshot.categories.where(_categoryOptions.contains));
      _products
        ..clear()
        ..addAll(snapshot.filtersAll ? _productOptions : snapshot.products.where(_productOptions.contains));
      _designs
        ..clear()
        ..addAll(snapshot.filtersAll ? _designOptions : snapshot.designs.where(_designOptions.contains));
      if (_categories.isEmpty) _categories.addAll(_categoryOptions);
      if (_products.isEmpty) _products.addAll(_productOptions);
      if (_designs.isEmpty) _designs.addAll(_designOptions);
      _reads
        ..clear()
        ..addAll(snapshot.reads);
      _unlabelled
        ..clear()
        ..addAll(snapshot.unlabelled);
      _saved = true;
      _status = 'paused';
      _searching = false;
      _multiSearching = false;
      _page = _InvPage.setup;
      _listTab = 'matched';
    });
    _toast(AppStrings.previousScanRestored);
    await _startScan();
  }

  Widget _resultRow(InventoryPiece item) {
    final matched = _listTab == 'matched';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _card(
        padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: AppHaptics.press(() => _openDetails(item, _InvPage.list)),
                child: Row(
                  children: [
                    _thumb(item),
                    const SizedBox(width: 10),
                    Expanded(child: _itemInfo(item)),
                  ],
                ),
              ),
            ),
            if (!matched && (_percents[item.id] ?? 0) > 0) ...[
              const SizedBox(width: 6),
              _searchRange(_percents[item.id] ?? 0),
            ],
            if (matched)
              const Icon(Icons.check_circle, color: AppColors.statusReady, size: 22)
            else
              IconButton(
                tooltip: item.rfid == null ? AppStrings.rfidNotLinked : AppStrings.findThisItem,
                onPressed: AppHaptics.press(() {
                  if (item.rfid == null) {
                    _toast(AppStrings.rfidNotLinked);
                    return;
                  }
                  _openLocate(item, _InvPage.list);
                }),
                icon: Icon(
                  item.rfid == null ? Icons.help_outline : Icons.search,
                  color: AppColors.goldText,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _searchMany() {
    final items = _filterQuery(_unmatched, _searchQuery).toList();
    final order = <String, int>{for (var i = 0; i < items.length; i++) items[i].id: i};
    items.sort((a, b) {
      final aFound = _found.contains(a.id);
      final bFound = _found.contains(b.id);
      if (aFound != bFound) return aFound ? -1 : 1;
      final byRange = (_percents[b.id] ?? 0).compareTo(_percents[a.id] ?? 0);
      if (byRange != 0) return byRange;
      return (order[a.id] ?? 0).compareTo(order[b.id] ?? 0);
    });
    final responding = _unmatched.where((item) => (_signals[item.id] ?? 0) > 0).length;
    final radarOn = Injection.ready && Injection.settings.radarEnabled;
    return Column(
      children: [
        if (radarOn)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: RadarDial(
              hits: _radarHits,
              heading: _heading,
              scanning: _radarSearch && _multiSearching,
              highlights: _radarHighlights(),
              size: 210,
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            children: [
              Row(
                children: [
                  Expanded(child: _summaryStat(AppStrings.notYetReadInventory, '${_unmatched.length}')),
                  const SizedBox(width: 10),
                  Expanded(child: _summaryStat(AppStrings.searchResponses, '$responding')),
                ],
              ),
              const SizedBox(height: 12),
              _searchBox(
                _findQuery,
                AppStrings.rfidOrItem,
                (value) => setState(() => _searchQuery = value),
              ),
              const SizedBox(height: 12),
              for (final item in items.take(30))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _card(
                    padding: const EdgeInsets.fromLTRB(8, 5, 4, 5),
                    onTap: () {
                      _listTab = 'search';
                      _openLocate(item, _InvPage.list);
                    },
                    child: Row(
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -3),
                          child: _thumb(item),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: _searchIdentity(item)),
                        const SizedBox(width: 4),
                        _searchRange(_percents[item.id] ?? 0),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        _footer(
          primary: _multiSearching ? AppStrings.pauseSearch : AppStrings.startSearch,
          icon: _multiSearching ? Icons.pause : Icons.document_scanner_outlined,
          onPrimary: _toggleMultiSearch,
        ),
      ],
    );
  }

  void _toggleMultiSearch() {
    if (_multiSearching) {
      setState(_pauseScan);
      return;
    }
    setState(() => _multiSearching = true);
    unawaited(_startScan());
  }

  Widget _locate() {
    final item = _piece(_searchId);
    if (item == null) return _list();
    final shown = _searchPercent;
    final label = shown >= 75
        ? AppStrings.strongerSignal
        : _signal > 0
        ? AppStrings.signalDetected
        : AppStrings.noTargetResponse;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            children: [
              Row(
                children: [
                  _statusPill(
                    _status == 'arming'
                        ? AppStrings.startingReader
                        : _searching
                        ? AppStrings.listeningForTag
                        : AppStrings.searchPaused,
                    live: _searching || _status == 'arming',
                    review: !_searching,
                  ),
                  const Spacer(),
                  if (_status == 'arming')
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.goldText),
                    )
                  else
                    _tag(AppStrings.localStock),
                ],
              ),
              const SizedBox(height: 12),
              _card(
                onTap: () => _openDetails(item, _InvPage.locate),
                child: Row(
                  children: [
                    _thumb(item),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.name, style: _text(size: 16, weight: FontWeight.w700)),
                          Text(
                            '${item.id} · ${item.rfid ?? AppStrings.notLinked}',
                            style: _text(size: 13, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Color(0xFFC4B08A)),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 10; i++)
                    Container(
                      width: 10,
                      height: 21 + i * 5,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i < _signal
                            ? (shown > 0
                                ? _rangeColor(shown)
                                : (_signal >= 8 ? AppColors.statusReady : AppColors.goldText))
                            : const Color(0xFFE7E1D6),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '$shown%',
                textAlign: TextAlign.center,
                style: _text(
                  size: 22,
                  weight: FontWeight.w700,
                  color: shown > 0 ? _rangeColor(shown) : AppColors.charcoal,
                ),
              ),
              Text(label, textAlign: TextAlign.center, style: _text(size: 18, weight: FontWeight.w700)),
              Text(
                _signal > 0 ? AppStrings.moveSlowly : AppStrings.startSearchToLook,
                textAlign: TextAlign.center,
                style: _text(size: 13, color: AppColors.muted),
              ),
              const SizedBox(height: 16),
              Text(AppStrings.signalIsGuide, style: _text(size: 14, weight: FontWeight.w700)),
              Text(AppStrings.signalGuideBody, style: _text(size: 13, color: AppColors.muted, height: 1.35)),
              const SizedBox(height: 8),
              Text(AppStrings.checkIdentityBeforeMatch, style: _text(size: 13, color: AppColors.muted)),
            ],
          ),
        ),
        _footer(
          primary: _searching ? AppStrings.pauseSearch : AppStrings.startSearch,
          icon: _searching ? Icons.pause : Icons.search,
          onPrimary: () {
            if (_searching) {
              setState(_pauseScan);
              return;
            }
            setState(() => _searching = true);
            unawaited(_startScan());
          },
          secondary: AppStrings.locatedItem,
          onSecondary: _signal > 0
              ? () {
                  setState(() {
                    _reads.add(item.id);
                    _saved = false;
                    _searching = false;
                    _page = _InvPage.list;
                    _listTab = 'matched';
                  });
                }
              : null,
          note: AppStrings.searchDoesNotComplete,
        ),
      ],
    );
  }

  Widget _details() {
    final item = _piece(_detailId);
    if (item == null) return _list();
    final matched = _reads.contains(item.id);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            children: [
              Container(
                height: 160,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.chipSurface,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(Icons.diamond_outlined, size: 48, color: AppColors.goldText),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name, style: _text(size: 22, weight: FontWeight.w700)),
                        Text(
                          '${AppStrings.itemDetails} ${item.id}',
                          style: _text(size: 13, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  _tag(matched ? AppStrings.matched : AppStrings.notYetRead),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _plainWeight(
                      AppStrings.grossWeight,
                      item.weightKnown ? item.milligrams : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _plainWeight(AppStrings.netWeight, item.netMilligrams),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _field(AppStrings.category, item.category),
              _field(AppStrings.purity, item.purity),
              _field(AppStrings.design, item.design),
              _field(AppStrings.rfidCode, item.rfid ?? AppStrings.notLinked),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    AppStrings.electronicProductCode,
                    style: _text(size: 11, weight: FontWeight.w700, letterSpacing: 0.6),
                  ),
                  const Spacer(),
                  if (item.epc != null || item.rfid != null)
                    IconButton(
                      tooltip: AppStrings.copied,
                      onPressed: AppHaptics.press(() => _copyEpc(item.epc ?? item.rfid!)),
                      icon: const Icon(Icons.copy, size: 18),
                    ),
                ],
              ),
              Text(
                item.epc ?? item.rfid ?? AppStrings.notProvided,
                style: _text(size: 13, weight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Text(
                () {
                  final place = [
                    if ((item.counter ?? '').isNotEmpty) item.counter!,
                    if ((item.box ?? '').isNotEmpty) item.box!,
                    if ((item.branch ?? '').isNotEmpty) item.branch!,
                  ].join(' · ');
                  return place.isEmpty ? AppStrings.verifyPhysical : place;
                }(),
                style: _text(size: 13, color: AppColors.muted, height: 1.35),
              ),
            ],
          ),
        ),
        _footer(
          primary: matched
              ? AppStrings.backToResults
              : item.rfid == null
              ? AppStrings.rfidNotLinked
              : AppStrings.findThisItem,
          icon: matched
              ? Icons.arrow_back
              : item.rfid == null
              ? Icons.sell_outlined
              : Icons.search,
          onPrimary: () {
            if (matched || item.rfid == null) {
              if (item.rfid == null && !matched) _toast(AppStrings.rfidNotLinked);
              _open(_detailBack);
              return;
            }
            _openLocate(item, _InvPage.details);
          },
          note: AppStrings.verifyPhysical,
        ),
      ],
    );
  }

  Widget _save() {
    final outstanding = _unmatched.isNotEmpty;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            children: [
              Text(
                AppStrings.pauseReviewSave,
                style: _text(
                  size: 12,
                  weight: FontWeight.w700,
                  color: AppColors.goldText,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                AppStrings.keepAClearRecord,
                style: _text(size: 30, weight: FontWeight.w700, height: 1.1),
              ),
              const SizedBox(height: 8),
              Text(
                AppStrings.saveCheckLead,
                style: _text(size: 15, color: AppColors.muted, height: 1.35),
              ),
              const SizedBox(height: 16),
              _summaryLine(AppStrings.scopeLabel, _scope),
              _summaryLine(AppStrings.expectedItems, '${_expected.length}'),
              _summaryLine(AppStrings.matched, '${_matched.length}'),
              _summaryLine(AppStrings.notYetRead, '${_unmatched.length}'),
              _summaryLine(AppStrings.unlabelled, '${_unlabelled.length}'),
              if (outstanding) ...[
                const SizedBox(height: 12),
                Text(
                  '${_unmatched.length} ${AppStrings.unmatchedRemain}',
                  style: _text(size: 13, height: 1.35),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                '${AppStrings.reviewNote} ${AppStrings.optional}',
                style: _text(size: 12, weight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _noteController,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: AppStrings.addContext,
                  filled: true,
                  fillColor: AppColors.white,
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _acknowledged,
                onChanged: (value) => setState(() {
                  _acknowledged = value ?? false;
                  _ackError = null;
                }),
                title: Text(
                  AppStrings.reviewAck,
                  style: _text(size: 14),
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              if (_ackError != null)
                Text(_ackError!, style: _text(size: 13, color: AppColors.error)),
            ],
          ),
        ),
        _footer(
          primary: _saving
              ? AppStrings.pleaseWaitItemsLoading
              : outstanding
              ? AppStrings.saveWithExceptions
              : AppStrings.saveReport,
          icon: Icons.save_outlined,
          enabled: !_saving,
          onPrimary: _confirmSave,
          note: AppStrings.demoSaveNote,
        ),
      ],
    );
  }

  Widget _savedView() {
    final outstanding = _unmatched.length + _unlabelled.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      children: [
        const Icon(Icons.check_circle, size: 56, color: AppColors.statusReady),
        const SizedBox(height: 16),
        Text(
          AppStrings.nextStepClear,
          style: _text(
            size: 12,
            weight: FontWeight.w700,
            color: AppColors.goldText,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          AppStrings.checkReadyForReview,
          style: _text(size: 30, weight: FontWeight.w700, height: 1.1),
        ),
        const SizedBox(height: 8),
        Text(
          AppStrings.reportSavedLead,
          style: _text(size: 15, color: AppColors.muted, height: 1.35),
        ),
        const SizedBox(height: 16),
        _summaryLine(AppStrings.matched, '${_matched.length}'),
        _summaryLine(AppStrings.stillToReview, '$outstanding'),
        _summaryLine(
          AppStrings.reportStatus,
          outstanding == 0 ? AppStrings.allExpectedRead : AppStrings.exceptionsRecorded,
        ),
        if (_note.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(_note, style: _text(size: 14, height: 1.35)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: AppHaptics.press(() => _open(_InvPage.setup)),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.charcoal,
            minimumSize: const Size.fromHeight(52),
          ),
          child: const Text(AppStrings.backToScan),
        ),
      ],
    );
  }

  void _openList(String tab) {
    _pauseScan();
    setState(() {
      _listTab = tab;
      _limit = 20;
      _page = _InvPage.list;
    });
  }

  void _openDetails(InventoryPiece item, _InvPage from) {
    _pauseScan();
    setState(() {
      _detailId = item.id;
      _detailBack = from;
      _page = _InvPage.details;
    });
  }

  void _openLocate(InventoryPiece item, _InvPage from) {
    if (item.rfid == null) {
      _toast(AppStrings.rfidNotLinked);
      return;
    }
    _pauseScan();
    setState(() {
      _searchId = item.id;
      _locateBack = from;
      _searchPercent = _percents[item.id] ?? 0;
      _signal = _searchPercent > 0 ? barsFromPercent(_searchPercent) : (_signals[item.id] ?? 0);
      _page = _InvPage.locate;
    });
  }

  InventoryPiece? _piece(String? id) {
    if (id == null) return null;
    final stored = InventoryStock.instance.byId(id);
    if (stored != null) return stored;
    for (final item in [..._expected, ..._unlabelled]) {
      if (item.id == id) return item;
    }
    return null;
  }

  List<InventoryPiece> _filterQuery(List<InventoryPiece> items, String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return items;
    return items.where((item) {
      final haystack = [
        item.id,
        item.rfid,
        item.epc,
        item.product,
        item.design,
      ].whereType<String>().join(' ').toLowerCase();
      return haystack.contains(needle);
    }).toList();
  }

  String _emptyTitle() {
    if (_query.isNotEmpty) return AppStrings.noMatchingItems;
    return switch (_listTab) {
      'unmatched' => AppStrings.allExpectedItemsRead,
      'unlabelled' => AppStrings.noUnlabelled,
      _ => AppStrings.noMatchedYet,
    };
  }

  String _emptyBody() {
    if (_query.isNotEmpty) return AppStrings.tryItemCode;
    if (_listTab == 'unmatched') return AppStrings.reviewBeforeFinish;
    return AppStrings.continueScan;
  }

  String _filterLabel(Set<String> selected, List<String> all) {
    if (selected.length == all.length) return AppStrings.all;
    if (selected.length == 1) return selected.first;
    return '${selected.length} ${AppStrings.selectedScope.toLowerCase()}';
  }

  IconData get _modeIcon => switch (_mode) {
    'Counter' => Icons.point_of_sale_outlined,
    'Box' => Icons.inventory_2_outlined,
    'Branch' => Icons.storefront_outlined,
    'Exhibition' => Icons.diamond_outlined,
    _ => Icons.grid_view_rounded,
  };

  void _clearFilters() {
    setState(() {
      _categories
        ..clear()
        ..addAll(_categoryOptions);
      _products
        ..clear()
        ..addAll(_productOptions);
      _designs
        ..clear()
        ..addAll(_designOptions);
    });
  }

  Future<void> _pickScope() async {
    _pauseScan();
    setState(() {});
    final choices = InventoryStock.instance.places(_mode);
    if (choices.isEmpty) {
      _toast(AppStrings.noScopeValues);
      return;
    }
    var draft = _scope;
    if (!mounted) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _surface,
      builder: (context) {
        return SheetInset(
          child: StatefulBuilder(
          builder: (context, setSheet) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${AppStrings.chooseScopeTitle} ${_mode.toLowerCase()}',
                    style: _text(size: 18, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(AppStrings.chooseLocation, style: _text(size: 13, color: AppColors.muted)),
                  const SizedBox(height: 8),
                  RadioGroup<String>(
                    groupValue: draft,
                    onChanged: (value) => setSheet(() => draft = value ?? draft),
                    child: Column(
                      children: [
                        for (final choice in choices)
                          RadioListTile<String>(
                            value: choice,
                            title: Text(choice),
                          ),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: AppHaptics.press(() => Navigator.pop(context, draft)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.charcoal,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: const Text(AppStrings.useThisScope),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppStrings.exampleLocations,
                    style: _text(size: 12, color: AppColors.muted),
                  ),
                ],
              ),
            );
          },
          ),
        );
      },
    );
    if (picked != null) {
      setState(() {
        _scope = picked;
        _saved = false;
      });
    }
  }

  Future<void> _openFilters(String tab) async {
    _pauseScan();
    setState(() {});
    final draftCategories = {..._categories};
    final draftProducts = {..._products};
    final draftDesigns = {..._designs};
    var current = tab;
    if (!mounted) return;
    final queryController = TextEditingController();
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      builder: (context) {
        return SheetInset(
          child: StatefulBuilder(
          builder: (context, setSheet) {
            final (label, options, selected) = switch (current) {
              'product' => (AppStrings.product, _productOptions, draftProducts),
              'design' => (AppStrings.design, _designOptions, draftDesigns),
              _ => (AppStrings.category, _categoryOptions, draftCategories),
            };
            final visible = options
                .where(
                  (option) => option.toLowerCase().contains(
                    queryController.text.toLowerCase(),
                  ),
                )
                .toList();
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(AppStrings.filterStock, style: _text(size: 18, weight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(AppStrings.chooseStockIncluded, style: _text(size: 13, color: AppColors.muted)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _sheetTab(AppStrings.category, current == 'category', () => setSheet(() {
                        current = 'category';
                        queryController.clear();
                      })),
                      _sheetTab(AppStrings.product, current == 'product', () => setSheet(() {
                        current = 'product';
                        queryController.clear();
                      })),
                      _sheetTab(AppStrings.design, current == 'design', () => setSheet(() {
                        current = 'design';
                        queryController.clear();
                      })),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: queryController,
                    decoration: InputDecoration(
                      hintText: label,
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: AppColors.white,
                    ),
                    onChanged: (_) => setSheet(() {}),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: AppHaptics.press(() => setSheet(() {
                        if (selected.length == options.length) {
                          selected.clear();
                        } else {
                          selected
                            ..clear()
                            ..addAll(options);
                        }
                      })),
                      child: const Text(AppStrings.selectAll),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final option in visible)
                          CheckboxListTile(
                            value: selected.contains(option),
                            title: Text(option),
                            controlAffinity: ListTileControlAffinity.leading,
                            onChanged: (value) => setSheet(() {
                              if (value ?? false) {
                                selected.add(option);
                              } else {
                                selected.remove(option);
                              }
                            }),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: AppHaptics.press(() => Navigator.pop(context, false)),
                          child: const Text(AppStrings.cancel),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: AppHaptics.press(() => Navigator.pop(context, true)),
                          style: FilledButton.styleFrom(backgroundColor: AppColors.charcoal),
                          child: const Text(AppStrings.applyFilters),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
          ),
        );
      },
    );
    queryController.dispose();
    if ((applied ?? false) && mounted) {
      setState(() {
        _categories
          ..clear()
          ..addAll(draftCategories);
        _products
          ..clear()
          ..addAll(draftProducts);
        _designs
          ..clear()
          ..addAll(draftDesigns);
        _saved = false;
      });
    }
  }

  Future<void> _emailReport() async {
    if (!_hasScanResult) {
      _toast(AppStrings.nothingToEmail);
      return;
    }
    final address = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.email),
        content: TextField(
          controller: address,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(hintText: AppStrings.enterEmailAddress),
        ),
        actions: [
          TextButton(
            onPressed: AppHaptics.press(() => Navigator.pop(context, false)),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: AppHaptics.press(() => Navigator.pop(context, true)),
            child: const Text(AppStrings.email),
          ),
        ],
      ),
    );
    final email = address.text.trim();
    address.dispose();
    if (send != true || !mounted) return;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _toast(AppStrings.invalidEmailAddress);
      return;
    }
    try {
      final bytes = await _reportPdf(email);
      await Printing.sharePdf(bytes: bytes, filename: 'inventory-report.pdf');
      if (!mounted) return;
      _toast(AppStrings.reportReadyToEmail);
    } catch (error) {
      if (!mounted) return;
      _toast('$error');
    }
  }

  Future<Uint8List> _reportPdf(String email) async {
    final document = pw.Document();
    pw.Widget line(String label, String value) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Text('$label: $value'),
    );
    document.addPage(
      pw.MultiPage(
        build: (context) => [
          pw.Text('Inventory report', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          line('To', email),
          line(AppStrings.scopeLabel, '$_mode · $_scope'),
          line(AppStrings.matched, '${_matched.length}'),
          line(AppStrings.notYetRead, '${_unmatched.length}'),
          line(AppStrings.unlabelled, '${_unlabelled.length}'),
          if (_noteController.text.trim().isNotEmpty) line(AppStrings.reviewNote, _noteController.text.trim()),
          pw.SizedBox(height: 12),
          pw.Text('Matched', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          for (final item in _matched.take(200))
            pw.Text('${item.id}  ${item.rfid ?? ''}  ${item.product ?? ''}'),
          pw.SizedBox(height: 8),
          pw.Text('Not yet read', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          for (final item in _unmatched.take(200))
            pw.Text('${item.id}  ${item.rfid ?? ''}  ${item.product ?? ''}'),
        ],
      ),
    );
    return document.save();
  }

  Widget _summaryStat(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _text(size: 12, color: AppColors.muted)),
          Text(value, style: _text(size: 22, weight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _summaryLine(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: _text(size: 14, color: AppColors.muted))),
          Text(value, style: _text(size: 14, weight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _plainWeight(String label, int? milligrams) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _text(size: 12, color: AppColors.muted)),
          Text(
            milligrams == null ? '—' : '${InventoryCatalog.grams(milligrams)} g',
            style: _text(size: 16, weight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, String? value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(label, style: _text(size: 14, color: AppColors.muted))),
          Text(value ?? AppStrings.notProvided, style: _text(size: 14, weight: FontWeight.w600)),
        ],
      ),
    );
  }

  String _picturePath(String raw) {
    var path = raw.trim();
    if (path.isEmpty || path.toLowerCase() == 'null') return '';
    final link = RegExp(r'https?://[^\s"<>\],]+').firstMatch(path);
    if (link != null) return link.group(0)!;
    path = path.split(RegExp(r'[,|]')).map((part) => part.trim()).firstWhere(
      (part) => part.isNotEmpty && part.toLowerCase() != 'null',
      orElse: () => '',
    );
    if (path.isEmpty) return '';
    if (path.startsWith('http://') || path.startsWith('https://') || path.startsWith('file://')) return path;
    if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) || path.startsWith('/storage/') || path.startsWith('/data/')) return path;
    final base = ApiHost.base.replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return path;
    if (path.startsWith('/')) return '$base$path';
    return '$base/$path';
  }

  Widget _searchIdentity(InventoryPiece item) {
    final product = (item.product ?? '').trim();
    final design = (item.design ?? '').trim();
    final showDesign = design.isNotEmpty;
    final epc = (item.epc ?? '').trim();
    final tag = epc.isNotEmpty ? epc : (item.rfid ?? '').trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (product.isNotEmpty)
          Text(product, maxLines: 1, overflow: TextOverflow.ellipsis, style: _text(size: 13, weight: FontWeight.w700)),
        if (showDesign)
          Text(design, maxLines: 1, overflow: TextOverflow.ellipsis, style: _text(size: 11, weight: FontWeight.w600, color: AppColors.goldText)),
        Text(item.id, maxLines: 1, overflow: TextOverflow.ellipsis, style: _text(size: 11, color: AppColors.muted)),
        Text(
          tag.isEmpty ? '—' : tag,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _text(size: 11, color: AppColors.muted),
        ),
      ],
    );
  }

  Widget _itemInfo(InventoryPiece item) {
    final weight = item.weightKnown
        ? '${InventoryCatalog.grams(item.milligrams)} g'
        : AppStrings.weightNotProvided;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(item.name, style: _text(size: 15, weight: FontWeight.w700)),
        Text(
          '${item.id} · $weight',
          style: _text(size: 12, color: AppColors.muted),
        ),
        Text(
          'RFID ${item.rfid ?? AppStrings.notLinked}',
          style: _text(size: 12, color: AppColors.muted),
        ),
        Text(item.design ?? AppStrings.notProvided, style: _text(size: 12, color: AppColors.goldText)),
      ],
    );
  }

  Widget _searchRange(int percent) {
    final lines = barsFromPercent(percent);
    const filled = Color(0xFF3D9A4A);
    const empty = Color(0xFFE7E2D8);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 10; i++)
          Container(
            width: 7,
            height: 8 + i * 2.4,
            margin: const EdgeInsets.only(left: 3),
            decoration: BoxDecoration(
              color: i < lines ? filled : empty,
              borderRadius: BorderRadius.circular(2.5),
            ),
          ),
        const SizedBox(width: 8),
        SizedBox(
          width: 38,
          child: Text(
            '$percent%',
            textAlign: TextAlign.left,
            style: _text(
              size: 13,
              weight: FontWeight.w700,
              color: percent > 0 ? filled : AppColors.charcoal,
            ),
          ),
        ),
      ],
    );
  }

  Color _rangeColor(int percent) {
    if (percent <= 0) return const Color(0xFFE7E1D6);
    if (percent <= 25) return const Color(0xFFE53935);
    if (percent <= 50) return const Color(0xFFF9A825);
    if (percent <= 75) return const Color(0xFF1E88E5);
    return const Color(0xFF43A047);
  }

  Widget _searchBox(
    TextEditingController controller,
    String hint,
    ValueChanged<String> onChanged,
  ) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: AppColors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _line),
        ),
      ),
    );
  }

  Widget _serialTab(String label, String value, int count) {
    final active = _listTab == value;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: TextButton(
        onPressed: AppHaptics.press(() => setState(() {
          if (_listTab == 'search' && value != 'search') _pauseScan();
          _listTab = value;
          _limit = 20;
        })),
        style: TextButton.styleFrom(
          backgroundColor: active ? AppColors.charcoal : AppColors.white,
          foregroundColor: active ? AppColors.white : AppColors.charcoal,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: _line),
          ),
        ),
        child: Text(
          '$label ($count)',
          style: _text(size: 12, weight: FontWeight.w600, color: active ? AppColors.white : AppColors.charcoal),
        ),
      ),
    );
  }

  Widget _sheetTab(String label, bool active, VoidCallback onTap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: TextButton(
          onPressed: AppHaptics.press(onTap),
          style: TextButton.styleFrom(
            backgroundColor: active ? AppColors.charcoal : AppColors.white,
            foregroundColor: active ? AppColors.white : AppColors.charcoal,
          ),
          child: Text(label, style: _text(size: 12, color: active ? AppColors.white : AppColors.charcoal)),
        ),
      ),
    );
  }

  Widget _statusPill(String label, {required bool live, required bool review}) {
    final color = live
        ? AppColors.statusReady
        : review
        ? AppColors.goldText
        : AppColors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(label, style: _text(size: 12, weight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  Widget _tag(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1EBDF),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: _text(size: 10, weight: FontWeight.w700, color: AppColors.goldText, letterSpacing: 0.4),
      ),
    );
  }

  Widget _filterChip(String label, String value, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: AppColors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: _line),
        ),
        child: InkWell(
          onTap: AppHaptics.press(onTap),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: _text(size: 11, color: AppColors.muted)),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _text(size: 13, weight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniCount(int count, String label, {bool amber = false, required VoidCallback onTap}) {
    return Material(
      color: amber ? const Color(0xFFF8F1E3) : AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _line),
      ),
      child: InkWell(
        onTap: AppHaptics.press(onTap),
        borderRadius: BorderRadius.circular(14),
          child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$count', style: _text(size: 22, weight: FontWeight.w700)),
              Text(label, style: _text(size: 12, color: AppColors.muted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(
    IconData icon,
    String title,
    String body, {
    String? action,
    VoidCallback? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Icon(icon, color: AppColors.goldText, size: 28),
          const SizedBox(height: 8),
          Text(title, style: _text(size: 16, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(body, textAlign: TextAlign.center, style: _text(size: 13, color: AppColors.muted)),
          if (action != null)
            TextButton(onPressed: AppHaptics.press(onAction), child: Text(action)),
        ],
      ),
    );
  }

  Widget _footer({
    required String primary,
    required IconData icon,
    required VoidCallback onPrimary,
    bool enabled = true,
    String? secondary,
    VoidCallback? onSecondary,
    String? note,
    List<Widget>? tools,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(top: BorderSide(color: _line)),
      ),
      child: Column(
        children: [
          FilledButton.icon(
            onPressed: AppHaptics.press(enabled ? onPrimary : null),
            icon: Icon(icon, size: 18),
            label: Text(primary),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.charcoal,
              minimumSize: const Size.fromHeight(AppTypography.mainActionHeight),
            ),
          ),
          if (secondary != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: AppHaptics.press(onSecondary),
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: Text(secondary),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
          ],
          if (tools != null) ...[
            const SizedBox(height: 8),
            Row(children: tools),
          ],
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(note, textAlign: TextAlign.center, style: _text(size: 11, color: AppColors.muted)),
          ],
        ],
      ),
    );
  }

  Widget _tool(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool enabled = true,
    bool danger = false,
  }) {
    final color = danger ? AppColors.error : AppColors.charcoal;
    return Expanded(
      child: TextButton(
        onPressed: AppHaptics.press(enabled ? onTap : null),
        child: Column(
          children: [
            Icon(icon, size: 18, color: enabled ? color : AppColors.muted),
            Text(label, style: _text(size: 11, color: enabled ? color : AppColors.muted)),
          ],
        ),
      ),
    );
  }

  Widget _card({
    required Widget child,
    VoidCallback? onTap,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  }) {
    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _line),
      ),
      child: InkWell(
        onTap: AppHaptics.press(onTap),
        borderRadius: BorderRadius.circular(16),
        child: Padding(padding: padding, child: child),
      ),
    );
  }

  Widget _symbol(IconData icon) {
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.chipSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 22, color: AppColors.goldText),
    );
  }

  Widget _thumb(InventoryPiece item) {
    final letter = item.name.trim().isEmpty ? 'G' : item.name.characters.first.toUpperCase();
    final fallback = Text(letter, style: _text(size: 16, weight: FontWeight.w700, color: AppColors.goldText));
    final path = _picturePath(item.image ?? '');
    Widget picture = fallback;
    if (path.startsWith('http')) {
      picture = Image.network(
        path,
        fit: BoxFit.cover,
        width: 44,
        height: 44,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (path.isNotEmpty) {
      picture = Image.file(
        File(path),
        fit: BoxFit.cover,
        width: 44,
        height: 44,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 44,
        height: 44,
        color: AppColors.chipSurface,
        alignment: Alignment.center,
        child: picture,
      ),
    );
  }
}

TextStyle _text({
  required double size,
  FontWeight weight = FontWeight.w400,
  Color color = AppColors.charcoal,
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
