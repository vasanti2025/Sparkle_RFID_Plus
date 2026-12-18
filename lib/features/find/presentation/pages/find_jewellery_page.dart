import 'dart:async';

import 'package:flutter/material.dart';
import 'package:rfid_flutter_android/rfid_flutter_android.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/rfid/radar_dial.dart';
import '../../../../core/rfid/reader_power.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/rfid/scan_sound.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/sheet_inset.dart';
import '../../../inventory/data/inventory_stock.dart';
import '../../../inventory/domain/inventory_catalog.dart';
import '../../../../core/theme/app_haptics.dart';

enum _FindStep { ask, searching, verify }

Future<void> showFindJewellery(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFFFAF9F7),
    barrierColor: const Color(0x70151410),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(23)),
    ),
    builder: (context) => const SheetInset(child: _FindJewellerySheet()),
  );
}

class _FindJewellerySheet extends StatefulWidget {
  const _FindJewellerySheet();

  @override
  State<_FindJewellerySheet> createState() => _FindJewellerySheetState();
}

class _FindJewellerySheetState extends State<_FindJewellerySheet> {
  static const _ink = Color(0xFF20201E);
  static const _muted = Color(0xFF6D6B66);
  static const _pill = Color(0xFFEFEBE2);
  static const _pillInk = Color(0xFF706247);
  static const _bar = Color(0xFFDCD7CA);
  static const _barOn = Color(0xFFB08630);
  static const _barFound = Color(0xFF35724D);
  static const _symbolFill = Color(0xFFEDE6D6);
  static const _symbolInk = Color(0xFF87652A);
  static const _fieldLine = Color(0xFFDCD8D0);

  final _target = TextEditingController();
  var _step = _FindStep.ask;
  var _error = '';
  var _strong = false;
  var _arming = false;
  var _bars = 0;
  var _heard = false;
  var _useRadar = false;
  var _heading = 0;
  var _radarEpc = '';
  InventoryPiece? _piece;
  List<RadarHit> _hits = const [];
  StreamSubscription<List<RfidTagInfo>>? _tags;
  StreamSubscription<RadarUpdate>? _radar;

  @override
  void dispose() {
    _tags?.cancel();
    _radar?.cancel();
    unawaited(RfidService.instance.stopIfRunning());
    unawaited(ScanSound.stopAll());
    _target.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  Future<void> _start() async {
    final value = _target.text.trim();
    if (value.isEmpty) {
      setState(() => _error = AppStrings.chooseTargetFirst);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = '';
      _arming = true;
    });
    await InventoryStock.instance.load();
    if (!mounted) return;
    final piece = _stockPiece(value);
    final radarOn = Injection.ready && Injection.settings.radarEnabled;
    if (piece == null) {
      setState(() {
        _arming = false;
        _useRadar = false;
        _heard = false;
        _piece = null;
        _step = _FindStep.ask;
        _error = AppStrings.itemNotInLabelledStock;
      });
      return;
    }
    setState(() {
      _error = '';
      _strong = false;
      _bars = 0;
      _heard = false;
      _arming = true;
      _piece = piece;
      _useRadar = radarOn;
      _hits = const [];
      _radarEpc = _epcOf(piece);
      _step = _FindStep.searching;
    });
    final blocked = await RfidService.instance.init();
    if (!mounted) return;
    if (blocked != null) {
      setState(() {
        _arming = false;
        _useRadar = false;
        _step = _FindStep.ask;
        _error = blocked;
      });
      return;
    }
    await RfidService.instance.stopIfRunning();
    await ReaderPower.apply(ReaderPower.search);
    if (radarOn) {
      _radar ??= RfidService.instance.radarStream.listen(_onRadar);
      final radarError = await RfidService.instance.startRadar(_radarEpc);
      if (!mounted) return;
      setState(() {
        _arming = false;
        _useRadar = true;
        _error = radarError ?? '';
      });
      return;
    }
    await RfidService.instance.setInventoryMode(kEpcInventoryMode);
    unawaited(ScanSound.prepare());
    _tags ??= RfidService.instance.tagStream.listen(_onFindTags);
    final error = await RfidService.instance.startInventory();
    if (!mounted) return;
    setState(() => _arming = false);
    if (error != null) {
      unawaited(ScanSound.stopAll());
      setState(() {
        _step = _FindStep.ask;
        _error = error;
      });
    }
  }

