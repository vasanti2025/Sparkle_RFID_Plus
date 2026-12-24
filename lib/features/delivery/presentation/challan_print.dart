import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/di/injection.dart';
import '../../../core/session/app_session.dart';
import '../../../core/theme/app_haptics.dart';
import '../../../core/utils/result.dart';
import '../data/delivery_challan_api.dart';
import 'bluetooth_printer.dart';

class ChallanPrintItem {
  const ChallanPrintItem({
    required this.itemName,
    required this.pcs,
    required this.grossWt,
    required this.stoneWt,
    required this.netWt,
    required this.stoneAmt,
    required this.itemAmount,
  });

  final String itemName;
  final int pcs;
  final String grossWt;
  final String stoneWt;
  final String netWt;
  final String stoneAmt;
  final String itemAmount;
}

class ChallanPrintData {
  const ChallanPrintData({
    required this.customerName,
    required this.phone,
    required this.createdDateTime,
    required this.branchName,
    required this.items,
    required this.totalNetAmount,
  });

  final String customerName;
  final String phone;
  final String createdDateTime;
  final String branchName;
  final List<ChallanPrintItem> items;
  final String totalNetAmount;
}

ChallanPrintData challanPrintDataFromRecord(ChallanRecord row) {
  return ChallanPrintData(
    customerName: row.customer,
    phone: _first(row.fields, const ['phone', 'Mobile', 'mobile', 'Phone']),
    createdDateTime: _first(row.fields, const ['CreatedOn', 'createdOn', 'ChallanDate', 'date']).isEmpty
        ? row.date
        : _first(row.fields, const ['CreatedOn', 'createdOn', 'ChallanDate', 'date']),
    branchName: row.fields['branch'] ?? row.fields['BranchName'] ?? '',
    items: [for (final line in row.items) challanPrintItem(line)],
    totalNetAmount: _first(row.fields, const ['TotalNetAmount', 'totalNetAmount', 'TotalAmount']),
  );
}

ChallanPrintItem challanPrintItem(Map<String, String> line) {
  final design = _first(line, const ['DesignName', 'designName', 'design']);
  return ChallanPrintItem(
    itemName: design.isNotEmpty ? design : _first(line, const ['itemName', 'ProductName', 'name']),
    pcs: int.tryParse(_first(line, const ['Pieces', 'pieces', 'qty', 'Quantity', 'Qty'])) ?? 0,
    grossWt: _first(line, const ['GrossWt', 'grossWt', 'gross'], '0.000 gm'),
    stoneWt: _first(line, const ['TotalStoneWeight', 'stoneWt', 'StoneWt'], '0 gm'),
    netWt: _first(line, const ['NetWt', 'netWt', 'net'], '0.000 gm'),
    stoneAmt: _first(line, const ['StoneAmount', 'TotalStoneAmount', 'stoneAmt'], '0.00'),
    itemAmount: _first(line, const ['ItemAmount', 'amount', 'Amount', 'TotalItemAmount'], '0.00'),
  );
}

String resolveChallanPrintHeader(String companyName) {
  if (AppSession.clientCode.toUpperCase() == 'LS000053') return 'Rough Estimation';
  final company = companyName.trim();
  if (company.isNotEmpty) return company;
  final branch = AppSession.branchName.trim();
  if (branch.isNotEmpty) return branch;
  return 'Company';
}

bool usesLs000058PrintLayout() => AppSession.clientCode.toUpperCase() == 'LS000058';

Future<ChallanRecord> ensureFullChallan(ChallanRecord row) async {
  if (row.items.isNotEmpty) return row;
  final rows = await DeliveryChallanApi().load();
  for (final item in rows) {
    if (item.id == row.id) return item;
  }
  return row;
}

Future<String> loadChallanCompanyName() async {
  if (!Injection.ready || AppSession.clientCode.isEmpty) return '';
  final company = await Injection.quotations.companyProfile(AppSession.clientCode);
  if (company is Success<({String name, String address, String gst})>) {
    return company.data.name;
  }
  return '';
}

Future<void> printChallanPdf(ChallanPrintData data) async {
  final document = _challanPdf(data);
  await Printing.layoutPdf(
    name: 'Delivery Challan',
    onLayout: (_) => document.save(),
  );
}

Future<void> showChallanPrintDialog(
  BuildContext context, {
  required ChallanPrintData data,
  required String companyName,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _ChallanPrintDialog(data: data, companyName: companyName),
  );
}

class _ChallanPrintDialog extends StatefulWidget {
  const _ChallanPrintDialog({required this.data, required this.companyName});

  final ChallanPrintData data;
  final String companyName;

