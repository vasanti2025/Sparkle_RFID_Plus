import 'package:flutter/material.dart';

import '../../../core/locale/oq_text.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:sunmi_printer_plus/sunmi_printer_plus.dart';

import '../domain/entities/quotation_detail.dart';
import '../domain/entities/stock_item.dart';
import '../domain/quotation_math.dart';
import '../../../core/theme/app_haptics.dart';

class PrintCopy {
  const PrintCopy({
    required this.detail,
    required this.companyName,
    required this.companyAddress,
    required this.gstNumber,
    required this.gstFraction,
    this.documentName = 'Quotation',
  });

  final QuotationDetail detail;
  final String companyName;
  final String companyAddress;
  final String gstNumber;
  final double gstFraction;
  final String documentName;

  List<LinePrice> get lines => [
    for (final item in detail.items)
      priceLine(item, applyGst: detail.gstApplied, gstFraction: gstFraction),
  ];

  double get taxable => lines.where((line) => !line.mrp).fold(0, (sum, line) => sum + line.item);

  double get gst => lines.where((line) => !line.mrp).fold(0, (sum, line) => sum + line.gst);

  double get mrpTotal => lines.where((line) => line.mrp).fold(0, (sum, line) => sum + line.total);

  double get net => taxable + gst + mrpTotal;
}

Future<void> printQuotationPdf(PrintCopy copy) async {
  final document = _quotationPdfDocument(copy);
  await Printing.layoutPdf(
    name: '${copy.documentName} ${copy.detail.number}',
    onLayout: (_) => document.save(),
  );
}

pw.Document _quotationPdfDocument(PrintCopy copy) {
  final document = pw.Document();
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(18, 20, 18, 20),
      build: (context) => [
        pw.Text(
          copy.companyName.isEmpty ? copy.documentName : copy.companyName,
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
        if (copy.companyAddress.isNotEmpty) pw.Text(copy.companyAddress, style: const pw.TextStyle(fontSize: 10)),
        if (copy.gstNumber.isNotEmpty) pw.Text('GSTN: ${copy.gstNumber}', style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 8),
        pw.Text('Customer Name : ${copy.detail.customer.name}'),
        pw.Text('${copy.documentName} No : ${copy.detail.number}'),
        if (copy.detail.customer.mobile.isNotEmpty) pw.Text('Phone No : ${copy.detail.customer.mobile}'),
        pw.SizedBox(height: 12),
        pw.Text('Item Details', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        _pdfItemsTable(copy),
        pw.SizedBox(height: 10),
        if (copy.mrpTotal > 0) _pdfMoney('MRP Items Total', copy.mrpTotal),
        if (copy.taxable > 0) _pdfMoney('Taxable Amount', copy.taxable),
        if (copy.detail.gstApplied && copy.taxable > 0) ...[
          _pdfMoney('CGST 1.5%', copy.gst / 2),
          _pdfMoney('SGST 1.5%', copy.gst / 2),
        ],
        pw.Divider(),
        _pdfMoney('Total Net Amount', copy.net),
      ],
    ),
  );
  return document;
}

pw.Widget _pdfMoney(String label, double amount) {
  return pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text(label),
      pw.Text(amount.toStringAsFixed(2)),
    ],
  );
}

const _pdfHeaders = [
  '#',
  'Item',
  'HSN',
  'Pcs',
  'Purity',
  'Gr Wt',
  'St Wt',
  'Net Wt',
  'Dia ct',
  'Dia Pcs',
  'Dia Amt',
  'Rate',
  'St Amt',
  'Metal',
  'Making',
  'Taxable',
  'GST',
  'Total',
];

pw.Widget _pdfItemsTable(PrintCopy copy) {
  final rows = <List<String>>[
    for (var index = 0; index < copy.detail.items.length; index++)
      _pdfRow(copy.detail.items[index], copy.lines[index], index + 1),
  ];
  return pw.TableHelper.fromTextArray(
    headers: _pdfHeaders,
    data: rows,
    border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
    headerStyle: pw.TextStyle(
      fontSize: 7,
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.white,
    ),
    headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF20201F)),
    headerAlignment: pw.Alignment.center,
    cellStyle: const pw.TextStyle(fontSize: 7),
    cellAlignment: pw.Alignment.center,
    cellAlignments: const {1: pw.Alignment.centerLeft},
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 3),
    headerPadding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 4),
    oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF9F8F6)),
    columnWidths: {
      0: const pw.FixedColumnWidth(18),
      1: const pw.FlexColumnWidth(2.2),
      2: const pw.FixedColumnWidth(40),
      3: const pw.FixedColumnWidth(26),
      4: const pw.FixedColumnWidth(38),
      5: const pw.FixedColumnWidth(36),
      6: const pw.FixedColumnWidth(36),
      7: const pw.FixedColumnWidth(36),
      8: const pw.FixedColumnWidth(36),
      9: const pw.FixedColumnWidth(40),
      10: const pw.FixedColumnWidth(42),
      11: const pw.FixedColumnWidth(36),
      12: const pw.FixedColumnWidth(42),
      13: const pw.FixedColumnWidth(42),
      14: const pw.FixedColumnWidth(42),
      15: const pw.FixedColumnWidth(46),
      16: const pw.FixedColumnWidth(32),
      17: const pw.FixedColumnWidth(44),
    },
  );
}