  InventoryPiece? _stockPiece(String typed) {
    final id = InventoryStock.instance.match(typed);
    if (id == null) return null;
    return InventoryStock.instance.byId(id);
  }

  String _epcOf(InventoryPiece piece) {
    final epc = piece.epc?.trim() ?? '';
    if (epc.isNotEmpty) return epc;
    final rfid = piece.rfid?.trim() ?? '';
    if (rfid.isNotEmpty) return rfid;
    return piece.id;
  }

  bool _isStockItem(String reported) {
    final piece = _piece;
    if (piece == null) return false;
    final value = reported.trim().toLowerCase();
    if (value.isEmpty) return false;
    if (value == _radarEpc.toLowerCase() ||
        value == piece.id.toLowerCase() ||
        value == (piece.rfid ?? '').toLowerCase() ||
        value == (piece.epc ?? '').toLowerCase() ||
        value == (piece.tid ?? '').toLowerCase()) {
      return true;
    }
    final id = InventoryStock.instance.match(reported);
    return id != null && id == piece.id;
  }

  void _onRadar(RadarUpdate update) {
    if (!mounted || !_useRadar) return;
    var changed = false;
    final heading = update.heading;
    if (heading != null && (heading - _heading).abs() >= 4) {
      _heading = heading;
      changed = true;
    }
    final hits = update.hits;
    if (hits != null) {
      final matched = [for (final item in hits) if (_isStockItem(item.epc)) item];
      _hits = matched;
      changed = true;
      RadarHit? hit;
      for (final item in matched) {
        if (hit == null || item.value > hit.value) hit = item;
      }
      if (hit != null && hit.value > 0) {
        final strong = hit.value >= 80;
        if (!_heard || _strong != strong) {
          _heard = true;
          _strong = strong;
          unawaited(ScanSound.playForUnmatched('', hit.value));
        } else {
          _heard = true;
        }
      }
    }
    if (changed) setState(() => _arming = false);
  }

