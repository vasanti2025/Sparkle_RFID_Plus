import 'package:sqflite/sqflite.dart';

/// One live handle for the labelled-stock database.
///
/// Callers must not close this database. A closed cached handle is reopened
/// so sync, scan, and save do not fail with "already-closed object".
class ProductDatabase {
  ProductDatabase._();

  static Database? _database;
  static Future<Database>? _opening;

  static Future<Database> open() async {
    while (true) {
      final existing = _database;
      if (existing != null && existing.isOpen) return existing;
      final pending = _opening;
      if (pending != null) {
        await pending;
        continue;
      }
      final job = _openLive();
      _opening = job;
      try {
        return await job;
      } finally {
        if (identical(_opening, job)) _opening = null;
      }
    }
  }

  static Future<Database> _openLive() async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final path = '${await getDatabasesPath()}/sparkle_products.db';
        final opened = await openDatabase(
          path,
          version: 1,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE synced_records (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,
                item_code TEXT,
                rfid TEXT,
                barcode TEXT,
                name TEXT,
                payload TEXT NOT NULL
              )
            ''');
            await db.execute(
              'CREATE INDEX idx_synced_kind ON synced_records(kind)',
            );
            await db.execute(
              'CREATE INDEX idx_synced_item_code ON synced_records(item_code)',
            );
            await db.execute(
              'CREATE INDEX idx_synced_rfid ON synced_records(rfid)',
            );
            await db.execute(
              'CREATE INDEX idx_synced_barcode ON synced_records(barcode)',
            );
            await db.execute('''
              CREATE TABLE sync_meta (
                kind TEXT PRIMARY KEY,
                saved_at TEXT NOT NULL,
                record_count INTEGER NOT NULL
              )
            ''');
          },
        );
        if (!opened.isOpen) {
          lastError = StateError('Database closed while opening');
          continue;
        }
        _database = opened;
        return opened;
      } catch (error) {
        lastError = error;
        _database = null;
        await Future<void>.delayed(Duration(milliseconds: 80 * (attempt + 1)));
      }
    }
    throw lastError ?? StateError('Database could not be opened');
  }
}
