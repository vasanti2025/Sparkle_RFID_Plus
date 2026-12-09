import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';

const _databases = ['sparkle_products.db', 'sparkle_orders.db'];

Future<List<File>> _copies() async {
  final root = await getDatabasesPath();
  final folder = Directory('${(await getApplicationDocumentsDirectory()).path}/sparkle-backup');
  if (!folder.existsSync()) folder.createSync(recursive: true);
  final saved = <File>[];
  for (final name in _databases) {
    final source = File('$root/$name');
    if (!source.existsSync() || source.lengthSync() == 0) continue;
    final copy = File('${folder.path}/$name');
    await source.copy(copy.path);
    saved.add(copy);
  }
  return saved;
}

Future<String> saveSettingsBackup() async {
  final files = await _copies();
  if (files.isEmpty) return '';
  return files.first.parent.path;
}

Future<bool> shareSettingsBackup(String email) async {
  final files = await _copies();
  if (files.isEmpty) return false;
  await Share.shareXFiles(
    [for (final file in files) XFile(file.path, name: file.uri.pathSegments.last)],
    subject: email.isEmpty ? 'Sparkle backup' : email,
  );
  return true;
}

/// Replaces the local product database with the chosen file. Reopen the app after this.
Future<bool> restoreSettingsBackup() async {
  final picked = await FilePicker.platform.pickFiles();
  final path = picked?.files.single.path;
  if (path == null || path.isEmpty) return false;
  final source = File(path);
  if (!source.existsSync() || source.lengthSync() == 0) return false;
  final target = File('${await getDatabasesPath()}/sparkle_products.db');
  await source.copy(target.path);
  return true;
}
