import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/network/api_client.dart';
import '../domain/inventory_catalog.dart';

/// Uploads a full inventory check. One file covers large lists (about 50k).
/// Session batches are only used when the file call fails.
class InventoryVerification {
  InventoryVerification({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Future<void> upload({
    required String clientCode,
    required List<InventoryPiece> items,
    required Set<String> reads,
    required int branchId,
    required String branchName,
  }) async {
    final rows = await _rows(items, reads, branchId, branchName);
    if (rows.isEmpty) return;
    try {
      final file = await _write(clientCode, rows);
      try {
        final fields = <String, String>{'ClientCode': clientCode};
        if (branchId > 0) fields['BranchId'] = '$branchId';
        if (branchName.isNotEmpty) fields['BranchName'] = branchName;
        await _client.postFile(AppConstants.addStockVerificationFile, file.path, fields);
        return;
      } finally {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    } catch (_) {}
    const size = 2000;
    for (var start = 0; start < rows.length; start += size) {
      final end = start + size < rows.length ? start + size : rows.length;
      await _client.post(
        AppConstants.addStockVerification,
        {
          'ClientCode': clientCode,
          'Items': rows.sublist(start, end),
        },
        timeout: const Duration(minutes: 10),
      );
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<List<Map<String, Object>>> _rows(
    List<InventoryPiece> items,
    Set<String> reads,
    int branchId,
    String branchName,
  ) async {
    final seen = <String>{};
    final rows = <Map<String, Object>>[];
    var built = 0;
    for (final item in items) {
      built++;
      if (built % 1500 == 0) await Future<void>.delayed(Duration.zero);
      final code = item.id.trim();
      if (code.isEmpty) continue;
      final key = ((item.epc ?? '').trim().isNotEmpty ? item.epc! : code).trim().toUpperCase();
      if (key.isEmpty || !seen.add(key)) continue;
      final matched = reads.contains(item.id);
      rows.add({
        'ItemCode': code,
        'Status': matched ? 'match' : 'unmatch',
        'GrossWeight': item.milligrams / 1000,
        'NetWeight': (item.netMilligrams ?? 0) / 1000,
        'Quantity': 1,
        'CounterName': item.counter ?? '',
        'CategoryName': item.category ?? '',
        'ProductName': item.product ?? '',
        'DesignName': item.design ?? '',
        'PurityName': item.purity ?? '',
        'CompanyName': '',
        'BranchName': branchName.isNotEmpty ? branchName : (item.branch ?? ''),
        'CounterId': item.counterId,
        'CategoryId': 0,
        'ProductId': 0,
        'DesignId': 0,
        'PurityId': 0,
        'CompanyId': 0,
        'BranchId': branchId > 0 ? branchId : item.branchId,
      });
    }
    return rows;
  }

  Future<File> _write(String clientCode, List<Map<String, Object>> rows) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}stock_items_${DateTime.now().millisecondsSinceEpoch}.json');
    final sink = file.openWrite();
    try {
      sink.write('{"ClientCode":');
      sink.write(jsonEncode(clientCode));
      sink.write(',"Items":[');
      for (var i = 0; i < rows.length; i++) {
        if (i > 0) sink.write(',');
        sink.write(jsonEncode(rows[i]));
        if (i > 0 && i % 5000 == 0) {
          await sink.flush();
          await Future<void>.delayed(Duration.zero);
        }
      }
      sink.write(']}');
    } finally {
      await sink.close();
    }
    return file;
  }
}