  void _onFindTags(List<RfidTagInfo> batch) {
    final target = _target.text.trim().toLowerCase();
    if (target.isEmpty) return;
    for (final tag in batch) {
      final id = InventoryStock.instance.match(tag.epc.isNotEmpty ? tag.epc : tag.tid);
      final piece = id == null ? null : InventoryStock.instance.byId(id);
      final epc = tag.epc.toLowerCase();
      final hit = epc == target ||
          (piece != null &&
              (piece.id.toLowerCase() == target ||
                  (piece.rfid ?? '').toLowerCase() == target ||
                  (piece.epc ?? '').toLowerCase() == target));
      if (!hit || !_isStockItem(tag.epc.isNotEmpty ? tag.epc : tag.tid)) continue;
      unawaited(ScanSound.playForRssi(tag.rssi));
      final bars = signalBars(tag.rssi);
      if (!mounted) return;
      setState(() {
        _arming = false;
        _heard = true;
        _bars = bars;
        _strong = bars >= 8;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_step) {
      _FindStep.ask => AppStrings.findJewelleryTitle,
      _FindStep.searching => AppStrings.searchingForItem,
      _FindStep.verify => AppStrings.verifyJewellery,
    };
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SingleChildScrollView(
      child: Padding(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 24 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: _text(size: 20, weight: FontWeight.w600, letterSpacing: -0.6),
                ),
              ),
              _CloseButton(onPressed: _close),
            ],
          ),
          if (_step == _FindStep.ask) _ask(),
          if (_step == _FindStep.searching) _searching(),
          if (_step == _FindStep.verify) _verify(),
        ],
      ),
      ),
    );
  }

  Widget _ask() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _pillTag(AppStrings.localStock),
        Text(
          AppStrings.chooseProductOrTag,
          style: _text(size: 13, color: _muted, height: 1.65),
        ),
        const SizedBox(height: 18),
        Text(
          AppStrings.productCodeOrEpc,
          style: _text(size: 12, weight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _target,
          autofocus: true,
          style: _text(size: 16),
          cursorColor: _ink,
          onChanged: (_) {
            if (_error.isNotEmpty) setState(() => _error = '');
          },
          decoration: InputDecoration(
            hintText: AppStrings.enterProductOrEpc,
            hintStyle: _text(size: 16, color: const Color(0xFF9A958C)),
            filled: true,
            fillColor: AppColors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
            border: _fieldBorder(_fieldLine),
            enabledBorder: _fieldBorder(_fieldLine),
            focusedBorder: _fieldBorder(const Color(0xFF94702E)),
          ),
        ),
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _error,
            style: _text(size: 12, color: const Color(0xFFA22D32), height: 1.5),
          ),
        ],
        const SizedBox(height: 16),
        _primary(AppStrings.startSearch, _start, icon: Icons.search),
        const SizedBox(height: 12),
        Text(
          AppStrings.signalGuidesSearch,
          style: _text(size: 11, color: const Color(0xFF797366), height: 1.7),
        ),
      ],
    );
  }

  bool get _radarOn => _useRadar || (Injection.ready && Injection.settings.radarEnabled);

  Widget _searching() {
    final active = _bars;
    final color = _strong ? _barFound : _barOn;
    final showRadar = _radarOn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _pillTag(_arming ? AppStrings.startingReader : AppStrings.listeningForTag),
        Text.rich(
          TextSpan(
            style: _text(size: 13, color: _muted, height: 1.65),
            children: [
              const TextSpan(text: '${AppStrings.targetLabel}: '),
              TextSpan(
                text: _target.text.trim(),
                style: _text(size: 13, weight: FontWeight.w700, height: 1.65),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (showRadar)
          RadarDial(
            hits: _hits,
            heading: _heading,
            scanning: true,
            target: _radarEpc,
            size: 240,
          )
        else if (_heard)
          SizedBox(
            height: 72,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 10; i++)
                  Container(
                    width: 14,
                    height: 22 + i * 5.0,
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    decoration: BoxDecoration(
                      color: i < active ? color : _bar,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
          ),
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_error, textAlign: TextAlign.center, style: _text(size: 12, color: const Color(0xFFA22D32), height: 1.5)),
        ],
        const SizedBox(height: 12),
        if (_heard)
          Text(
            _strong ? AppStrings.strongerTargetSignal : AppStrings.targetSignalDetected,
            textAlign: TextAlign.center,
            style: _text(size: 12, color: _muted),
          ),
        const SizedBox(height: 16),
        if (_arming)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(color: Color(0xFFB08630), backgroundColor: Color(0xFFE8E0D2)),
          ),
        TextButton(
          onPressed: AppHaptics.press(_heard
              ? () {
                  unawaited(ScanSound.stopAll());
                  setState(() => _step = _FindStep.verify);
                }
              : null),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF716044),
            minimumSize: const Size.fromHeight(48),
            textStyle: _text(size: 12, weight: FontWeight.w600, color: const Color(0xFF716044)),
          ),
          child: const Text(AppStrings.locatedTheItem),
        ),
        Text(
          AppStrings.signalCaution,
          style: _text(size: 11, color: const Color(0xFF797366), height: 1.7),
        ),
      ],
    );
  }

  Widget _verify() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 62,
            height: 62,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _symbolFill,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(Icons.check_circle_outline, size: 29, color: _symbolInk),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          AppStrings.verifyPieceNote,
          style: _text(size: 13, color: _muted, height: 1.65),
        ),
        const SizedBox(height: 20),
        _primary(AppStrings.done, _close),
      ],
    );
  }

  Widget _pillTag(String label) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 6, bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: _pill,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label, style: _text(size: 10, color: _pillInk)),
      ),
    );
  }

  Widget _primary(String label, VoidCallback onPressed, {IconData? icon}) {
    final style = FilledButton.styleFrom(
      backgroundColor: _ink,
      foregroundColor: AppColors.white,
      elevation: 0,
      minimumSize: const Size.fromHeight(56),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      textStyle: _text(size: 15, weight: FontWeight.w600, color: AppColors.white),
    );
    if (icon == null) {
      return FilledButton(onPressed: AppHaptics.press(onPressed), style: style, child: Text(label));
    }
    return FilledButton.icon(
      onPressed: AppHaptics.press(onPressed),
      style: style,
      icon: Icon(icon, size: 19),
      label: Text(label),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: AppHaptics.press(onPressed),
      tooltip: AppStrings.cancel,
      icon: const Icon(Icons.close, size: 20, color: Color(0xFF20201E)),
      style: IconButton.styleFrom(
        fixedSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: const BorderSide(color: Color(0xFFB18332), width: 1.5),
      ),
    );
  }
}

OutlineInputBorder _fieldBorder(Color color) {
  return OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(12)),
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