  @override
  State<_ChallanPrintDialog> createState() => _ChallanPrintDialogState();
}

class _ChallanPrintDialogState extends State<_ChallanPrintDialog> {
  var _bluetooth = false;
  var _connected = false;
  var _status = 'Not connected';
  var _busy = false;
  List<BluetoothPrinterDevice> _devices = const [];

  @override
  void dispose() {
    BluetoothPrinter.disconnect();
    super.dispose();
  }

  Future<void> _viewPdf() async {
    try {
      await printChallanPdf(widget.data);
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'PDF not generated');
    }
  }

  Future<void> _loadDevices() async {
    setState(() {
      _busy = true;
      _status = 'Select printer device';
    });
    try {
      final devices = await BluetoothPrinter.bondedDevices();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _busy = false;
        _status = devices.isEmpty ? 'No paired Bluetooth devices found' : 'Select printer device';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = _message(error);
      });
    }
  }

  Future<void> _connect(BluetoothPrinterDevice device) async {
    setState(() {
      _busy = true;
      _connected = false;
      _devices = const [];
      _status = 'Connecting to ${device.name}...';
    });
    try {
      await BluetoothPrinter.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final message = await BluetoothPrinter.connect(device.address);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _connected = true;
        _status = message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _connected = false;
        _status = _message(error);
      });
    }
  }

  Future<void> _print() async {
    if (widget.data.items.isEmpty) {
      setState(() => _status = 'No items available to print');
      return;
    }
    setState(() => _busy = true);
    try {
      final message = await BluetoothPrinter.printLines(
        challanBluetoothLines(widget.data, resolveChallanPrintHeader(widget.companyName)),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = _message(error);
      });
    }
  }

  String _message(Object error) {
    if (error is PlatformException) {
      return (error.message ?? error.code).trim();
    }
    return '$error'.replaceFirst('Bad state: ', '').replaceFirst('StateError: ', '');
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      title: const Text('Print options', style: TextStyle(color: Color(0xFF20201F), fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _action('View PDF', _busy ? null : _viewPdf),
              const SizedBox(height: 10),
              _action('Bluetooth printer', () => setState(() => _bluetooth = true)),
              if (_bluetooth) ...[
                const SizedBox(height: 10),
                _action('Connect bluetooth printer', _busy ? null : _loadDevices),
                if (_devices.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9F8F6),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2DDD1)),
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final device in _devices)
                            ListTile(
                              dense: true,
                              title: Text(device.name, style: const TextStyle(fontSize: 13, color: Color(0xFF20201E))),
                              subtitle: Text(device.address, style: const TextStyle(fontSize: 11, color: Color(0xFF6D6B66))),
                              onTap: AppHaptics.press(() => _connect(device)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _action('Print challan', !_connected || _busy ? null : _print),
                const SizedBox(height: 8),
                Text(_status, style: const TextStyle(fontSize: 12, color: Color(0xFF6D6B66))),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: AppHaptics.press(() => Navigator.pop(context)),
          child: const Text('Cancel', style: TextStyle(color: Color(0xFF866526))),
        ),
      ],
    );
  }

  Widget _action(String label, VoidCallback? onTap) {
    return FilledButton(
      onPressed: onTap == null ? null : AppHaptics.press(onTap),
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF20201F),
        foregroundColor: const Color(0xFFF8F2E6),
        disabledBackgroundColor: const Color(0xFFDCD8D0),
      ),
      child: Text(label),
    );
  }
}

