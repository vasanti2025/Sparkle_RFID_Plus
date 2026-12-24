import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:rfid_flutter_android/rfid_flutter_android.dart';

import 'rfid_ble_tray.dart';

/// Chainway inventory mode for LED tags. The Dart enum only lists EPC modes,
/// but the Android plugin accepts this value.
const int kLedTagInventoryMode = 14;

const int kEpcInventoryMode = 0;

class RadarHit {
  const RadarHit({required this.epc, required this.angle, required this.value});

  final String epc;
  final int angle;
  final int value;
}

class RadarUpdate {
  const RadarUpdate({this.hits, this.heading});

  final List<RadarHit>? hits;
  final int? heading;
}

class RfidService {
  RfidService._();

  static final RfidService instance = RfidService._();

  static const MethodChannel _uart = MethodChannel('rfid_flutter_android/uart');

  bool _ready = false;
  bool _usingTray = false;
  Future<String?>? _opening;
  int _bank = kEpcInventoryMode;
  int _power = 5;
  final _tray = RfidBleTray();
  final _tags = StreamController<List<RfidTagInfo>>.broadcast();
  final _radar = StreamController<RadarUpdate>.broadcast();
  StreamSubscription<List<RfidTagInfo>>? _uartTags;
  StreamSubscription<List<RfidTagInfo>>? _trayTags;
  StreamSubscription<dynamic>? _radarEvents;

  bool get isSupported => Platform.isAndroid;

  bool get isReady => _ready || _usingTray;

  bool get trayConnected => _usingTray && _tray.connected;

  /// Attach a tray Android already shows as connected, so quotation scan can use it.
  Future<bool> useConnectedTray() async {
    if (!isSupported) return false;
    _listenTags();
    final attached = await _tray.attachIfConnected();
    if (attached) _usingTray = true;
    return attached;
  }

  RfidWithUart get _reader => RfidWithUart.instance;

  Stream<RfidKeyEvent> get keyDownStream => DeviceManager.instance.keyDownEventStream;

  void _listenTags() {
    _uartTags ??= _reader.rfidTagStream.listen(_tags.add);
    _trayTags ??= _tray.tags.listen(_tags.add);
  }

  /// [preferTray] connects a paired Bluetooth tray before the handheld reader.
  /// Quotation scan uses this so a connected tray reads the tags.
  Future<String?> init({bool preferTray = false}) {
    final current = _opening;
    if (current != null) return current;
    final next = _open(preferTray: preferTray);
    _opening = next;
    return next.whenComplete(() {
      if (identical(_opening, next)) _opening = null;
    });
  }

  Future<String?> _open({required bool preferTray}) async {
    if (!isSupported) {
      return 'This RFID reader runs on Android handhelds only.';
    }
    _listenTags();
    // Scan to Display uses the handheld reader. Start that first so a Bluetooth
    // attempt cannot block it. The tray is only the fallback when no handheld exists.
    if (_ready && !preferTray) return null;
    if (!preferTray) {
      var result = await _reader.init();
      if (!result.isEffective) result = await _reader.init();
      if (result.isEffective) {
        _ready = true;
        _usingTray = false;
        return null;
      }
    }
    _usingTray = await _tray.attachIfConnected();
    if (!_usingTray) {
      _usingTray = preferTray ? await _tray.attachSaved() : await _tray.attachPaired();
    }
    if (_usingTray || _ready) return null;
    if (_tray.needsPermission) {
      return 'Allow Bluetooth permission, then scan again.';
    }
    if (preferTray) return 'Connect the Bluetooth tray, then scan again.';
    return 'RFID init failed';
  }

  Future<void> stopIfRunning() async {
    if (!isSupported) return;
    if (_usingTray) await _tray.stop();
    await stopRadar();
    if (!_ready) return;
    final running = await _reader.isInventorying();
    if (running.data == true) {
      await _reader.stopInventory();
    }
  }

