import 'package:shared_preferences/shared_preferences.dart';

import 'rfid_service.dart';

/// Reader power saved per screen. Product uses the same key as the product scan button.
class ReaderPower {
  ReaderPower._();

  static const product = 'product_count';
  static const inventory = 'inventory_count';
  static const search = 'search_count';
  static const quotation = 'quotation_count';
  static const order = 'orders_count';
  static const transfer = 'stock_transfer_count';

  static const defaults = <String, int>{
    product: 5,
    inventory: 30,
    search: 30,
    quotation: 10,
    order: 10,
    transfer: 10,
  };

  static int clamp(int value) => value < 1 ? 1 : (value > 30 ? 30 : value);

  static Future<int> read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    if (key == product) {
      return clamp(prefs.getInt('bulk_scan_power') ?? prefs.getInt(product) ?? defaults[product]!);
    }
    return clamp(prefs.getInt(key) ?? defaults[key] ?? 5);
  }

  static Future<Map<String, int>> readAll() async {
    return {
      for (final key in defaults.keys) key: await read(key),
    };
  }

  static Future<void> write(String key, int value) async {
    final power = clamp(value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(key, power);
    if (key == product) await prefs.setInt('bulk_scan_power', power);
    await RfidService.instance.setPower(power);
  }

  static Future<void> apply(String key) async {
    await RfidService.instance.setPower(await read(key));
  }
}