List<Map<String, Object?>> challanBluetoothLines(ChallanPrintData data, String companyName) {
  final special = usesLs000058PrintLayout();
  final lines = <Map<String, Object?>>[
    {'text': _safe(companyName, 'Company'), 'align': 'center', 'large': true},
    {'text': _divider(), 'align': 'left'},
    {'text': 'Name: ${_safe(data.customerName, '-')}', 'align': 'left'},
    {'text': 'Phone : ${_safe(data.phone, '-')}', 'align': 'left'},
    {'text': 'Date : ${_bluetoothDate(data.createdDateTime)}', 'align': 'right'},
    {'text': 'Status : Order Summary', 'align': 'right'},
    {'text': _divider(), 'align': 'left'},
  ];
  if (special) {
    lines.add({'text': _itemRowWeightStone('Sr No', 'Item Name', 'G.W', 'N.W', 'St.Amt'), 'align': 'left'});
  } else {
    lines.add({'text': _itemRow('Sr No', 'Item Name', 'PCS', 'G.W', 'N.W'), 'align': 'left'});
  }
  lines.add({'text': _divider(), 'align': 'left'});
  for (var index = 0; index < data.items.length; index++) {
    final item = data.items[index];
    lines.add({
      'text': special
          ? _itemRowWeightStone(
              '${index + 1}',
              _safe(item.itemName, '-'),
              _cleanWeight(item.grossWt),
              _cleanWeight(item.netWt),
              _cleanAmount(item.stoneAmt),
            )
          : _itemRow(
              '${index + 1}',
              _safe(item.itemName, '-'),
              '${item.pcs}',
              _cleanWeight(item.grossWt),
              _cleanWeight(item.netWt),
            ),
      'align': 'left',
    });
  }
  lines.add({'text': _divider(), 'align': 'left'});
  final grandPcs = data.items.fold<int>(0, (sum, item) => sum + item.pcs);
  final grandGross = data.items.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanWeight(item.grossWt)) ?? 0));
  final grandNet = data.items.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanWeight(item.netWt)) ?? 0));
  final grandStone = data.items.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanAmount(item.stoneAmt)) ?? 0));
  if (special) {
    lines.add({
      'text': _summaryRowWeightStone(
        'Total',
        '',
        grandGross.toStringAsFixed(3),
        grandNet.toStringAsFixed(3),
        grandStone.toStringAsFixed(2),
      ),
      'align': 'left',
    });
  } else {
    lines.add({
      'text': _summaryRow('Total', '', '$grandPcs', grandGross.toStringAsFixed(3), grandNet.toStringAsFixed(3)),
      'align': 'left',
    });
  }
  lines
    ..add({'text': _divider(), 'align': 'left'})
    ..add({'text': '', 'align': 'left'});
  if (special) {
    lines.add({'text': _summaryRowWeightStone('Sr No', 'Item Name', 'T.G.W', 'T.N.W', 'T.St.A'), 'align': 'left'});
  } else {
    lines.add({'text': _summaryRow('Sr No', 'Item Name', 'T.P', 'T.G.W', 'T.N.W'), 'align': 'left'});
  }
  lines.add({'text': _divider(), 'align': 'left'});
  if (special) {
    final grouped = _groupWeightStone(data.items);
    for (var index = 0; index < grouped.length; index++) {
      final row = grouped[index];
      lines.add({
        'text': _summaryRowWeightStone(
          '${index + 1}',
          row.name,
          row.gross.toStringAsFixed(3),
          row.net.toStringAsFixed(3),
          row.stone.toStringAsFixed(2),
        ),
        'align': 'left',
      });
    }
    lines
      ..add({'text': _divider(), 'align': 'left'})
      ..add({
        'text': _summaryRowWeightStone(
          'Total',
          '',
          grouped.fold<double>(0, (sum, row) => sum + row.gross).toStringAsFixed(3),
          grouped.fold<double>(0, (sum, row) => sum + row.net).toStringAsFixed(3),
          grouped.fold<double>(0, (sum, row) => sum + row.stone).toStringAsFixed(2),
        ),
        'align': 'left',
      });
  } else {
    final grouped = _groupDefault(data.items);
    for (var index = 0; index < grouped.length; index++) {
      final row = grouped[index];
      lines.add({
        'text': _summaryRow(
          '${index + 1}',
          row.name,
          '${row.pcs}',
          row.gross.toStringAsFixed(3),
          row.net.toStringAsFixed(3),
        ),
        'align': 'left',
      });
    }
    lines
      ..add({'text': _divider(), 'align': 'left'})
      ..add({
        'text': _summaryRow(
          'Total',
          '',
          '${grouped.fold<int>(0, (sum, row) => sum + row.pcs)}',
          grouped.fold<double>(0, (sum, row) => sum + row.gross).toStringAsFixed(3),
          grouped.fold<double>(0, (sum, row) => sum + row.net).toStringAsFixed(3),
        ),
        'align': 'left',
      });
  }
  lines.add({'text': _divider(), 'align': 'left'});
  if (special) {
    final total = double.tryParse(data.totalNetAmount) ?? 0;
    final amount = total > 0
        ? total
        : data.items.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanAmount(item.itemAmount)) ?? 0));
    lines
      ..add({'text': '', 'align': 'left'})
      ..add({'text': _totalAmountRow(amount.toStringAsFixed(2)), 'align': 'left'})
      ..add({'text': _divider(), 'align': 'left'});
  }
  return lines;
}

