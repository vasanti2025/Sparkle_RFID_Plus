import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class BluetoothPrinterDevice {
  const BluetoothPrinterDevice({required this.name, required this.address});

  final String name;
  final String address;
}

class BluetoothPrinter {
  BluetoothPrinter._();

  static const _channel = MethodChannel('com.loyalstring.sparkle_rfid_plus/bluetooth_printer');

  static Future<void> ensurePermission() async {
    final connect = await Permission.bluetoothConnect.request();
    if (connect.isGranted || connect.isLimited) return;
    final legacy = await Permission.bluetooth.request();
    if (legacy.isGranted || connect.isGranted) return;
    throw StateError('Please grant Bluetooth permissions');
  }

  static Future<List<BluetoothPrinterDevice>> bondedDevices() async {
    await ensurePermission();
    final raw = await _channel.invokeMethod<List<dynamic>>('bondedDevices');
    return [
      for (final entry in raw ?? const [])
        if (entry is Map)
          BluetoothPrinterDevice(
            name: '${entry['name'] ?? 'Unknown'}',
            address: '${entry['address'] ?? ''}',
          ),
    ].where((device) => device.address.isNotEmpty).toList();
  }

  static Future<String> connect(String address) async {
    await ensurePermission();
    final message = await _channel.invokeMethod<String>('connect', {'address': address});
    return message ?? 'Bluetooth printer connected';
  }

  static Future<String> printLines(List<Map<String, Object?>> lines) async {
    final message = await _channel.invokeMethod<String>('print', {'lines': lines});
    return message ?? 'Printed successfully';
  }

  static Future<void> disconnect() async {
    await _channel.invokeMethod<void>('disconnect');
  }
}
