import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:sunmi_printer_plus/sunmi_printer_plus.dart';

import '../../../core/network/api_host.dart';
import '../../../core/pdf/pdf_open_util.dart';

const _tableRowsPerPage = 6;

/// Customer Order PDF. Opens in the device PDF viewer, same as the RFID app.
Future<void> printOrderPdf(Map<String, dynamic> orderRes) async {
  final bytes = await buildOrderPdfBytes(orderRes);
  final number = _orderNo(orderRes);
  final name = _customerName(orderRes);
  final fileName = 'Order_${number.isNotEmpty ? number : (name.isNotEmpty ? name : 'Customer')}';
  final opened = await PdfOpenUtil.openPdfBytes(bytes: bytes, fileName: fileName);
  if (opened) return;
  await Printing.sharePdf(bytes: bytes, filename: '$fileName.pdf');
}

/// Same machine printer the quotation POS option uses.
Future<void> printOrderOnPos(
  Map<String, dynamic> orderRes, {
  String companyName = '',
  String companyAddress = '',
  String gstNumber = '',
}) async {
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

    final customer = _customerName(orderRes);
    final number = _orderNo(orderRes);
    await line(companyName.trim().isEmpty ? 'ORDER' : companyName.trim(), bold: true, center: true);
    if (companyAddress.trim().isNotEmpty) await line(companyAddress.trim(), center: true);
    if (gstNumber.trim().isNotEmpty) await line('GSTN: ${gstNumber.trim()}', center: true);
    await line('--------------------------------');
    await line('Customer: ${customer.isEmpty ? '-' : customer}');
    await line('Order: ${number.isEmpty ? '-' : number}');
    final mobile = _customerMobile(orderRes);
    if (mobile != '-') await line('Phone: $mobile');
    await line('Date: ${_orderDate(orderRes)}');
    await line('--------------------------------');
    final items = orderRes['CustomOrderItem'] ?? orderRes['CustomOrderItems'] ?? orderRes['OrderItem'] ?? orderRes['Items'];
    if (items is List) {
      for (var i = 0; i < items.length; i++) {
        final raw = items[i];
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        await line('${i + 1}. ${_orderItemName(item)}', bold: true);
        await line('Gr ${_displayWt(item['GrossWt'])}  Net ${_displayWt(item['NetWt'])}  Qty ${_qty(item['Quantity'] ?? item['Pcs'])}');
        final size = _orderSize(item, orderRes);
        final remark = _orderRemark(item, orderRes);
        if (size != '-') await line('Size $size');
        if (remark != '-') await line(remark);
      }
    }
    final headerRemark = _headerRemark(orderRes, const <Map<String, dynamic>>[]);
    if (headerRemark != '-') {
      await line('--------------------------------');
      await line('Remark: $headerRemark');
    }
    await SunmiPrinter.lineWrap(3);
    await SunmiPrinter.cutPaper();
  } catch (_) {
    throw Exception('POS printer is not available on this device');
  }
}

Future<Uint8List> buildOrderPdfBytes(Map<String, dynamic> orderRes) async {
  final pdf = pw.Document();
  await _appendOrderPages(pdf, orderRes);
  return pdf.save();
}