  /// Reads one nearby tag in EPC mode. Used by quotation scan.
  Future<({String? error, String? epc})> readOneEpc() async {
    final blocked = await _requireReady();
    if (blocked != null) return (error: blocked, epc: null);
    await stopIfRunning();
    final modeError = await setInventoryMode(kEpcInventoryMode);
    if (modeError != null) return (error: modeError, epc: null);
    final result = await singleInventory();
    final epc = result.tag?.epc.trim() ?? '';
    if (epc.isEmpty) {
      return (error: result.error ?? 'No tag found', epc: null);
    }
    return (error: null, epc: epc);
  }

  Future<String?> setInventoryMode(int bank) async {
    _bank = bank;
    if (_usingTray) {
      final ok = await _tray.setInventoryMode(bank);
      if (ok) return null;
    }
    final blocked = await _requireReady();
    if (blocked != null) return _usingTray ? null : blocked;
    try {
      final ok = await _uart.invokeMethod<bool>('setInventoryMode', {
        'inventoryBank': bank,
        'offset': 0,
        'length': 0,
      });
      if (ok != true) return _usingTray ? null : 'Could not set inventory mode';
      return null;
    } on PlatformException catch (error) {
      return _usingTray ? null : error.message ?? error.code;
    }
  }

  Future<({String? error, String label})> readInventoryMode() async {
    final blocked = await _requireReady();
    if (blocked != null) return (error: blocked, label: '');
    try {
      final raw = await _uart.invokeMethod<dynamic>('getInventoryMode');
      if (raw is! Map) return (error: 'Could not read inventory mode', label: '');
      final bank = raw['inventoryBank'];
      return (error: null, label: inventoryModeLabel(bank));
    } on PlatformException catch (error) {
      return (error: error.message ?? error.code, label: '');
    }
  }

  Stream<List<RfidTagInfo>> get tagStream {
    _listenTags();
    return _tags.stream;
  }

  Stream<RadarUpdate> get radarStream {
    _listenRadar();
    return _radar.stream;
  }

  void _listenRadar() {
    if (!Platform.isAndroid || _radarEvents != null) return;
    _radarEvents = const EventChannel('rfid_flutter_android/radarEvent').receiveBroadcastStream().listen((event) {
      if (event is! Map) return;
      final kind = '${event['kind'] ?? ''}';
      if (kind == 'angle') {
        final heading = int.tryParse('${event['angle'] ?? ''}');
        if (heading == null) return;
        _radar.add(RadarUpdate(heading: heading));
        return;
      }
      if (kind != 'tags') return;
      final raw = event['tags'];
      final hits = <RadarHit>[];
      if (raw is List) {
        for (final row in raw) {
          if (row is! Map) continue;
          hits.add(
            RadarHit(
              epc: '${row['epc'] ?? ''}'.trim(),
              angle: int.tryParse('${row['angle'] ?? ''}') ?? 0,
              value: int.tryParse('${row['value'] ?? ''}') ?? 0,
            ),
          );
        }
      }
      _radar.add(RadarUpdate(hits: hits));
    }, onError: (_) {});
  }

