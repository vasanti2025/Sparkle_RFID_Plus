import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../network/api_host.dart';
import '../theme/app_colors.dart';

/// Same mark as the product list: the item photo, or the product name's first letter.
class ItemThumb extends StatelessWidget {
  const ItemThumb({super.key, required this.name, this.image = ''});

  final String name;
  final String image;

  @override
  Widget build(BuildContext context) {
    final letter = Text(
      name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
      style: const TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: <String>[],
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: AppColors.goldText,
        decoration: TextDecoration.none,
      ),
    );
    final path = picturePath(image);
    Widget picture = letter;
    if (path.startsWith('http')) {
      picture = Image.network(path, fit: BoxFit.cover, width: 44, height: 44, errorBuilder: (_, _, _) => letter);
    } else if (path.isNotEmpty) {
      picture = Image.file(File(path), fit: BoxFit.cover, width: 44, height: 44, errorBuilder: (_, _, _) => letter);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        color: AppColors.chipSurface,
        child: picture,
      ),
    );
  }
}

String picturePath(String raw) {
  var path = raw.trim();
  if (path.isEmpty || path.toLowerCase() == 'null') return '';
  final link = RegExp(r'https?://[^\s"<>\],]+').firstMatch(path);
  if (link != null) return link.group(0)!;
  path = path.split(RegExp(r'[,|]')).map((part) => part.trim()).firstWhere(
    (part) => part.isNotEmpty && part.toLowerCase() != 'null',
    orElse: () => '',
  );
  if (path.isEmpty) return '';
  if (path.startsWith('http://') || path.startsWith('https://') || path.startsWith('file://')) return path;
  if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) || path.startsWith('/storage/') || path.startsWith('/data/')) return path;
  final base = ApiHost.base.replaceAll(RegExp(r'/+$'), '');
  if (base.isEmpty) return path;
  if (path.startsWith('/')) return '$base$path';
  return '$base/$path';
}

const _imageKeys = {
  'images',
  'image',
  'imageurl',
  'imageurls',
  'imagepath',
  'productimage',
  'itemimage',
  'photo',
  'filepath',
  'filename',
};

String mapImage(Map row) {
  for (final key in row.keys) {
    final name = '$key'.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (!_imageKeys.contains(name)) continue;
    final photo = _photoValue(row[key]);
    if (photo.isNotEmpty) return photo;
  }
  return '';
}

String namedImage(Map<String, String> fields) {
  for (final entry in fields.entries) {
    final key = entry.key.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (!_imageKeys.contains(key)) continue;
    final photo = _photoValue(entry.value);
    if (photo.isNotEmpty) return photo;
  }
  return '';
}

String _photoValue(dynamic value) {
  if (value == null) return '';
  if (value is List) {
    for (final part in value) {
      final photo = _photoValue(part);
      if (photo.isNotEmpty) return photo;
    }
    return '';
  }
  if (value is Map) {
    final nested = mapImage(value);
    if (nested.isNotEmpty) return nested;
    for (final key in const ['ImagePath', 'Images', 'Image', 'Url', 'Path', 'FileName', 'FilePath']) {
      final photo = _photoValue(value[key]);
      if (photo.isNotEmpty) return photo;
    }
    return '';
  }
  var text = '$value'.trim();
  if (text.isEmpty || text.toLowerCase() == 'null' || text == '[]') return '';
  if (text.startsWith('[') || text.startsWith('{')) {
    try {
      final photo = _photoValue(jsonDecode(text));
      if (photo.isNotEmpty) return photo;
    } catch (_) {}
  }
  final link = RegExp(r'https?://[^\s"<>\],]+').firstMatch(text);
  if (link != null) return link.group(0)!;
  for (final part in text.split(RegExp(r'[,|]'))) {
    var photo = part.trim();
    if (photo.length > 1 &&
        ((photo.startsWith('"') && photo.endsWith('"')) || (photo.startsWith("'") && photo.endsWith("'")))) {
      photo = photo.substring(1, photo.length - 1).trim();
    }
    if (photo.isEmpty || photo.toLowerCase() == 'null' || photo.startsWith('[') || photo.startsWith('{')) continue;
    return photo;
  }
  return '';
}

/// The list photo when it has one. Otherwise the labelled-stock photo.
String preferImage(String own, String stock) {
  final first = own.trim();
  if (first.isNotEmpty && first.toLowerCase() != 'null') return first;
  final next = stock.trim();
  if (next.isEmpty || next.toLowerCase() == 'null') return '';
  return next;
}

const _codeKeys = {
  'itemcode',
  'sku',
  'rfid',
  'rfidcode',
  'barcode',
  'barcodenumber',
  'tid',
  'tidnumber',
  'epc',
  'epcvalue',
};

List<String> stockLookupCodes(Iterable<Map<String, String>> rows) {
  final codes = <String>[];
  final seen = <String>{};
  for (final row in rows) {
    for (final entry in row.entries) {
      final key = entry.key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (!_codeKeys.contains(key)) continue;
      final text = entry.value.trim();
      if (text.isEmpty || text.toLowerCase() == 'null') continue;
      if (seen.add(text.toLowerCase())) codes.add(text);
    }
  }
  return codes;
}

List<String> stockCodesIn(Iterable<Map> rows) {
  return stockLookupCodes([
    for (final row in rows)
      {
        for (final entry in row.entries)
          if (entry.value is! Map && entry.value is! List) '${entry.key}': '${entry.value ?? ''}',
      },
  ]);
}

String imageIn(Iterable<Map> rows) {
  for (final row in rows) {
    final image = mapImage(row);
    if (image.isNotEmpty) return image;
  }
  return '';
}