Future<void> _appendOrderPages(pw.Document pdf, Map<String, dynamic> orderRes) async {
  final custName = _customerName(orderRes);
  final orderNo = _orderNo(orderRes);
  final itemsList = orderRes['CustomOrderItem'] ?? orderRes['CustomOrderItems'] ?? orderRes['OrderItem'] ?? orderRes['Items'];
  final tableRows = <_OrderPdfRow>[];
  final detailItems = <Map<String, dynamic>>[];

  if (itemsList is List) {
    for (var i = 0; i < itemsList.length; i++) {
      final raw = itemsList[i];
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      detailItems.add(item);
      final image = await _loadPdfThumbnail(_orderImagePath(item), large: false);
      tableRows.add(
        _OrderPdfRow(
          srNo: '${i + 1}',
          barCode: _orderBarCode(item),
          item: _orderItemName(item),
          image: image,
          colour: _orderColour(item),
          pt: _orderPt(item, orderRes),
          dwt: _orderDwt(item, orderRes),
          size: _orderSize(item, orderRes),
          netWt: _displayWt(item['NetWt']),
          remarks: _orderRemark(item, orderRes),
        ),
      );
    }
  }

  if (tableRows.isEmpty) {
    tableRows.add(
      const _OrderPdfRow(
        srNo: '-',
        barCode: '-',
        item: '-',
        image: null,
        colour: '-',
        pt: '-',
        dwt: '-',
        size: '-',
        netWt: '-',
        remarks: '-',
      ),
    );
  }

  for (var pageStart = 0; pageStart < tableRows.length; pageStart += _tableRowsPerPage) {
    final end = (pageStart + _tableRowsPerPage).clamp(0, tableRows.length);
    final pageRows = tableRows.sublist(pageStart, end);
    final isFirstPage = pageStart == 0;
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(18),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Center(
                child: pw.Text(
                  isFirstPage ? 'Customer Order' : 'Customer Order (continued)',
                  style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.SizedBox(height: 8),
              if (isFirstPage) ...[
                _summaryHeader(orderRes, custName, orderNo, detailItems),
                pw.SizedBox(height: 10),
              ],
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
                columnWidths: const {
                  0: pw.FlexColumnWidth(0.55),
                  1: pw.FlexColumnWidth(1.15),
                  2: pw.FlexColumnWidth(1.45),
                  3: pw.FlexColumnWidth(0.95),
                  4: pw.FlexColumnWidth(0.65),
                  5: pw.FlexColumnWidth(0.65),
                  6: pw.FlexColumnWidth(0.75),
                  7: pw.FlexColumnWidth(0.95),
                  8: pw.FlexColumnWidth(0.75),
                  9: pw.FlexColumnWidth(0.95),
                },
                children: [
                  _headerRow(),
                  ...pageRows.map(_dataRow),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  for (var i = 0; i < detailItems.length; i++) {
    final item = detailItems[i];
    final image = await _loadPdfThumbnail(_orderImagePath(item), large: true);
    _addItemPage(
      pdf: pdf,
      orderRes: orderRes,
      custName: custName,
      orderNo: _firstNonEmpty([item['OrderNo']?.toString(), orderRes['OrderNo']?.toString()]),
      item: item,
      image: image,
      itemIndex: i + 1,
      totalItems: detailItems.length,
    );
  }
}

pw.Widget _summaryHeader(
  Map<String, dynamic> orderRes,
  String custName,
  String orderNo,
  List<Map<String, dynamic>> items,
) {
  final net = _netTotal(items);
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      _grid(_line('PURCHASE ORDER NO', orderNo), right: _line('REMARKS', _headerRemark(orderRes, items))),
      _grid(_line('CLIENT / COMPANY NAME', custName.isEmpty ? '-' : custName)),
      _grid(_line('CITY / PLACE', _customerCity(orderRes))),
      _grid(_line('CONTACT PERSON', _contactPerson(orderRes, custName))),
      _grid(_line('MOBILE NO :', _customerMobile(orderRes)), right: _line('EMAIL', _customerEmail(orderRes))),
      _grid(
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _line('TOTAL ORDER WT', ''),
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Text(
                'Number of pcs as per DESIGN CODE / Total $net GMS',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ),
          ],
        ),
        right: _line('DATE', _orderDate(orderRes)),
      ),
    ],
  );
}

