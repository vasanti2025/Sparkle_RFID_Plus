import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:sunmi_printer_plus/sunmi_printer_plus.dart';

import '../../quotation/domain/entities/stock_item.dart';

class GrnPrintCopy {
  const GrnPrintCopy({
    required this.companyName,
    required this.companyAddress,
    required this.gstNumber,
    required this.vendor,
    required this.number,
    required this.date,
    required this.lot,
    required this.bill,
    required this.pieces,
    required this.gross,
    required this.net,
    required this.fields,
    required this.items,
    this.values = const {},
  });

  final String companyName;
  final String companyAddress;
  final String gstNumber;
  final String vendor;
  final String number;
  final String date;
  final String lot;
  final String bill;
  final String pieces;
  final String gross;
  final String net;
  final List<(String, String)> fields;
  final List<StockItem> items;
  final Map<String, String> values;
}

Future<void> printGrnPdf(GrnPrintCopy copy) async {
  final bytes = await buildGrnPdfBytes(copy);
  final number = copy.number.trim().isEmpty ? 'GRN' : copy.number.trim();
  await Printing.layoutPdf(name: 'GRN $number', onLayout: (_) async => bytes);
}

Future<Uint8List> buildGrnPdfBytes(GrnPrintCopy copy) async {
  final document = pw.Document();
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(22, 18, 22, 18),
      build: (context) => _grnPages(copy),
    ),
  );
  return document.save();
}

const _border = PdfColors.black;

List<pw.Widget> _grnPages(GrnPrintCopy copy) {
  final right = _rightMeta(copy);
  return [
    pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('RECEIVER COPY', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
    ),
    pw.Center(
      child: pw.Text(
        copy.companyName.isEmpty ? 'GOODS RECEIPT NOTE (GRN)' : copy.companyName,
        style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
      ),
    ),
    if (copy.companyAddress.isNotEmpty)
      pw.Center(child: pw.Text(copy.companyAddress, style: const pw.TextStyle(fontSize: 8), textAlign: pw.TextAlign.center)),
    if (copy.gstNumber.isNotEmpty)
      pw.Center(child: pw.Text('GSTIN: ${copy.gstNumber}', style: const pw.TextStyle(fontSize: 8))),
    pw.SizedBox(height: 4),
    pw.Divider(color: _border, thickness: 0.6),
    pw.Center(
      child: pw.Text(
        'GOODS RECEIPT NOTE (GRN)',
        style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, letterSpacing: 0.6),
      ),
    ),
    pw.SizedBox(height: 6),
    pw.Container(
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _border, width: 0.7)),
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: pw.Table(
        columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(2)},
        children: [
          pw.TableRow(
            verticalAlignment: pw.TableCellVerticalAlignment.top,
            children: [
              pw.Padding(padding: const pw.EdgeInsets.only(right: 10), child: _party(copy)),
              _meta(right),
            ],
          ),
        ],
      ),
    ),
    pw.SizedBox(height: 8),
    ..._itemTables(copy.items),
    pw.SizedBox(height: 8),
    _footer(copy),
  ];
}

pw.Widget _party(GrnPrintCopy copy) {
  final address = _value(copy, const ['VendorAddress', 'Address', 'CurrAddStreet']);
  final state = _value(copy, const ['State', 'VendorState', 'CurrAddState']);
  final gst = _value(copy, const ['VendorGstNo', 'GstNo', 'GSTNo']);
  final category = _value(copy, const ['CategoryName']);
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      _metaLine('Name', copy.vendor),
      if (address.isNotEmpty) _metaLine('Address', address),
      if (state.isNotEmpty) _metaLine('State', state),
      if (gst.isNotEmpty) _metaLine('GSTIN', gst),
      if (category.isNotEmpty) _metaLine('Category', category),
    ],
  );
}

pw.Widget _meta(List<(String, String)> rows) {
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [for (final row in rows) _metaLine(row.$1, row.$2)],
  );
}

pw.Widget _metaLine(String label, String value) {
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.RichText(
      text: pw.TextSpan(
        children: [
          pw.TextSpan(text: '$label : ', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
          pw.TextSpan(text: value.isEmpty ? '-' : value, style: const pw.TextStyle(fontSize: 8)),
        ],
      ),
    ),
  );
}