  /// Starts the reader radar briefly. False means this handheld has no radar.
  Future<bool> radarSupported() async {
    if (!isSupported) return false;
    final blocked = await init();
    if (blocked != null || !_ready) return false;
    try {
      return await _uart.invokeMethod<bool>('radarSupported') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// [epc] empty follows every nearby tag. A value follows that one tag.
  Future<String?> startRadar(String epc) async {
    _listenRadar();
    final blocked = await _requireReady();
    if (blocked != null) return blocked;
    try {
      final ok = await _uart.invokeMethod<bool>('startRadar', {'epc': epc.trim()});
      if (ok != true) return 'This device does not support radar';
      return null;
    } on PlatformException catch (error) {
      return error.message ?? 'This device does not support radar';
    }
  }

  Future<void> stopRadar() async {
    if (!isSupported || !_ready) return;
    try {
      await _uart.invokeMethod<bool>('stopRadar');
    } on PlatformException {
      // Radar was not running.
    }
  }

  Future<bool> bluetoothOn() => _tray.bluetoothOn();

  Future<List<TrayBtDevice>> trayDevices() => _tray.scanDevices();

  Future<bool> connectTray(TrayBtDevice device) async {
    final ok = await _tray.connectDevice(device);
    if (ok) _usingTray = true;
    return ok;
  }

  Future<String?> startInventory({List<RfidFilter>? filters, bool unique = false}) async {
    _listenTags();
    final trayReady = _usingTray ||
        await _tray.attachIfConnected() ||
        (!_ready && await _tray.attachPaired());
    if (trayReady) {
      _usingTray = true;
      await _tray.setInventoryMode(_bank);
      await _tray.setPower(_power);
      if (await _tray.start()) return null;
      if (!_ready) {
        return 'Could not start the Bluetooth tray. Keep it connected and scan again.';
      }
      _usingTray = false;
    }
    final blocked = await _requireReady();
    if (blocked != null) return blocked;
    final result = await _reader.startInventory(
      filters: filters,
      inventoryParam: RfidInventoryParam(unique: unique),
    );
    if (!result.isEffective) return result.error ?? 'Start scan failed';
    return null;
  }

  Future<String?> stopInventory() async {
    if (_usingTray) await _tray.stop();
    if (!_ready) return _usingTray ? null : await _requireReady();
    final result = await _reader.stopInventory();
    if (!result.isEffective && !_usingTray) return result.error ?? 'Stop scan failed';
    return null;
  }

  Future<({String? error, RfidTagInfo? tag})> singleInventory({
    List<RfidFilter>? filters,
  }) async {
    final blocked = await _requireReady();
    if (blocked != null) return (error: blocked, tag: null);
    final result = await _reader.singleInventory(filters: filters);
    if (!result.result || result.data == null) {
      return (error: result.error ?? 'No tag found', tag: null);
    }
    return (error: null, tag: result.data);
  }

  Future<({String? error, String? data})> readData({
    required RfidBank bank,
    required int offset,
    required int length,
    required String password,
    RfidFilter? filter,
  }) async {
    final blocked = await _requireReady();
    if (blocked != null) return (error: blocked, data: null);
    final result = await _reader.readData(
      filter: filter,
      bank: bank,
      offset: offset,
      length: length,
      password: password,
    );
    if (!result.result || result.data == null) {
      return (error: result.error ?? 'Read failed', data: null);
    }
    return (error: null, data: result.data);
  }

  Future<String?> writeData({
    required RfidBank bank,
    required int offset,
    required int length,
    required String password,
    required String data,
    RfidFilter? filter,
  }) async {
    final blocked = await _requireReady();
    if (blocked != null) return blocked;
    final result = await _reader.writeData(
      filter: filter,
      bank: bank,
      offset: offset,
      length: length,
      password: password,
      data: data,
    );
    if (!result.isEffective) return result.error ?? 'Write failed';
    return null;
  }

  Future<String?> lockTag({
    required String password,
    required List<RfidLockBank> banks,
    required RfidLockMode mode,
    RfidFilter? filter,
  }) async {
    final blocked = await _requireReady();
    if (blocked != null) return blocked;
    final result = await _reader.lockTag(
      filter: filter,
      password: password,
      lockBanks: banks,
      lockMode: mode,
    );
    if (!result.isEffective) return result.error ?? 'Lock failed';
    return null;
  }

  Future<String?> killTag({
    required String password,
    RfidFilter? filter,
  }) async {
    final blocked = await _requireReady();
    if (blocked != null) return blocked;
    final result = await _reader.killTag(filter: filter, password: password);
    if (!result.isEffective) return result.error ?? 'Kill failed';
    return null;
  }

  Future<String?> setPower(int power) async {
    _power = power;
    if (_usingTray) {
      final ok = await _tray.setPower(power);
      if (ok || !_ready) return ok ? null : 'Set power failed';
    }
    final blocked = await _requireReady();
    if (blocked != null) return blocked;
    final result = await _reader.setPower(power);
    if (!result.isEffective) return result.error ?? 'Set power failed';
    return null;
  }

  Future<({String? error, int? power})> getPower() async {
    final blocked = await _requireReady();
    if (blocked != null) return (error: blocked, power: null);
    final result = await _reader.getPower();
    if (!result.result || result.data == null) {
      return (error: result.error ?? 'Get power failed', power: null);
    }
    return (error: null, power: result.data);
  }

  Future<String?> setFrequency(RfidFrequency frequency) async {
    final blocked = await _requireReady();
    if (blocked != null) return blocked;
    final result = await _reader.setFrequency(frequency);
    if (!result.isEffective) return result.error ?? 'Set frequency failed';
    return null;
  }

  Future<({String? error, RfidFrequency? frequency})> getFrequency() async {
    final blocked = await _requireReady();
    if (blocked != null) return (error: blocked, frequency: null);
    final result = await _reader.getFrequency();
    if (!result.result || result.data == null) {
      return (error: result.error ?? 'Get frequency failed', frequency: null);
    }
    return (error: null, frequency: result.data);
  }

  Future<({String? error, String? version})> firmwareVersion() async {
    final blocked = await _requireReady();
    if (blocked != null) return (error: blocked, version: null);
    final result = await _reader.getUhfFirmwareVersion();
    if (!result.result) {
      return (error: result.error ?? 'Firmware read failed', version: null);
    }
    return (error: null, version: result.data);
  }

  Future<({String? error, int? temperature})> temperature() async {
    final blocked = await _requireReady();
    if (blocked != null) return (error: blocked, temperature: null);
    final result = await _reader.getUhfTemperature();
    if (!result.result || result.data == null) {
      return (error: result.error ?? 'Temperature read failed', temperature: null);
    }
    return (error: null, temperature: result.data);
  }

  Future<String?> _requireReady() async {
    final error = await init();
    if (error != null) return error;
    return null;
  }
}

/// Listens for the handheld scan trigger while a screen is open.
class RfidTrigger {
  StreamSubscription<RfidKeyEvent>? _keys;

  void attach(Future<void> Function() onScan) {
    if (!RfidService.instance.isSupported) return;
    unawaited(RfidService.instance.init());
    _keys = RfidService.instance.keyDownStream.listen((event) {
      if (isScanKey(event)) unawaited(onScan());
    });
  }

  void detach() {
    _keys?.cancel();
    _keys = null;
  }
}

String inventoryModeLabel(Object? bank) {
  return switch (bank) {
    kEpcInventoryMode => 'EPC',
    1 => 'EPC + TID',
    2 => 'EPC + TID + USER',
    kLedTagInventoryMode => 'LED tag',
    15 => 'Temperature tag',
    _ => 'Mode $bank',
  };
}

List<RfidFilter>? epcFilter(String raw) {
  final data = raw.trim();
  if (data.isEmpty) return null;
  return [
    RfidFilter(
      enabled: true,
      bank: RfidBank.epc,
      offset: 32,
      length: data.length * 4,
      data: data,
    ),
  ];
}

bool isHex(String value) {
  return RegExp(r'^[0-9A-Fa-f]*$').hasMatch(value);
}

const scanKeyCodes = <int>{
  139,
  280,
  291,
  293,
  294,
  311,
  312,
  313,
  315,
  591,
  593,
  594,
};

bool isScanKey(RfidKeyEvent event) => scanKeyCodes.contains(event.keyCode);

/// Reads every tag in range, then stops when the tray goes quiet.
///
/// EPC + TID inventory reports tags one after another. The radio stays on
/// long enough for the rest of the tags to arrive, instead of stopping
/// after the first one.
class RfidTrayScan {
  StreamSubscription<List<RfidTagInfo>>? _tags;
  Timer? _idle;
  Timer? _max;
  var _session = 0;
  var _fast = false;

  /// [fast] is the order scan: stop shortly after the last new tag instead of
  /// holding the radio for several seconds. Quotation keeps the longer read.
  /// [preferTray] connects the Bluetooth tray before the handheld reader.
  Future<({String? error, List<String> codes, List<List<String>> tags})> collect({
    void Function(int count)? onCount,
    bool fast = false,
    bool preferTray = false,
    int inventoryBank = 1,
  }) async {
    final session = ++_session;
    _fast = fast;
    final service = RfidService.instance;
    final blocked = await service.init(preferTray: preferTray);
    if (blocked != null) {
      return (error: blocked, codes: const <String>[], tags: const <List<String>>[]);
    }
    await service.stopIfRunning();
    await service.setInventoryMode(inventoryBank);

    final codes = <String>{};
    final reads = <List<String>>[];
    final done = Completer<void>();
    final started = DateTime.now();
    var seenTags = 0;
    final seenKeys = <String>{};
    _tags = service.tagStream.listen((tags) {
      if (session != _session) return;
      var added = false;
      for (final tag in tags) {
        final epc = tag.epc.trim();
        final tid = tag.tid.trim();
        final known = (epc.isNotEmpty && seenKeys.contains(epc)) || (tid.isNotEmpty && seenKeys.contains(tid));
        final values = <String>[];
        for (final value in [epc, tid]) {
          if (value.isEmpty) continue;
          values.add(value);
          seenKeys.add(value);
          if (codes.add(value)) added = true;
        }
        if (values.isEmpty) continue;
        reads.add(values);
        if (!known) {
          seenTags++;
          _beep();
        }
      }
      if (!added) return;
      onCount?.call(seenTags);
      _armUntilQuiet(session, done, started, codes.isNotEmpty);
    });

    final startError = await service.startInventory(unique: true);
    if (session != _session) {
      return (error: null, codes: codes.toList(), tags: reads);
    }
    if (startError != null) {
      await _finish(session);
      return (error: startError, codes: const <String>[], tags: const <List<String>>[]);
    }
    _armUntilQuiet(session, done, started, codes.isNotEmpty);
    _max?.cancel();
    _max = Timer(_fast ? const Duration(seconds: 4) : const Duration(seconds: 8), () {
      if (session == _session && !done.isCompleted) done.complete();
    });
    await done.future;
    await _finish(session);
    return (error: null, codes: codes.toList(), tags: reads);
  }

  void _beep() {
    unawaited(() async {
      try {
        await DeviceManager.instance.playSound(1);
      } catch (_) {}
    }());
  }

  void cancel() {
    final session = ++_session;
    _idle?.cancel();
    _max?.cancel();
    unawaited(_finish(session));
  }

  /// Order scans stop 650ms after the last new tag. Other scans keep the
  /// radio on for at least 3s so a slower tray still collects every tag.
  void _armUntilQuiet(int session, Completer<void> done, DateTime started, bool hasTags) {
    final elapsed = DateTime.now().difference(started);
    final hold = _fast ? Duration.zero : const Duration(milliseconds: 3000);
    final empty = _fast ? const Duration(milliseconds: 700) : const Duration(milliseconds: 2000);
    final quiet = _fast ? const Duration(milliseconds: 650) : const Duration(milliseconds: 1200);
    final remain = (hasTags ? hold : empty) - elapsed;
    final wait = !hasTags
        ? (remain.isNegative ? Duration.zero : remain)
        : (remain > quiet ? remain : quiet);
    _idle?.cancel();
    _idle = Timer(wait, () {
      if (session == _session && !done.isCompleted) done.complete();
    });
  }

  Future<void> _finish(int session) async {
    _idle?.cancel();
    _max?.cancel();
    await _tags?.cancel();
    _tags = null;
    if (session != _session) return;
    await RfidService.instance.stopIfRunning();
  }
}
