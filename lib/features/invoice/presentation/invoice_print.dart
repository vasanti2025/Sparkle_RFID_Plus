import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/invoice_form.dart';
import '../invoice_models.dart';

Future<Uint8List> invoiceListPdf(InvoiceForm form) async {
  final document = pw.Document();
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 28),
      build: (context) => [
        pw.Text('Tax Invoice', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 8),
        pw.Text('Voucher No : ${form.invoiceNumber.isEmpty ? '-' : form.invoiceNumber}'),
        pw.Text('Invoice Date : ${formatInvoiceDate(form.invoiceDate)}'),
        pw.Text('Customer : ${form.customerName.isEmpty ? '-' : form.customerName}'),
        if (form.mobile.isNotEmpty) pw.Text('Mobile : ${form.mobile}'),
        pw.Text('Branch : ${form.branchName.isEmpty ? '-' : form.branchName}'),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
          headers: const ['Item', 'Gross Wt', 'Net Wt', 'Amount'],
          data: form.skus.isEmpty
              ? const [
                  ['-', '-', '-', '-'],
                ]
              : [
                  for (final sku in form.skus)
                    [
                      sku.itemCode.isEmpty ? (sku.oldGoldPurchase ? 'URD' : '-') : sku.itemCode,
                      grams(sku.grossWt),
                      grams(sku.netWt),
                      money(sku.oldGoldPurchase ? sku.amount : sku.totalItemAmount),
                    ],
                ],
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
          cellStyle: const pw.TextStyle(fontSize: 10),
        ),
        pw.SizedBox(height: 12),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('Invoice Amount : ${money(form.totals.totalTaxableAmount)}'),
              pw.Text('Tax : ${money(form.totals.totalGst)}'),
              pw.Text('Bill Amount : ${money(form.totals.totalBillAmount)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              pw.Text('Paid : ${money(form.totals.totalPaidAmount)}'),
              pw.Text('Balance : ${money(form.totals.totalBalanceAmount)}'),
            ],
          ),
        ),
      ],
    ),
  );
  return document.save();
}