List<(String, String)> _rightMeta(GrnPrintCopy copy) {
  final number = _value(copy, const ['GRNNo', 'InvoiceNo']);
  final date = copy.date.isNotEmpty ? copy.date : _value(copy, const ['PurchaseDate']);
  final rows = <(String, String)>[
    ('GRN No.', number.isEmpty ? copy.number : number),
    ('GRN Date', date),
  ];
  void add(String label, List<String> keys) {
    final value = _value(copy, keys);
    if (value.isNotEmpty) rows.add((label, value));
  }

  add('Inward No.', const ['InwardNo']);
  add('PO No.', const ['PurchaseOrderNo']);
  add('Branch', const ['BranchName']);
  add('Delivery Date', const ['DeliveryDate']);
  add('Lot No.', const ['LotNumber']);
  final balance = _moneyOrEmpty(_value(copy, const ['BalanceAmount', 'BalanceAmt']));
  if (balance.isNotEmpty && balance != '0.00') rows.add(('Balance Amt', balance));
  if (rows.length == 2 && copy.lot.isNotEmpty) rows.add(('Lot No.', copy.lot));
  return rows;
}

List<pw.Widget> _itemTables(List<StockItem> items) {
  if (items.isEmpty) return [_itemTable(const [], showTotal: true)];
  const size = 8;
  final tables = <pw.Widget>[];
  for (var start = 0; start < items.length; start += size) {
    final end = start + size > items.length ? items.length : start + size;
    tables.add(_itemTable(items.sublist(start, end), showTotal: end == items.length, totalItems: items));
    if (end != items.length) tables.add(pw.SizedBox(height: 6));
  }
  return tables;
}

pw.Widget _itemTable(List<StockItem> items, {required bool showTotal, List<StockItem>? totalItems}) {
  const headers = [
    'Product',
    'Category',
    'Purity',
    'Qty',
    'Gross',
    'Net',
    'St Wt',
    'St Amt',
    'Dia Amt',
    'Making',
    'Rate',
    'Amount',
  ];
  final data = <List<String>>[];
  for (final item in items) {
    final rowQty = _num(item, const ['quantity', 'pieces', 'qty'], 1);
    final rowGross = _num(item, const ['grosswt', 'grossweight'], _parse(item.gross));
    final rowNet = _num(item, const ['netwt', 'netweight'], _parse(item.net));
    final rowStoneWt = _num(item, const ['stonewt', 'totalstoneweight', 'stoneweight']);
    final rowStoneAmt = _num(item, const ['stoneamount', 'stoneamt']);
    final rowDia = _num(item, const ['diamondamount', 'diamondamt']);
    final rowMaking = _num(item, const ['makingamt', 'makingfixedamt']);
    final rowAmount = _num(item, const ['totalitemamt', 'itemamt', 'totalitemamount']);
    data.add([
      _clip(item.name.isEmpty ? item.itemCode : item.name),
      _clip(_text(item, const ['categoryname', 'category'])),
      _clip(_text(item, const ['purityname', 'purity'])),
      _qty(rowQty),
      _wt(rowGross),
      _wt(rowNet),
      _wt(rowStoneWt),
      _amt(rowStoneAmt),
      _amt(rowDia),
      _amt(rowMaking),
      _amt(_num(item, const ['metalrate', 'ratepergram', 'rate'])),
      _amt(rowAmount),
    ]);
  }
  if (data.isEmpty) {
    data.add(List.generate(headers.length, (_) => ''));
  }
  if (showTotal) {
    final source = totalItems ?? items;
    var totalQty = 0.0;
    var totalGross = 0.0;
    var totalNet = 0.0;
    var totalStoneWt = 0.0;
    var totalStoneAmt = 0.0;
    var totalDiaAmt = 0.0;
    var totalMaking = 0.0;
    var totalAmount = 0.0;
    for (final item in source) {
      totalQty += _num(item, const ['quantity', 'pieces', 'qty'], 1);
      totalGross += _num(item, const ['grosswt', 'grossweight'], _parse(item.gross));
      totalNet += _num(item, const ['netwt', 'netweight'], _parse(item.net));
      totalStoneWt += _num(item, const ['stonewt', 'totalstoneweight', 'stoneweight']);
      totalStoneAmt += _num(item, const ['stoneamount', 'stoneamt']);
      totalDiaAmt += _num(item, const ['diamondamount', 'diamondamt']);
      totalMaking += _num(item, const ['makingamt', 'makingfixedamt']);
      totalAmount += _num(item, const ['totalitemamt', 'itemamt', 'totalitemamount']);
    }
    data.add([
      'Total',
      '',
      '',
      _qty(totalQty),
      _wt(totalGross),
      _wt(totalNet),
      _wt(totalStoneWt),
      _amt(totalStoneAmt),
      _amt(totalDiaAmt),
      _amt(totalMaking),
      '',
      _amt(totalAmount),
    ]);
  }
  return pw.TableHelper.fromTextArray(
    headers: headers,
    data: data,
    border: pw.TableBorder.all(color: _border, width: 0.5),
    headerStyle: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold),
    headerAlignment: pw.Alignment.center,
    cellStyle: const pw.TextStyle(fontSize: 6.5),
    cellAlignment: pw.Alignment.center,
    cellAlignments: const {0: pw.Alignment.centerLeft, 1: pw.Alignment.centerLeft},
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 3),
    headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
    columnWidths: const {
      0: pw.FlexColumnWidth(1.5),
      1: pw.FlexColumnWidth(1.1),
      2: pw.FlexColumnWidth(0.8),
      3: pw.FlexColumnWidth(0.55),
      4: pw.FlexColumnWidth(0.75),
      5: pw.FlexColumnWidth(0.75),
      6: pw.FlexColumnWidth(0.7),
      7: pw.FlexColumnWidth(0.75),
      8: pw.FlexColumnWidth(0.75),
      9: pw.FlexColumnWidth(0.75),
      10: pw.FlexColumnWidth(0.75),
      11: pw.FlexColumnWidth(1.05),
    },
  );
}

