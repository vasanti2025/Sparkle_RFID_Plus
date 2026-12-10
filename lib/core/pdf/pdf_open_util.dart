import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Writes the PDF and opens it in the device PDF viewer.
class PdfOpenUtil {
  static const _channel = MethodChannel('com.loyalstring.sparkle_rfid_plus/pdf');

  static Future<bool> openPdfBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^\w.\-]+'), '_');
    final name = safeName.toLowerCase().endsWith('.pdf') ? safeName : '$safeName.pdf';
    final root = await getTemporaryDirectory();
    final separator = Platform.pathSeparator;
    final folder = Directory('${root.path}${separator}pdfs');
    if (!await folder.exists()) await folder.create(recursive: true);
    final file = File('${folder.path}$separator$name');
    await file.writeAsBytes(bytes, flush: true);
    try {
      final opened = await _channel.invokeMethod<bool>('openPdf', {'path': file.path});
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }
}