pw.Document _challanPdf(ChallanPrintData data) {
  final document = pw.Document();
  final regular = pw.Font.courier();
  final bold = pw.Font.courierBold();
  final text = pw.TextStyle(font: regular, fontSize: 10);
  final header = pw.TextStyle(font: bold, fontSize: 10);
  final date = _pdfDate(data.createdDateTime);
  final name = data.customerName.trim().isEmpty ? data.branchName : data.customerName;
  final grouped = <String, List<ChallanPrintItem>>{};
  for (final item in data.items) {
    grouped.putIfAbsent(item.itemName, () => []).add(item);
  }

  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      header: (_) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 12),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(name, style: text),
                  pw.SizedBox(height: 6),
                  pw.Text('Phone : ${data.phone}', style: text),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('Date: $date', style: text),
                pw.SizedBox(height: 6),
                pw.Text('Status: Order Summary', style: text),
              ],
            ),
          ],
        ),
      ),
      build: (_) => [
        _pdfTable(
          headers: const ['S.No', 'Item Name', 'Pcs', 'Gross Wt', 'Stone Wt', 'Net Wt', 'Amount'],
          rows: [
            for (var index = 0; index < data.items.length; index++)
              [
                '${index + 1}',
                data.items[index].itemName,
                '${data.items[index].pcs}',
                _pdfWeight(data.items[index].grossWt),
                _pdfWeight(data.items[index].stoneWt),
                _pdfWeight(data.items[index].netWt),
                _pdfAmount(data.items[index].itemAmount),
              ],
          ],
          text: text,
          headerStyle: header,
          flex: const [0.08, 0.30, 0.08, 0.14, 0.14, 0.14, 0.12],
        ),
        pw.SizedBox(height: 18),
        _pdfTable(
          headers: const ['Item Name', 'Total Pcs', 'Total Gross Wt', 'Total Net Wt'],
          rows: [
            for (final entry in grouped.entries)
              [
                entry.key,
                '${entry.value.fold<int>(0, (sum, item) => sum + item.pcs)}',
                _formatWeight(entry.value.fold<double>(0, (sum, item) => sum + _safeDouble(item.grossWt))),
                _formatWeight(entry.value.fold<double>(0, (sum, item) => sum + _safeDouble(item.netWt))),
              ],
          ],
          text: text,
          headerStyle: header,
          flex: const [0.35, 0.20, 0.23, 0.22],
        ),
      ],
    ),
  );
  return document;
}

pw.Widget _pdfTable({
  required List<String> headers,
  required List<List<String>> rows,
  required pw.TextStyle text,
  required pw.TextStyle headerStyle,
  required List<double> flex,
}) {
  pw.Widget cell(String value, {required bool head, required bool left}) {
    return pw.Container(
      alignment: left ? pw.Alignment.centerLeft : pw.Alignment.center,
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      color: head ? const PdfColor.fromInt(0xFFF2F2F2) : null,
      child: pw.Text(value, style: head ? headerStyle : text),
    );
  }

  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.black, width: 1),
    columnWidths: {
      for (var index = 0; index < flex.length; index++) index: pw.FlexColumnWidth(flex[index]),
    },
    children: [
      pw.TableRow(
        children: [
          for (var index = 0; index < headers.length; index++)
            cell(headers[index], head: true, left: index == (headers.length == 7 ? 1 : 0)),
        ],
      ),
      for (final row in rows)
        pw.TableRow(
          children: [
            for (var index = 0; index < row.length; index++)
              cell(row[index], head: false, left: index == (headers.length == 7 ? 1 : 0)),
          ],
        ),
    ],
  );
}

String _first(Map<String, String> values, List<String> keys, [String fallback = '']) {
  for (final key in keys) {
    final value = values[key]?.trim() ?? '';
    if (value.isNotEmpty && value.toLowerCase() != 'null') return value;
  }
  return fallback;
}

String _safe(String value, String fallback) {
  final text = value.trim();
  return text.isEmpty ? fallback : text;
}

double _safeDouble(String value) {
  final clean = value.trim().replaceAll(RegExp(r'[^0-9.\-]'), '');
  return double.tryParse(clean) ?? 0;
}

String _pdfWeight(String value) => _formatWeight(_safeDouble(value));

