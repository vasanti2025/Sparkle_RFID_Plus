import 'package:flutter/material.dart';

import '../locale/oq_text.dart';
import '../theme/app_haptics.dart';
import '../theme/sheet_inset.dart';
import 'rfid_ble_tray.dart';
import 'rfid_service.dart';

/// Opens the Bluetooth list so a tray can be chosen and connected.
Future<bool> showTrayConnectSheet(BuildContext context) async {
  final connected = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) => const SheetInset(child: TrayConnectSheet()),
  );
  return connected == true;
}

class TrayConnectSheet extends StatefulWidget {
  const TrayConnectSheet({super.key});

  @override
  State<TrayConnectSheet> createState() => _TrayConnectSheetState();
}

class _TrayConnectSheetState extends State<TrayConnectSheet> {
  List<TrayBtDevice> _devices = const [];
  var _looking = true;
  String? _note;
  String? _connecting;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _looking = true;
      _note = null;
      _devices = const [];
    });
    final on = await RfidService.instance.bluetoothOn();
    if (!mounted) return;
    if (!on) {
      setState(() {
        _looking = false;
        _note = 'Turn Bluetooth on, then look again.';
      });
      return;
    }
    final devices = await RfidService.instance.trayDevices();
    if (!mounted) return;
    setState(() {
      _looking = false;
      _devices = devices;
      if (devices.isEmpty) _note = 'No Bluetooth devices found.';
    });
  }

  Future<void> _connect(TrayBtDevice device) async {
    if (_connecting != null) return;
    setState(() => _connecting = device.address);
    final ok = await RfidService.instance.connectTray(device);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _connecting = null;
      _note = 'Could not connect to ${device.name}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return oqDirection(Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(color: const Color(0xFFE3DDD1), borderRadius: BorderRadius.circular(4)),
            ),
          ),
          const SizedBox(height: 14),
          Text(tr('Bluetooth tray'), style: _trayText(size: 18, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            tr('Choose the tray. A tray used before connects on its own when Bluetooth is on.'),
            style: _trayText(size: 12, color: const Color(0xFF6D6B66), height: 1.4),
          ),
          const SizedBox(height: 12),
          if (_looking)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_devices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(_note ?? '', style: _trayText(size: 13, color: const Color(0xFF6D6B66))),
            )
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.42),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _devices.length,
                separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFE8E3D9)),
                itemBuilder: (context, index) {
                  final device = _devices[index];
                  final busy = _connecting == device.address;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.bluetooth, color: Color(0xFF967431)),
                    title: Text(device.name, style: _trayText(size: 14, weight: FontWeight.w600)),
                    subtitle: Text(device.address, style: _trayText(size: 12, color: const Color(0xFF6D6B66))),
                    trailing: busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.chevron_right, color: Color(0xFF6D6B66)),
                    onTap: AppHaptics.press(_connecting == null ? () => _connect(device) : null),
                  );
                },
              ),
            ),
          if (_note != null && _devices.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_note!, style: _trayText(size: 12, color: const Color(0xFF8A3B2C))),
            ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: AppHaptics.press(_looking || _connecting != null ? null : _load),
            child: Text(tr('Look again'), style: _trayText(size: 13, weight: FontWeight.w600, color: const Color(0xFF967431))),
          ),
        ],
      ),
    ));
  }
}

TextStyle _trayText({
  required double size,
  FontWeight weight = FontWeight.w400,
  Color color = const Color(0xFF20201F),
  double? height,
}) {
  return TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Noto Sans Devanagari', 'Noto Sans Arabic', 'Noto Naskh Arabic', 'Roboto'],
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    decoration: TextDecoration.none,
  );
}