void _addItemPage({
  required pw.Document pdf,
  required Map<String, dynamic> orderRes,
  required String custName,
  required String orderNo,
  required Map<String, dynamic> item,
  required pw.MemoryImage? image,
  required int itemIndex,
  required int totalItems,
}) {
  pdf.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(20),
      build: (context) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Center(
              child: pw.Text('Customer Order', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 6),
            pw.Center(child: pw.Text('Item $itemIndex of $totalItems', style: const pw.TextStyle(fontSize: 10))),
            pw.SizedBox(height: 14),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      _line('Name', custName.isEmpty ? '-' : custName),
                      _line('Order No', orderNo.isEmpty ? '-' : orderNo),
                      _line('Design', _displayText(item['DesignName'] ?? item['CategoryName'])),
                      _line('RFID No', _displayText(item['RFIDCode'] ?? item['RfidCode'] ?? item['EPC'] ?? item['TIDNumber'])),
                      _line('Quantity', _qty(item['Quantity'] ?? item['Pcs'])),
                      _line('Bar Code', _orderBarCode(item)),
                      _line('Item', _orderItemName(item)),
                    ],
                  ),
                ),
                pw.SizedBox(width: 24),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      _line('Gross Wt', _displayWt(item['GrossWt'])),
                      _line('Stone Wt', _displayWt(item['StoneWt'] ?? item['TotalStoneWeight'])),
                      _line('Net Wt', _displayWt(item['NetWt'])),
                      _line('Colour', _orderColour(item)),
                      _line('PT', _orderPt(item, orderRes)),
                      _line('DWT', _orderDwt(item, orderRes)),
                      _line('Size', _orderSize(item, orderRes)),
                      _line('Remark', _orderRemark(item, orderRes)),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 20),
            if (image != null)
              pw.Expanded(child: pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)))
            else
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 24),
                child: pw.Center(
                  child: pw.Text(
                    'Image not available',
                    style: pw.TextStyle(fontSize: 12, fontStyle: pw.FontStyle.italic, color: PdfColors.grey700),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

pw.Widget _grid(pw.Widget left, {pw.Widget? right}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 2),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(flex: 3, child: left),
        if (right != null) ...[
          pw.SizedBox(width: 16),
          pw.Expanded(flex: 2, child: right),
        ],
      ],
    ),
  );
}

pw.Widget _line(String label, String value) {
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: pw.RichText(
      text: pw.TextSpan(
        children: [
          pw.TextSpan(text: '$label     : ', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
          pw.TextSpan(text: value.isEmpty ? '-' : value, style: const pw.TextStyle(fontSize: 11)),
        ],
      ),
    ),
  );
}

pw.TableRow _headerRow() {
  return pw.TableRow(
    children: [
      _cell('SR NO', header: true),
      _cell('Bar Code', header: true),
      _cell('Item', header: true, align: pw.TextAlign.left),
      _cell('IMAGE', header: true),
      _cell('COLOUR', header: true),
      _cell('PT', header: true),
      _cell('DWT', header: true),
      _cell('SIZE', header: true),
      _cell('NET WT', header: true),
      _cell('REMARKS', header: true, align: pw.TextAlign.left),
    ],
  );
}

pw.TableRow _dataRow(_OrderPdfRow row) {
  return pw.TableRow(
    children: [
      _cell(row.srNo),
      _cell(row.barCode, align: pw.TextAlign.left),
      _cell(row.item, align: pw.TextAlign.left),
      _imageCell(row.image),
      _cell(row.colour),
      _cell(row.pt),
      _cell(row.dwt),
      _cell(row.size, align: pw.TextAlign.left),
      _cell(row.netWt, align: pw.TextAlign.right),
      _cell(row.remarks, align: pw.TextAlign.left),
    ],
  );
}

pw.Widget _cell(String text, {bool header = false, pw.TextAlign align = pw.TextAlign.center}) {
  return pw.Container(
    color: header ? const PdfColor.fromInt(0xFFE8E8E8) : null,
    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 5),
    child: pw.Text(
      text,
      textAlign: align,
      maxLines: 3,
      style: pw.TextStyle(fontSize: header ? 8.5 : 8, fontWeight: header ? pw.FontWeight.bold : pw.FontWeight.normal),
    ),
  );
}

pw.Widget _imageCell(pw.MemoryImage? image) {
  return pw.Container(
    padding: const pw.EdgeInsets.all(3),
    height: 46,
    alignment: pw.Alignment.center,
    child: image != null
        ? pw.Image(image, width: 40, height: 40, fit: pw.BoxFit.contain)
        : pw.Text('-', style: const pw.TextStyle(fontSize: 8)),
  );
}

class _OrderPdfRow {
  const _OrderPdfRow({
    required this.srNo,
    required this.barCode,
    required this.item,
    required this.image,
    required this.colour,
    required this.pt,
    required this.dwt,
    required this.size,
    required this.netWt,
    required this.remarks,
  });

  final String srNo;
  final String barCode;
  final String item;
  final pw.MemoryImage? image;
  final String colour;
  final String pt;
  final String dwt;
  final String size;
  final String netWt;
  final String remarks;
}

