import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../core/error/exceptions.dart';
import '../../quotation/domain/entities/customer_record.dart';
import '../../quotation/domain/entities/stock_item.dart';
import '../domain/entities/order_record.dart';
import 'datasources/order_remote_data_source.dart';
import 'order_list_index.dart';

/// Queued order creates, edits, and deletes. The product catalogue is not touched.
class OrderOutbox {
  Database? _database;

  Future<Database> _db() async {
    final existing = _database;
    if (existing != null && existing.isOpen) return existing;
    _database = null;
    final file = '${await getDatabasesPath()}/sparkle_order_queue.db';
    final database = await openDatabase(
      file,
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE order_queue (client TEXT NOT NULL, key TEXT NOT NULL, kind TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY (client, key))',
        );
        await db.execute(
          'CREATE TABLE order_list_cache (client TEXT PRIMARY KEY, body TEXT NOT NULL)',
        );
      },
    );
    _database = database;
    return database;
  }

  Future<int> count(String client) async {
    if (client.isEmpty) return 0;
    final db = await _db();
    final rows = await db.query(
      'order_queue',
      columns: ['key'],
      where: 'client = ? AND kind != ?',
      whereArgs: [client, 'done'],
    );
    return rows.length;
  }

  Future<void> restore(String client, OrderListIndex index) async {
    if (client.isEmpty) return;
    final db = await _db();
    final rows = await db.query('order_list_cache', where: 'client = ?', whereArgs: [client], limit: 1);
    final cached = rows.isEmpty ? const <OrderRecord>[] : _decodeList('${rows.first['body']}');
    if (cached.isEmpty && index.clientCode == client && index.rows.isNotEmpty) {
      await apply(client, index);
      return;
    }
    index.clientCode = client;
    index.replace(cached);
    await apply(client, index);
  }

  Future<void> apply(String client, OrderListIndex index) async {
    if (client.isEmpty) return;
    final jobs = await _jobs(client);
    for (final job in jobs) {
      if (job.kind == 'done' || job.kind == 'delete-number') continue;
      if (job.kind == 'delete') {
        index.remove(job.serverId);
        continue;
      }
      final raw = job.body['record'];
      if (raw is! Map) continue;
      final record = _recordFrom(Map<String, dynamic>.from(raw));
      if (record.id != 0) index.upsert(record);
    }
  }

  Future<void> remember(String client, List<OrderRecord> rows) async {
    if (client.isEmpty) return;
    final db = await _db();
    final body = jsonEncode([
      for (final row in rows) _recordJson(row),
    ]);
    await db.insert('order_list_cache', {
      'client': client,
      'body': body,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> forget(String client, int id) async {
    if (client.isEmpty || id == 0) return;
    final db = await _db();
    final rows = await db.query('order_list_cache', where: 'client = ?', whereArgs: [client], limit: 1);
    if (rows.isEmpty) return;
    final kept = [
      for (final row in _decodeList('${rows.first['body']}'))
        if (row.id != id) _recordJson(row),
    ];
    await db.insert('order_list_cache', {
      'client': client,
      'body': jsonEncode(kept),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> dropSave(String client, int id, String number) async {
    final key = _saveKey(id, number);
    if (key.isEmpty) return;
    final db = await _db();
    await db.delete('order_queue', where: 'client = ? AND key = ?', whereArgs: [client, key]);
  }

  Future<void> dropLocal(String client, int id) async {
    if (id >= 0) return;
    final db = await _db();
    await db.delete('order_queue', where: 'client = ? AND key = ?', whereArgs: [client, 'LOCAL-${id.abs()}']);
  }

  Future<void> dropServer(String client, int id) async {
    if (id <= 0) return;
    final db = await _db();
    await db.delete(
      'order_queue',
      where: 'client = ? AND key IN (?, ?)',
      whereArgs: [client, 'SRV-$id', 'DEL-$id'],
    );
  }

  Future<String> holdSave({
    required String client,
    required CustomerRecord customer,
    required List<StockItem> items,
    required bool gstApplied,
    required double gstRate,
    required double discount,
    required DateTime? orderDate,
    required DateTime? deliveryDate,
    required int id,
    required String number,
    required String serverNumber,
    required Map<String, dynamic> source,
    required OrderListIndex index,
  }) async {
    final stamp = _stamp(id, number);
    final localId = id > 0 ? id : -stamp;
    final shown = id > 0 ? (number.trim().isEmpty ? '$id' : number.trim()) : 'LOCAL-$stamp';
    final key = id > 0 ? 'SRV-$id' : 'LOCAL-$stamp';
    final snapshot = _snapshot(
      customer: customer,
      items: items,
      gstApplied: gstApplied,
      orderDate: orderDate,
      deliveryDate: deliveryDate,
      id: localId,
      number: shown,
      source: source,
    );
    final record = OrderRecord(
      id: localId,
      number: shown,
      customerName: customer.name,
      amount: _amount(items),
      source: snapshot,
    );
    final body = <String, dynamic>{
      'id': id,
      'number': number,
      'customer': {
        'id': customer.id,
        'name': customer.name,
        'mobile': customer.mobile,
        'email': customer.email,
      },
      'items': [
        for (final item in items)
          {
            'itemCode': item.itemCode,
            'name': item.name,
            'rfid': item.rfid,
            'gross': item.gross,
            'net': item.net,
            'design': item.design,
            'extras': item.extras,
          },
      ],
      'gstApplied': gstApplied,
      'gstRate': gstRate,
      'discount': discount,
      'orderDate': orderDate?.toIso8601String(),
      'deliveryDate': deliveryDate?.toIso8601String(),
      'serverNumber': serverNumber,
      'source': _safeMap(source),
      'record': _recordJson(record),
    };
    final db = await _db();
    await db.insert('order_queue', {
      'client': client,
      'key': key,
      'kind': 'save',
      'body': jsonEncode(body),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    index.clientCode = client;
    index.upsert(record);
    return shown;
  }

  Future<void> holdDeleteNumber(String client, String number) async {
    final trimmed = number.trim();
    if (client.isEmpty || trimmed.isEmpty) return;
    final db = await _db();
    await db.insert('order_queue', {
      'client': client,
      'key': 'DELN-$trimmed',
      'kind': 'delete-number',
      'body': jsonEncode({'number': trimmed}),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<bool> _deleteByNumber(
    String client,
    String number,
    OrderRemoteDataSource remote,
    OrderListIndex index,
  ) async {
    final trimmed = number.trim();
    if (trimmed.isEmpty) return true;
    OrderRecord? found;
    for (final row in index.rows) {
      if (row.id > 0 && row.number == trimmed) found = row;
    }
    if (found == null) {
      final loaded = await remote.orderPage(clientCode: client);
      for (final row in loaded) {
        if (row.id > 0 && row.number == trimmed) found = row;
      }
      if (found == null) return true;
    }
    await remote.deleteOrder(clientCode: client, id: found.id);
    index.remove(found.id);
    await forget(client, found.id);
    return true;
  }

  Future<void> holdDelete(String client, int id) async {
    if (id <= 0) return;
    final db = await _db();
    await db.delete('order_queue', where: 'client = ? AND key = ?', whereArgs: [client, 'SRV-$id']);
    await db.insert('order_queue', {
      'client': client,
      'key': 'DEL-$id',
      'kind': 'delete',
      'body': jsonEncode({'id': id}),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Uploads queued changes. Stops when the network is still down.
  /// Returns how many changes reached the server.
  Future<int> flush(String client, OrderRemoteDataSource remote, OrderListIndex index) async {
    if (client.isEmpty) return 0;
    final jobs = await _jobs(client);
    var uploaded = 0;
    for (final job in jobs) {
      if (job.kind == 'done') continue;
      try {
        if (job.kind == 'delete-number') {
          final removed = await _deleteByNumber(client, '${job.body['number'] ?? ''}', remote, index);
          if (!removed) continue;
          final db = await _db();
          await db.delete('order_queue', where: 'client = ? AND key = ?', whereArgs: [client, job.key]);
          uploaded++;
          continue;
        }
        if (job.kind == 'delete') {
          await remote.deleteOrder(clientCode: client, id: job.serverId);
          await dropServer(client, job.serverId);
          index.remove(job.serverId);
        } else {
          final saved = await _uploadSave(client, job, remote, index);
          final storedId = _int(job.body['id']);
          final record = job.body['record'];
          var localId = storedId < 0 ? storedId : 0;
          if (record is Map) {
            final local = _recordFrom(Map<String, dynamic>.from(record));
            if (local.id < 0) localId = local.id;
          }
          if (localId < 0) {
            index.remove(localId);
            await forget(client, localId);
            if (saved.isNotEmpty) await _markDone(client, localId, saved);
          }
        }
        uploaded++;
      } on ServerException catch (error) {
        if (_offline(error.message)) return uploaded;
      } catch (error) {
        if (_offline('$error')) return uploaded;
      }
    }
    return uploaded;
  }

  Future<String?> doneNumber(String client, int localId) async {
    if (localId >= 0) return null;
    final db = await _db();
    final rows = await db.query(
      'order_queue',
      where: 'client = ? AND key = ?',
      whereArgs: [client, 'DONE-${localId.abs()}'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final number = '${_object('${rows.first['body']}')['number'] ?? ''}'.trim();
    return number.isEmpty ? null : number;
  }

  Future<void> clearDone(String client, int localId) async {
    if (localId >= 0) return;
    final db = await _db();
    await db.delete('order_queue', where: 'client = ? AND key = ?', whereArgs: [client, 'DONE-${localId.abs()}']);
  }

  Future<OrderRecord?> resolveUploaded(
    String client,
    int localId,
    OrderListIndex index,
    OrderRemoteDataSource remote,
  ) async {
    final number = await doneNumber(client, localId);
    if (number == null) return null;
    for (final row in index.rows) {
      if (row.id > 0 && row.number == number) return row;
    }
    try {
      final loaded = await remote.orderPage(clientCode: client);
      for (final row in loaded) {
        if (row.id > 0 && row.number == number) return row;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _markDone(String client, int localId, String number) async {
    final db = await _db();
    await db.insert('order_queue', {
      'client': client,
      'key': 'DONE-${localId.abs()}',
      'kind': 'done',
      'body': jsonEncode({'number': number}),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String> _uploadSave(
    String client,
    _Queued job,
    OrderRemoteDataSource remote,
    OrderListIndex index,
  ) async {
    final body = job.body;
    final customer = body['customer'];
    final customerMap = customer is Map ? Map<String, dynamic>.from(customer) : <String, dynamic>{};
    final storedId = _int(body['id']);
    final number = '${body['number'] ?? ''}';
    var apiId = storedId > 0 ? storedId : 0;
    var apiNumber = apiId > 0 ? number : '';
    final serverNumber = '${body['serverNumber'] ?? ''}'.trim();
    if (apiId <= 0 && serverNumber.isNotEmpty) {
      OrderRecord? found;
      for (final row in index.rows) {
        if (row.id > 0 && row.number == serverNumber) found = row;
      }
      if (found == null) {
        final loaded = await remote.orderPage(clientCode: client);
        for (final row in loaded) {
          if (row.id > 0 && row.number == serverNumber) found = row;
        }
      }
      if (found == null) {
        throw const ServerException('Order is still waiting for its server number');
      }
      apiId = found.id;
      apiNumber = found.number;
    }
    final saved = await remote.saveOrder(
      clientCode: client,
      customer: CustomerRecord(
        id: _int(customerMap['id']),
        name: '${customerMap['name'] ?? ''}',
        mobile: '${customerMap['mobile'] ?? ''}',
        email: '${customerMap['email'] ?? ''}',
      ),
      items: _items(body['items']),
      gstApplied: body['gstApplied'] == true,
      gstRate: body['gstRate'] is num ? (body['gstRate'] as num).toDouble() : double.tryParse('${body['gstRate']}') ?? 0,
      discount: body['discount'] is num ? (body['discount'] as num).toDouble() : double.tryParse('${body['discount']}') ?? 0,
      orderDate: _date(body['orderDate']),
      deliveryDate: _date(body['deliveryDate']),
      id: apiId,
      number: apiNumber,
      source: body['source'] is Map ? Map<String, dynamic>.from(body['source'] as Map) : const {},
    );
    final db = await _db();
    await db.delete('order_queue', where: 'client = ? AND key = ?', whereArgs: [client, job.key]);
    if (storedId < 0) await clearDone(client, storedId);
    return saved;
  }

  Future<List<_Queued>> _jobs(String client) async {
    final db = await _db();
    final rows = await db.query('order_queue', where: 'client = ?', whereArgs: [client], orderBy: 'key');
    return [
      for (final row in rows)
        _Queued(
          key: '${row['key']}',
          kind: '${row['kind']}',
          body: _object('${row['body']}'),
        ),
    ];
  }

  List<StockItem> _items(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final entry in raw.whereType<Map>())
        StockItem(
          itemCode: '${entry['itemCode'] ?? ''}',
          name: '${entry['name'] ?? ''}',
          rfid: '${entry['rfid'] ?? ''}',
          gross: '${entry['gross'] ?? ''}',
          net: '${entry['net'] ?? ''}',
          design: '${entry['design'] ?? ''}',
          extras: entry['extras'] is Map
              ? Map<String, String>.from(
                  (entry['extras'] as Map).map((key, value) => MapEntry('$key', '$value')),
                )
              : const {},
        ),
    ];
  }

  Map<String, dynamic> _snapshot({
    required CustomerRecord customer,
    required List<StockItem> items,
    required bool gstApplied,
    required DateTime? orderDate,
    required DateTime? deliveryDate,
    required int id,
    required String number,
    required Map<String, dynamic> source,
  }) {
    final copy = _safeMap(source);
    copy['CustomOrderId'] = id;
    copy['OrderNo'] = number;
    copy['CustomerId'] = customer.id;
    copy['CustomerName'] = customer.name;
    copy['Mobile'] = customer.mobile;
    copy['Email'] = customer.email;
    copy['GSTApplied'] = gstApplied;
    if (orderDate != null) copy['OrderDate'] = orderDate.toIso8601String();
    if (deliveryDate != null) copy['DeliverDate'] = deliveryDate.toIso8601String();
    copy['CustomOrderItem'] = [
      for (final item in items)
        {
          'ItemCode': item.itemCode,
          'ProductName': item.name,
          'RFIDCode': item.rfid,
          'GrossWt': item.gross,
          'NetWt': item.net,
          'DesignName': item.design,
          ...item.extras,
        },
    ];
    return copy;
  }

  Map<String, dynamic> _safeMap(Map<String, dynamic> source) {
    try {
      return Map<String, dynamic>.from(jsonDecode(jsonEncode(source)) as Map);
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Map<String, dynamic> _recordJson(OrderRecord row) => {
    'id': row.id,
    'number': row.number,
    'customerName': row.customerName,
    'amount': row.amount,
    'source': _safeMap(row.source),
  };

  OrderRecord _recordFrom(Map<String, dynamic> json) {
    final source = json['source'];
    return OrderRecord(
      id: _int(json['id']),
      number: '${json['number'] ?? ''}',
      customerName: '${json['customerName'] ?? ''}',
      amount: '${json['amount'] ?? ''}',
      source: source is Map ? Map<String, dynamic>.from(source) : <String, dynamic>{},
    );
  }

  List<OrderRecord> _decodeList(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final entry in decoded.whereType<Map>()) _recordFrom(Map<String, dynamic>.from(entry)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Map<String, dynamic> _object(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  String _amount(List<StockItem> items) {
    var total = 0.0;
    var any = false;
    for (final item in items) {
      final value = double.tryParse(item.extras['itemamt'] ?? item.extras['amount'] ?? '');
      if (value == null) continue;
      total += value;
      any = true;
    }
    if (!any) return '';
    return total.toStringAsFixed(2);
  }

  int _stamp(int id, String number) {
    if (id < 0) return id.abs();
    if (number.startsWith('LOCAL-')) {
      final parsed = int.tryParse(number.substring(6));
      if (parsed != null && parsed > 0) return parsed;
    }
    return DateTime.now().microsecondsSinceEpoch;
  }

  String _saveKey(int id, String number) {
    if (id > 0) return 'SRV-$id';
    if (id < 0) return 'LOCAL-${id.abs()}';
    if (number.startsWith('LOCAL-')) return 'LOCAL-${number.substring(6)}';
    return '';
  }

  int _int(dynamic value) => int.tryParse('$value'.split('.').first) ?? 0;

  DateTime? _date(dynamic value) {
    final text = '$value'.trim();
    if (text.isEmpty || text == 'null') return null;
    return DateTime.tryParse(text);
  }

  bool _offline(String message) {
    final text = message.toLowerCase();
    return text.contains('socket') ||
        text.contains('network') ||
        text.contains('host') ||
        text.contains('timed out') ||
        text.contains('timeout') ||
        text.contains('connection') ||
        text.contains('internet') ||
        text.contains('clientexception');
  }
}

class _Queued {
  const _Queued({required this.key, required this.kind, required this.body});

  final String key;
  final String kind;
  final Map<String, dynamic> body;

  int get serverId {
    if (kind == 'delete' && key.startsWith('DEL-')) {
      return int.tryParse(key.substring(4)) ?? 0;
    }
    return int.tryParse('${body['id']}') ?? 0;
  }
}
