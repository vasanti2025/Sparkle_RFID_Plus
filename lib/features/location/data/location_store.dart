import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../domain/location_item.dart';

/// Location history only. Kept out of the product database.
class LocationStore {
  LocationStore._();

  static final LocationStore instance = LocationStore._();
  Database? _db;

  Future<Database> _open() async {
    final existing = _db;
    if (existing != null && existing.isOpen) return existing;
    _db = null;
    final folder = await getDatabasesPath();
    final separator = Platform.pathSeparator;
    final path = folder.endsWith(separator) ? '${folder}sparkle_locations.db' : '$folder${separator}sparkle_locations.db';
    final opened = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE location_table (
            local_id INTEGER PRIMARY KEY AUTOINCREMENT,
            Id INTEGER,
            ClientCode TEXT,
            UserId INTEGER,
            BranchId INTEGER,
            Latitude TEXT,
            Longitude TEXT,
            Address TEXT,
            CreatedOn TEXT,
            LastUpdated TEXT,
            StatusType INTEGER
          )
        ''');
      },
    );
    _db = opened;
    return opened;
  }

  Future<List<LocationItem>> all() async {
    final db = await _open();
    final rows = await db.query('location_table', orderBy: 'CreatedOn DESC');
    return rows.map(LocationItem.fromMap).toList();
  }

  /// An empty server response leaves the saved rows in place.
  Future<void> replaceAll(List<LocationItem> items) async {
    if (items.isEmpty) return;
    final db = await _open();
    await db.transaction((txn) async {
      await txn.delete('location_table');
      for (final item in items) {
        await txn.insert('location_table', item.toMap());
      }
    });
  }
}