String _customerName(Map<String, dynamic> order) {
  final customer = order['Customer'];
  if (customer is Map) {
    final map = Map<String, dynamic>.from(customer);
    final named = _firstNonEmpty([
      '${map['FirstName'] ?? ''} ${map['LastName'] ?? ''}'.trim(),
      map['CustomerName']?.toString(),
    ]);
    if (named.isNotEmpty) return named;
  }
  return _firstNonEmpty([order['CustomerName']?.toString()]);
}

String _orderNo(Map<String, dynamic> order) => _firstNonEmpty([order['OrderNo']?.toString(), order['InvoiceNo']?.toString()]);

String _pick(Map<String, dynamic> order, List<String> keys) {
  for (final key in keys) {
    final text = '${order[key] ?? ''}'.trim();
    if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
  }
  final customer = order['Customer'];
  if (customer is Map) {
    final map = Map<String, dynamic>.from(customer);
    for (final key in keys) {
      final text = '${map[key] ?? ''}'.trim();
      if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
    }
  }
  return '';
}

String _customerCity(Map<String, dynamic> order) {
  return _displayText(_firstNonEmpty([
    _pick(order, const ['CurrAddState']),
    _pick(order, const ['City']),
    _pick(order, const ['PerAddState']),
    _pick(order, const ['CurrAddTown', 'PerAddTown']),
    _pick(order, const ['Area']),
  ]));
}

String _contactPerson(Map<String, dynamic> order, String fallback) {
  final named = _firstNonEmpty([
    _pick(order, const ['ContactPerson', 'ContactName']),
    '${_pick(order, const ['FirstName'])} ${_pick(order, const ['LastName'])}'.trim(),
  ]);
  if (named.isNotEmpty) return named;
  return fallback.isEmpty ? '-' : fallback;
}

String _customerMobile(Map<String, dynamic> order) => _displayText(_pick(order, const ['Mobile', 'MobileNo']));

String _customerEmail(Map<String, dynamic> order) => _displayText(_firstNonEmpty([
  _pick(order, const ['Email']),
  _pick(order, const ['CustomerLoginId']),
]));

String _orderDate(Map<String, dynamic> order) {
  final raw = _firstNonEmpty([order['OrderDate']?.toString(), order['CreatedOn']?.toString()]);
  if (raw.isEmpty) return _formatDate(DateTime.now());
  final datePart = raw.split('T').first.trim();
  final parsed = DateTime.tryParse(datePart);
  if (parsed != null) return _formatDate(parsed);
  final dash = datePart.split('-');
  if (dash.length == 3) {
    final year = int.tryParse(dash[0]);
    final month = int.tryParse(dash[1]);
    final day = int.tryParse(dash[2]);
    if (year != null && month != null && day != null) return _formatDate(DateTime(year, month, day));
  }
  return datePart;
}

String _formatDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return '$day/$month/${date.year}';
}

String _headerRemark(Map<String, dynamic> order, List<Map<String, dynamic>> items) {
  final remark = _field(const {}, order, const ['Remark', 'Remarks', 'OrderRemark']);
  if (remark != null) return remark;
  final parts = <String>[];
  for (final item in items) {
    final text = _orderRemark(item, const {});
    if (text != '-' && !parts.contains(text)) parts.add(text);
  }
  return parts.isEmpty ? '-' : parts.join(', ');
}

String _netTotal(List<Map<String, dynamic>> items) {
  var net = 0.0;
  var found = false;
  for (final item in items) {
    final value = double.tryParse('${item['NetWt'] ?? ''}'.trim());
    if (value == null) continue;
    net += value;
    found = true;
  }
  return found ? net.toStringAsFixed(3) : '0.000';
}

String? _field(Map<String, dynamic> item, Map<String, dynamic> order, List<String> keys) {
  for (final key in keys) {
    if (!item.containsKey(key) || item[key] == null) continue;
    final text = item[key].toString().trim();
    if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
  }
  for (final key in keys) {
    if (!order.containsKey(key) || order[key] == null) continue;
    final text = order[key].toString().trim();
    if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
  }
  return null;
}

String _orderImagePath(Map<String, dynamic> item) => _field(item, const {}, const ['Image', 'Images', 'ImagePath', 'ProductImage']) ?? '';

