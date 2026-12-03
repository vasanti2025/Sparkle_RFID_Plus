import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../domain/inventory_catalog.dart';

/// The latest inventory scan kept on this device. Save writes it, and Resume
/// scan reads it after the app has been closed.
class InventoryScanSnapshot {
  const InventoryScanSnapshot({
    required this.savedAt,
    required this.clientCode,
    required this.mode,
    required this.scope,
    required this.filtersAll,
    required this.categories,
    required this.products,
    required this.designs,
    required this.reads,
    required this.unlabelled,
    this.note = '',
  });

  final DateTime savedAt;
  final String clientCode;
  final String mode;
  final String scope;
  final bool filtersAll;
  final List<String> categories;
  final List<String> products;
  final List<String> designs;
  final List<String> reads;
  final List<InventoryPiece> unlabelled;
  final String note;

  Map<String, dynamic> toJson() {
    return {
      'savedAt': savedAt.toIso8601String(),
      'clientCode': clientCode,
      'mode': mode,
      'scope': scope,
      'filtersAll': filtersAll,
      'categories': categories,
      'products': products,
      'designs': designs,
      'reads': reads,
      'note': note,
      'unlabelled': [
        for (final item in unlabelled)
          {'id': item.id, 'epc': item.epc ?? item.id},
      ],
    };
  }

  static InventoryScanSnapshot? fromJson(Map<String, dynamic> json) {
    final savedAt = DateTime.tryParse('${json['savedAt'] ?? ''}') ?? DateTime.now();
    final reads = _strings(json['reads']);
    final unlabelled = <InventoryPiece>[];
    final rawTags = json['unlabelled'];
    if (rawTags is List) {
      for (final raw in rawTags) {
        if (raw is! Map) continue;
        final epc = '${raw['epc'] ?? raw['id'] ?? ''}'.trim();
        if (epc.isEmpty) continue;
        unlabelled.add(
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
      }
    }
    if (reads.isEmpty && unlabelled.isEmpty) return null;
    return InventoryScanSnapshot(
      savedAt: savedAt,
      clientCode: '${json['clientCode'] ?? ''}',
      mode: '${json['mode'] ?? 'Display'}',
      scope: '${json['scope'] ?? ''}',
      filtersAll: json['filtersAll'] == true,
      categories: _strings(json['categories']),
      products: _strings(json['products']),
      designs: _strings(json['designs']),
      reads: reads,
      unlabelled: unlabelled,
      note: '${json['note'] ?? ''}',
    );
  }
}

class InventoryScanStore {
  Future<File> _file() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/inventory_last_scan.json');
  }

  Future<void> save(InventoryScanSnapshot snapshot) async {
    final file = await _file();
    await file.writeAsString(jsonEncode(snapshot.toJson()));
  }

  Future<InventoryScanSnapshot?> load(String clientCode) async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final snapshot = InventoryScanSnapshot.fromJson(Map<String, dynamic>.from(decoded));
      if (snapshot == null) return null;
      if (snapshot.clientCode.isNotEmpty && snapshot.clientCode != clientCode) return null;
      return snapshot;
    } catch (_) {
      return null;
    }
  }
}

List<String> _strings(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final value in raw)
      if ('$value'.trim().isNotEmpty) '$value'.trim(),
  ];
}