String _formatWeight(double value) {
  var text = value.toStringAsFixed(3);
  while (text.contains('.') && (text.endsWith('0') || text.endsWith('.'))) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

String _pdfAmount(String value) => _safeDouble(value).toStringAsFixed(1);

String _pdfDate(String raw) {
  final formatted = _formatDdMMyyyy(raw, pdfStrict: true);
  if (formatted != '-') return _dateOnly(formatted);
  return _dateOnly(raw);
}

String _bluetoothDate(String raw) {
  final formatted = _formatDdMMyyyy(raw, pdfStrict: false);
  return formatted.isEmpty ? _safe(raw, '-') : formatted;
}

String _dateOnly(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';
  if (text.contains('T')) return text.split('T').first;
  if (text.contains(' ')) return text.split(' ').first;
  return text;
}

String _formatDdMMyyyy(String raw, {required bool pdfStrict}) {
  final text = raw.trim();
  if (text.isEmpty) return pdfStrict ? '-' : '-';
  final iso = DateTime.tryParse(text);
  if (iso != null) return _ddMMyyyy(iso);
  final spaced = RegExp(r'^(\d{2})-(\d{2})-(\d{4})(?:[ T](\d{2}):(\d{2}))?').firstMatch(text);
  if (spaced != null) {
    if (pdfStrict && spaced.group(4) == null) return '-';
    return '${spaced.group(1)}-${spaced.group(2)}-${spaced.group(3)}';
  }
  return pdfStrict ? '-' : text;
}

String _ddMMyyyy(DateTime value) {
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  return '$day-$month-${value.year}';
}

String _cleanWeight(String value) {
  final raw = value.replaceAll(RegExp('gm', caseSensitive: false), '').replaceAll(RegExp('g', caseSensitive: false), '').trim();
  return (double.tryParse(raw) ?? 0).toStringAsFixed(3);
}

String _cleanAmount(String value) {
  return (double.tryParse(value.replaceAll(',', '').trim()) ?? 0).toStringAsFixed(2);
}

String _divider() => '--------------------------------';

String _padRight(String value, int length) {
  final text = value.trim();
  if (text.length >= length) return text.substring(0, length);
  return text + (' ' * (length - text.length));
}

String _padLeft(String value, int length) {
  final text = value.trim();
  if (text.length >= length) return text.substring(0, length);
  return (' ' * (length - text.length)) + text;
}

String _fitItemName(String value, int length) {
  final text = _safe(value, '-');
  return text.length > length ? text.substring(0, length) : text;
}

String _itemRow(String sno, String itemName, String pcs, String grossWt, String netWt) {
  return _padRight(sno, 7) + _padRight(_fitItemName(itemName, 16), 16) + _padLeft(pcs, 4) + _padLeft(grossWt, 10) + _padLeft(netWt, 10);
}

String _itemRowWeightStone(String sno, String itemName, String grossWt, String netWt, String stoneAmt) {
  return _padRight(sno, 7) + _padRight(_fitItemName(itemName, 12), 12) + _padLeft(grossWt, 8) + _padLeft(netWt, 8) + _padLeft(stoneAmt, 8);
}

String _summaryRow(String sno, String itemName, String totalPcs, String totalGrossWt, String totalNetWt) {
  return _itemRow(sno, itemName, totalPcs, totalGrossWt, totalNetWt);
}

String _summaryRowWeightStone(String sno, String itemName, String totalGrossWt, String totalNetWt, String totalStoneAmt) {
  return _itemRowWeightStone(sno, itemName, totalGrossWt, totalNetWt, totalStoneAmt);
}

String _totalAmountRow(String amount) {
  const label = 'Total Amount:';
  final value = _cleanAmount(amount);
  final gap = (32 - label.length - value.length).clamp(1, 32);
  return label + (' ' * gap) + value;
}

class _GroupRow {
  const _GroupRow({required this.name, required this.pcs, required this.gross, required this.net, this.stone = 0});
  final String name;
  final int pcs;
  final double gross;
  final double net;
  final double stone;
}

List<_GroupRow> _groupDefault(List<ChallanPrintItem> items) {
  final grouped = <String, List<ChallanPrintItem>>{};
  for (final item in items) {
    grouped.putIfAbsent(_safe(item.itemName, '-'), () => []).add(item);
  }
  return [
    for (final entry in grouped.entries)
      _GroupRow(
        name: entry.key,
        pcs: entry.value.fold<int>(0, (sum, item) => sum + item.pcs),
        gross: entry.value.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanWeight(item.grossWt)) ?? 0)),
        net: entry.value.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanWeight(item.netWt)) ?? 0)),
      ),
  ];
}

List<_GroupRow> _groupWeightStone(List<ChallanPrintItem> items) {
  final grouped = <String, List<ChallanPrintItem>>{};
  for (final item in items) {
    grouped.putIfAbsent(_safe(item.itemName, '-'), () => []).add(item);
  }
  return [
    for (final entry in grouped.entries)
      _GroupRow(
        name: entry.key,
        pcs: 0,
        gross: entry.value.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanWeight(item.grossWt)) ?? 0)),
        net: entry.value.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanWeight(item.netWt)) ?? 0)),
        stone: entry.value.fold<double>(0, (sum, item) => sum + (double.tryParse(_cleanAmount(item.stoneAmt)) ?? 0)),
      ),
  ];
}