String _orderBarCode(Map<String, dynamic> item) {
  return _displayText(_firstNonEmpty([
    item['RFIDCode']?.toString(),
    item['RfidCode']?.toString(),
    item['RFID']?.toString(),
    item['Rfid']?.toString(),
    item['BarCode']?.toString(),
    item['Barcode']?.toString(),
    item['BarcodeNumber']?.toString(),
    item['BarcodeNo']?.toString(),
  ]));
}

String _orderItemName(Map<String, dynamic> item) {
  return _displayText(_firstNonEmpty([
    item['ProductName']?.toString(),
    item['ProductCode']?.toString(),
    item['ItemName']?.toString(),
  ]));
}

String _orderColour(Map<String, dynamic> item) {
  return _displayText(_firstNonEmpty([
    item['DesignName']?.toString(),
    item['TypesOdColors']?.toString(),
    item['Colour']?.toString(),
    item['Color']?.toString(),
  ]));
}

String _orderPt(Map<String, dynamic> item, Map<String, dynamic> order) {
  final raw = _field(item, order, const ['HallmarkAmount', 'HallmarkAmt', 'HUIDAmount', 'PT']);
  if (raw == null || raw == '0' || raw == '0.0' || raw == '0.00') return '-';
  if (raw.toUpperCase().endsWith('PT')) return raw;
  return '${raw}PT';
}

String _orderDwt(Map<String, dynamic> item, Map<String, dynamic> order) {
  final raw = _field(item, order, const ['DiamondWt', 'DiamondWeight', 'TotalDiamondWeight', 'DWT']);
  if (raw == null) return '-';
  if (raw.toUpperCase().endsWith('CT')) return raw;
  return '${raw}CT';
}

String _orderSize(Map<String, dynamic> item, Map<String, dynamic> order) {
  return _field(item, order, const ['Size', 'ItemSize', 'Length']) ?? '-';
}

String _orderRemark(Map<String, dynamic> item, Map<String, dynamic> order) {
  final raw = _field(item, order, const ['Remark', 'Remarks', 'OrderRemark']);
  if (raw != null) return raw;
  final description = _field(item, const {}, const ['Description']);
  if (description == null) return '-';
  final size = _field(item, const {}, const ['Size', 'ItemSize']);
  if (size != null && description == size) return '-';
  return description;
}

String _qty(dynamic value) {
  final text = '${value ?? ''}'.trim();
  return text.isEmpty || text == 'null' ? '1' : text;
}

String _displayWt(dynamic value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty || text.toLowerCase() == 'null') return '-';
  return text;
}

String _displayText(dynamic value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty || text.toLowerCase() == 'null') return '-';
  return text;
}

String _firstNonEmpty(List<String?> values) {
  for (final value in values) {
    final text = value?.trim() ?? '';
    if (text.isNotEmpty && text != '0' && text.toLowerCase() != 'null') return text;
  }
  return '';
}

Future<pw.MemoryImage?> _loadPdfThumbnail(String rawImage, {required bool large}) async {
  final url = _imageUrl(rawImage);
  if (url.isEmpty) return null;
  try {
    final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
    final decoded = img.decodeImage(response.bodyBytes);
    if (decoded == null) return null;
    final target = large ? 480 : 72;
    final thumb = img.copyResize(decoded, width: target, height: target, interpolation: img.Interpolation.linear);
    final jpg = Uint8List.fromList(img.encodeJpg(thumb, quality: large ? 82 : 70));
    return pw.MemoryImage(jpg);
  } catch (_) {
    return null;
  }
}

String _imageUrl(String path) {
  final text = path.trim();
  if (text.isEmpty || text.toLowerCase() == 'null') return '';
  if (text.startsWith('http://') || text.startsWith('https://')) return text;
  final last = text.split(',').last.trim();
  if (last.isEmpty) return '';
  if (last.startsWith('http://') || last.startsWith('https://')) return last;
  var base = ApiHost.base.trim();
  if (base.isEmpty) return last;
  if (!base.endsWith('/')) base = '$base/';
  if (last.startsWith('/')) return '$base${last.substring(1)}';
  return '$base$last';
}