List<String> _pdfRow(StockItem item, LinePrice line, int number) {
  String pick(List<String> keys, [String fallback = '-']) {
    for (final key in keys) {
      final value = item.extras[key];
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return fallback;
  }

  final name = pick(
    const ['designname', 'productname'],
    item.design.isNotEmpty
        ? item.design
        : (item.name.isNotEmpty ? item.name : (item.itemCode.isEmpty ? 'Item $number' : item.itemCode)),
  );
  return [
    '$number',
    name,
    pick(const ['hsncode', 'hsn']),
    pick(const ['pieces', 'pcs'], '1'),
    pick(const ['purity']),
    pick(const ['grosswt', 'grossweight'], item.gross.isEmpty ? '-' : item.gross),
    pick(const ['stonewt', 'stoneweight'], '0'),
    line.weight(line.net),
    _diamondCarat(pick(const ['diamondwt', 'diamondweight'], '0')),
    pick(const ['diamondpcs'], '0'),
    line.money(line.diamond),
    pick(const ['rate', 'metalrate', 'goldrate'], '0'),
    line.money(line.stone),
    line.money(line.metal),
    line.money(line.making),
    line.money(line.item),
    line.money(line.gst),
    line.money(line.total),
  ];
}

String _diamondCarat(String raw) {
  final value = raw.trim();
  if (value.isEmpty || value == '-') return value;
  final lower = value.toLowerCase();
  if (lower.contains('ct') || lower.contains('carat')) return value;
  return '$value ct';
}

Future<void> printQuotationOnPos(PrintCopy copy) async {
  try {
    Future<void> line(String text, {bool bold = false, bool center = false, int fontSize = 24}) {
      return SunmiPrinter.printText(
        text,
        style: SunmiTextStyle(
          bold: bold,
          align: center ? SunmiPrintAlign.CENTER : SunmiPrintAlign.LEFT,
          fontSize: fontSize,
        ),
      );
    }

    await line(
      copy.companyName.isEmpty ? copy.documentName.toUpperCase() : copy.companyName,
      bold: true,
      center: true,
      fontSize: 28,
    );
    if (copy.companyAddress.isNotEmpty) await line(copy.companyAddress, center: true);
    if (copy.gstNumber.isNotEmpty) await line('GSTN No : ${copy.gstNumber}', center: true);
    await line(' ');
    await line(_posDate(copy.detail));
    await line('Customer: ${copy.detail.customer.name}');
    final number = copy.detail.number.trim();
    await line(number.isEmpty ? '${copy.documentName}:' : '${copy.documentName}: #$number');
    final customerGst = _customerGst(copy.detail);
    if (customerGst.isNotEmpty) await line('GST: $customerGst');
    if (copy.detail.customer.mobile.isNotEmpty) await line('Phone: ${copy.detail.customer.mobile}');
    await line('--------------------------------');
    await line('ITEM DETAILS', bold: true);
    await line('--------------------------------');
    if (copy.detail.items.isEmpty) {
      await line('No items');
    }
    for (var index = 0; index < copy.detail.items.length; index++) {
      final item = copy.detail.items[index];
      final priced = copy.lines[index];
      await _printPosItem(line, item, priced, index + 1);
      if (index < copy.detail.items.length - 1) await line('--------------------------------');
    }
    await line('--------------------------------');
    if (copy.mrpTotal > 0) {
      await line(_posPair('MRP Items (Incl. GST)', copy.mrpTotal.toStringAsFixed(2)));
    }
    if (copy.taxable > 0) {
      await line(_posPair('Taxable Amount', copy.taxable.toStringAsFixed(2)));
    }
    if (copy.detail.gstApplied && copy.taxable > 0) {
      final gstPercent = copy.gstFraction * 100;
      if ((gstPercent - 3).abs() > 0.05) {
        await line(_posPair('Total GST (${gstPercent.toStringAsFixed(1)}%)', copy.gst.toStringAsFixed(2)));
      }
      await line(_posPair('CGST ${(gstPercent / 2).toStringAsFixed(2)}%', (copy.gst / 2).toStringAsFixed(2)));
      await line(_posPair('SGST ${(gstPercent / 2).toStringAsFixed(2)}%', (copy.gst / 2).toStringAsFixed(2)));
    }
    await line('================================');
    await line(_posPair('Total Net Amount', 'Rs. ${copy.net.toStringAsFixed(2)}/-'), bold: true);
    await line('================================');
    await SunmiPrinter.lineWrap(3);
    await SunmiPrinter.cutPaper();
  } catch (_) {
    throw Exception('POS printer is not available on this device');
  }
}

Future<void> _printPosItem(
  Future<void> Function(String text, {bool bold, bool center, int fontSize}) line,
  StockItem item,
  LinePrice priced,
  int number,
) async {
  String pick(List<String> keys, [String fallback = '']) {
    for (final key in keys) {
      final value = item.extras[key];
      if (value != null && value.trim().isNotEmpty && value.trim().toLowerCase() != 'null') {
        return value.trim();
      }
    }
    return fallback;
  }

  final design = item.design.trim().isNotEmpty
      ? item.design.trim()
      : pick(const ['designname', 'productname', 'name'], item.name.trim());
  final title = design.isNotEmpty ? design : (item.itemCode.isNotEmpty ? item.itemCode : 'Item $number');
  final pieces = pick(const ['pieces', 'pcs', 'quantity'], '1');
  final hsn = pick(const ['hsncode', 'hsn']);
  final gross = pick(const ['grosswt', 'grossweight'], item.gross.trim().isEmpty ? '0.000' : item.gross.trim());
  final stoneWt = pick(const ['stonewt', 'stoneweight', 'totalstoneweight'], '0.000');
  final net = priced.weight(priced.net);
  final diamondWt = pick(const ['diamondwt', 'diamondweight', 'totaldiamondweight'], '0.000');
  final purity = pick(const ['purity', 'purityname']);
  final rate = pick(const ['rate', 'metalrate', 'goldrate'], '0');
  final stoneAmt = priced.money(priced.stone);
  final mrp = pick(const ['mrp']);
  final mrpValue = double.tryParse(mrp.replaceAll(',', '')) ?? 0;

  await line('$number. $title', bold: true);
  await line(_posGrid('Item', 'HSN', 'Pcs'));
  await line(_posGrid(title, hsn, pieces));
  await line(_posGrid('Gross Wt', 'Stone Wt', 'Net Wt'));
  await line(_posGrid('$gross gm', '$stoneWt cts', '$net gm'));
  if (priced.mrp || mrpValue > 0) {
    await line(_posGrid('Diamond Wt', 'Purity', ''));
    await line(_posGrid('$diamondWt cts', purity, ''));
    await line(_posPair('MRP (Incl. GST)', 'Rs. ${(mrpValue > 0 ? mrpValue : priced.total).toStringAsFixed(2)}'));
  } else {
    await line(_posGrid('Rate/gm', 'St. Amt', 'Purity'));
    await line(_posGrid(rate, stoneAmt, purity));
  }
  await line(_posGrid('Making Amt', 'Taxable Amt', 'GST Amt'));
  await line(_posGrid(priced.money(priced.making), priced.money(priced.item), priced.money(priced.gst)));
  await line(_posPair('Total Final Amt', priced.money(priced.total)), bold: true);
}

String _posGrid(String col1, String col2, String col3) {
  return '${_posCol(col1, 11)}${_posCol(col2, 11)}${_posCol(col3, 10)}';
}

String _posCol(String text, int width) {
  final value = text.trim();
  if (value.length > width) return value.substring(0, width);
  return value.padRight(width);
}

String _posPair(String key, String value) {
  const width = 32;
  final gap = width - key.length - value.length;
  return '$key${' ' * (gap > 0 ? gap : 1)}$value';
}

String _posDate(QuotationDetail detail) {
  final raw = '${detail.source['CreatedOn'] ?? detail.source['QuotationDate'] ?? detail.source['OrderDate'] ?? ''}'.trim();
  final parsed = DateTime.tryParse(raw);
  final date = parsed ?? DateTime.now();
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final day = date.day;
  final suffix = switch (day) {
    1 || 21 || 31 => 'st',
    2 || 22 => 'nd',
    3 || 23 => 'rd',
    _ => 'th',
  };
  return '$day$suffix ${months[date.month - 1]} ${date.year}';
}

String _customerGst(QuotationDetail detail) {
  String read(Map map) {
    for (final key in const ['GstNo', 'GSTNo', 'gstNo', 'CustomerGst']) {
      final value = '${map[key] ?? ''}'.trim();
      if (value.isNotEmpty && value.toLowerCase() != 'null') return value;
    }
    return '';
  }

  final direct = read(detail.source);
  if (direct.isNotEmpty) return direct;
  final nested = detail.source['Customer'] ?? detail.source['customer'];
  if (nested is Map) return read(nested);
  return '';
}

Future<String?> askPrintChoice(BuildContext context, {String title = 'Print quotation'}) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (context) {
      return oqDirection(SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(tr(title), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: Text(tr('PDF')),
              subtitle: Text(tr('Normal printer')),
              onTap: AppHaptics.press(() => Navigator.pop(context, 'pdf')),
            ),
            ListTile(
              leading: const Icon(Icons.point_of_sale_outlined),
              title: Text(tr('POS printer')),
              subtitle: Text(tr('Print on this machine')),
              onTap: AppHaptics.press(() => Navigator.pop(context, 'pos')),
            ),
          ],
        ),
      ));
    },
  );
}
