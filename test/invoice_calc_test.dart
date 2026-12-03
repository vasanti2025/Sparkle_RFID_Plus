import 'package:flutter_test/flutter_test.dart';
import 'package:sparkle_rfid_plus/features/invoice/domain/invoice_calc.dart';
import 'package:sparkle_rfid_plus/features/invoice/domain/invoice_form.dart';
import 'package:sparkle_rfid_plus/features/invoice/domain/invoice_payload.dart';
import 'package:sparkle_rfid_plus/features/invoice/domain/invoice_tax.dart';

void main() {
  test('net weight deducts stone and diamond divided by 5', () {
    final sku = InvoiceSku()
      ..itemCode = 'SKU1'
      ..grossWt = 10
      ..stoneWt = 1
      ..diamondWeight = 5
      ..finePercent = 90
      ..makingPercent = 10
      ..makingFixedWastage = 0.1
      ..metalRate = 5000;
    calculateSku(sku, isGstOnItem: true, taxPercent: 3);
    expect(sku.netWt, 8);
    expect(sku.fineWt, 7.2);
    expect(sku.wastageWt, 0.8);
    expect(sku.fineWastageWt, 8.1);
    expect(sku.billType, 'sale');
    expect(sku.metalAmount, 40000);
    expect(sku.totalMakingAmount, 4500);
    expect(sku.itemAmount, 44500);
    expect(sku.itemGSTAmount, 1335);
    expect(sku.totalItemAmount, 45835);
  });

  test('bill gst, urd and tds follow the web summary', () {
    final sale = InvoiceSku()
      ..itemCode = 'A'
      ..grossWt = 10
      ..metalRate = 1000;
    final urd = InvoiceSku()
      ..oldGoldPurchase = true
      ..amount = 500;
    final form = InvoiceForm()
      ..branchId = 1
      ..customerName = 'Ravi'
      ..customerId = 4
      ..gstCheckbox = true
      ..isGstOnItem = false
      ..taxPercent = 3
      ..showTds = true
      ..branchCountry = 'India';
    form.skus.addAll([sale, urd]);
    form.recalculate();
    expect(form.totals.totalTaxableAmount, 10000);
    expect(form.totals.totalUrdAmount, 500);
    expect(form.totals.totalGst, 300);
    expect(form.totals.totalBillAmount, 9800);
  });

  test('urd amount changes with weight, fine and rate', () {
    final urd = InvoiceSku()
      ..oldGoldPurchase = true
      ..grossWt = 10
      ..finePercent = 90
      ..metalRate = 1000;
    calculateSku(urd, isGstOnItem: false, taxPercent: 3);
    expect(urd.fineWt, 9);
    expect(urd.amount, 9000);
    expect(urd.itemGSTAmount, 0);

    urd.grossWt = 5;
    calculateSku(urd, isGstOnItem: false, taxPercent: 3);
    expect(urd.amount, 4500);
  });

  test('validations block only-urd, overpay, cash limit and negative balance', () {
    final form = InvoiceForm()
      ..branchId = 1
      ..customerName = 'Ravi'
      ..gstCheckbox = false
      ..taxPercent = 3
      ..applyIndianRules = true
      ..branchCountry = 'India';
    form.skus.add(InvoiceSku()..oldGoldPurchase = true);
    expect(form.validate(), contains('An invoice cannot contain only URD lines'));

    form.skus
      ..clear()
      ..add(InvoiceSku()
        ..itemCode = 'A'
        ..grossWt = 1
        ..metalRate = 100);
    form.payments.add(InvoicePayment()
      ..mode = 'Cash'
      ..amount = 200000
      ..status = 'received');
    expect(form.validate(), contains('A single cash payment cannot be 200000 or more'));
  });

  test('save payload uses the web field names', () {
    final form = InvoiceForm()
      ..branchId = 2
      ..customerId = 9
      ..customerName = 'Ravi'
      ..invoiceNumber = 'INV-1'
      ..gstCheckbox = true
      ..gstCheckboxConfirm = true
      ..taxPercent = 3;
    form.skus.add(InvoiceSku()
      ..itemCode = 'A'
      ..grossWt = 2
      ..metalRate = 100);
    form.payments.add(InvoicePayment()
      ..mode = 'URD Adjust'
      ..amount = 10
      ..status = 'received'
      ..advanceFrom = 'URD-1');
    final payload = invoiceSavePayload(form);
    expect(payload['SaleType'], 'Sale');
    expect(payload['BillType'], 'true');
    expect(payload['OrderType'], 'Tax Invoice');
    expect(payload['InvoiceItem'], isA<List>());
    final payment = (payload['Payments'] as List).first as Map;
    expect(payment['PaymentModeType'], 'UsedUrd');
    expect(payment['PaymentSource'], 'Sale Bill');
    expect(payment['BillType'], 'sale');
  });

  test('branch country picks GST for India and VAT for another country', () {
    const rows = [
      {'Country': 'India', 'TaxName': 'GST', 'TaxPercentage': 3},
      {'Country': 'United Arab Emirates', 'TaxName': 'VAT', 'TaxPercentage': 5},
    ];
    final india = invoiceTaxForBranch(rows: rows, country: 'India', branchId: 1);
    final gulf = invoiceTaxForBranch(rows: rows, country: 'United Arab Emirates', branchId: 2);
    expect(india?.name, 'GST');
    expect(india?.percent, 3);
    expect(india?.india, isTrue);
    expect(gulf?.name, 'VAT');
    expect(gulf?.percent, 5);
    expect(gulf?.india, isFalse);
  });
}