pw.Widget _footer(GrnPrintCopy copy) {
  final taxable = _firstAmount(copy, const ['TotalNetAmount', 'TotalTaxableAmount', 'TotalPurchaseAmount']);
  final gst = _firstAmount(copy, const ['TotalGSTAmount']);
  final discount = _firstAmount(copy, const ['Discount']);
  final net = _firstAmount(copy, const ['TotalPurchaseAmount', 'TotalNetAmount']);
  final payable = net > 0 ? net : taxable + gst - discount;
  final half = gst > 0 ? gst / 2 : 0.0;
  final rate = taxable > 0 && half > 0 ? (half / taxable * 100) : 0.0;
  final rateLabel = rate > 0 ? ' ${rate.toStringAsFixed(2)}%' : '';
  final remark = _value(copy, const ['Remark', 'Description']);
  final company = copy.companyName.isEmpty ? '' : 'For M/s. ${copy.companyName}';
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Text(_rupees(payable), style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      pw.Table(
        columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(2)},
        children: [
          pw.TableRow(
            verticalAlignment: pw.TableCellVerticalAlignment.top,
            children: [
              pw.Padding(padding: const pw.EdgeInsets.only(right: 8), child: _paymentTable()),
              _summaryTable(
                taxable: taxable,
                payable: payable,
                discount: discount,
                half: half,
                rateLabel: rateLabel,
              ),
            ],
          ),
        ],
      ),
      pw.SizedBox(height: 8),
      _metaLine('Remarks', remark),
      pw.SizedBox(height: 16),
      pw.Table(
        columnWidths: const {0: pw.FlexColumnWidth(1), 1: pw.FlexColumnWidth(1)},
        children: [
          pw.TableRow(
            verticalAlignment: pw.TableCellVerticalAlignment.top,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(width: 140, height: 0.6, color: _border),
                  pw.SizedBox(height: 3),
                  pw.Text('Receiver Signature', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Container(width: 140, height: 0.6, color: _border),
                  pw.SizedBox(height: 3),
                  pw.Text(company, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold), textAlign: pw.TextAlign.right),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

pw.Widget _paymentTable() {
  return pw.TableHelper.fromTextArray(
    headers: const ['By Cash', 'By Cheque', 'By UPI', 'Other'],
    data: const [
      ['', '', '', ''],
    ],
    border: pw.TableBorder.all(color: _border, width: 0.5),
    headerStyle: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold),
    headerAlignment: pw.Alignment.center,
    cellStyle: const pw.TextStyle(fontSize: 7),
    cellAlignment: pw.Alignment.center,
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 4),
    headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
    columnWidths: const {
      0: pw.FlexColumnWidth(1),
      1: pw.FlexColumnWidth(1),
      2: pw.FlexColumnWidth(1),
      3: pw.FlexColumnWidth(1),
    },
  );
}

pw.Widget _summaryTable({
  required double taxable,
  required double payable,
  required double discount,
  required double half,
  required String rateLabel,
}) {
  return pw.Table(
    border: pw.TableBorder.all(color: _border, width: 0.5),
    columnWidths: const {0: pw.FlexColumnWidth(1.5), 1: pw.FlexColumnWidth(1)},
    children: [
      _sumRow('Taxable / Item Total', _amt(taxable > 0 ? taxable : payable)),
      _sumRow('Discount', _amt(discount)),
      _sumRow('CGST$rateLabel', _amt(half)),
      _sumRow('SGST$rateLabel', _amt(half)),
      _sumRow('Net Payable', _amt(payable), bold: true),
    ],
  );
}

pw.TableRow _sumRow(String label, String amount, {bool bold = false}) {
  final style = pw.TextStyle(fontSize: 7.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
  return pw.TableRow(
    children: [
      pw.Padding(padding: const pw.EdgeInsets.all(3), child: pw.Text(label, style: style)),
      pw.Padding(
        padding: const pw.EdgeInsets.all(3),
        child: pw.Text(amount, textAlign: pw.TextAlign.right, style: style),
      ),
    ],
  );
}

String _clip(String value) {
  final text = value.replaceAll('\n', ' ').trim();
  if (text.length <= 22) return text;
  return '${text.substring(0, 21)}...';
}

String _value(GrnPrintCopy copy, List<String> keys) {
  for (final key in keys) {
    final direct = copy.values[key];
    if (direct != null && direct.trim().isNotEmpty && direct.trim() != 'null') return direct.trim();
    final wanted = key.toLowerCase();
    for (final entry in copy.values.entries) {
      if (entry.key.toLowerCase() == wanted && entry.value.trim().isNotEmpty && entry.value.trim() != 'null') {
        return entry.value.trim();
      }
    }
  }
  return '';
}

String _text(StockItem item, List<String> keys) {
  for (final key in keys) {
    final value = item.extras[key];
    if (value != null && value.trim().isNotEmpty && value.trim() != 'null') return value.trim();
  }
  return '';
}

double _num(StockItem item, List<String> keys, [double fallback = 0]) {
  final text = _text(item, keys);
  return text.isEmpty ? fallback : _parse(text);
}

double _parse(String raw) => double.tryParse(raw.replaceAll(',', '').trim()) ?? 0;

double _firstAmount(GrnPrintCopy copy, List<String> keys) => _parse(_value(copy, keys));

String _qty(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(3);
}

String _wt(double value) => value.toStringAsFixed(3);

String _amt(double value) => value.toStringAsFixed(2);

String _moneyOrEmpty(String raw) {
  if (raw.isEmpty) return '';
  return _parse(raw).toStringAsFixed(2);
}

String _rupees(double amount) {
  if (amount <= 0) return '';
  final rupees = amount.floor();
  final paise = ((amount - rupees) * 100).round();
  final words = _indian(rupees);
  if (paise == 0) return 'Rupees $words Only';
  return 'Rupees $words and ${_indian(paise)} Paise Only';
}

String _indian(int value) {
  if (value == 0) return 'Zero';
  const ones = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen'];
  const tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];
  String underHundred(int number) {
    if (number < 20) return ones[number];
    final ten = tens[number ~/ 10];
    final one = ones[number % 10];
    return one.isEmpty ? ten : '$ten $one';
  }

  String underThousand(int number) {
    if (number < 100) return underHundred(number);
    final hundred = '${ones[number ~/ 100]} Hundred';
    final rest = number % 100;
    return rest == 0 ? hundred : '$hundred ${underHundred(rest)}';
  }

  final parts = <String>[];
  final crore = value ~/ 10000000;
  value %= 10000000;
  final lakh = value ~/ 100000;
  value %= 100000;
  final thousand = value ~/ 1000;
  value %= 1000;
  if (crore > 0) parts.add('${underThousand(crore)} Crore');
  if (lakh > 0) parts.add('${underHundred(lakh)} Lakh');
  if (thousand > 0) parts.add('${underHundred(thousand)} Thousand');
  if (value > 0) parts.add(underThousand(value));
  return parts.join(' ');
}

Future<void> printGrnOnPos(GrnPrintCopy copy) async {
  try {
    Future<void> line(String text, {bool bold = false, bool center = false}) {
      return SunmiPrinter.printText(
        text,
        style: SunmiTextStyle(
          bold: bold,
          align: center ? SunmiPrintAlign.CENTER : SunmiPrintAlign.LEFT,
          fontSize: bold ? 28 : 22,
        ),
      );
    }

    await line(copy.companyName.isEmpty ? 'GRN' : copy.companyName, bold: true, center: true);
    if (copy.companyAddress.isNotEmpty) await line(copy.companyAddress, center: true);
    await line('--------------------------------');
    await line('Vendor: ${copy.vendor}');
    if (copy.number.isNotEmpty) await line('Voucher: ${copy.number}');
    if (copy.date.isNotEmpty) await line('Date: ${copy.date}');
    if (copy.lot.isNotEmpty) await line('Lot No: ${copy.lot}');
    await line('Bill Amt: ${copy.bill}');
    await line('Pcs: ${copy.pieces}  Gross: ${copy.gross}');
    await line('Net: ${copy.net}');
    await line('--------------------------------');
    for (final item in copy.items) {
      final title = item.name.isEmpty ? item.itemCode : item.name;
      await line(title);
      await line('G ${item.gross}  N ${item.net}');
    }
    await SunmiPrinter.lineWrap(3);
    await SunmiPrinter.cutPaper();
  } catch (_) {
    throw Exception('POS printer is not available on this device');
  }
}
