import 'package:flutter_test/flutter_test.dart';
import 'package:sparkle_rfid_plus/features/grn/presentation/grn_print.dart';
import 'package:sparkle_rfid_plus/features/quotation/domain/entities/stock_item.dart';

void main() {
  test('GRN pdf builds for a normal entry and a long item list', () async {
    final small = _copy(2);
    final large = _copy(24);
    expect(await buildGrnPdfBytes(small), isNotEmpty);
    expect(await buildGrnPdfBytes(large), isNotEmpty);
  });
}

GrnPrintCopy _copy(int count) {
  return GrnPrintCopy(
    companyName: 'Sparkle Jewels Pvt Ltd',
    companyAddress: '12 Market Road, Mumbai, Maharashtra 400001',
    gstNumber: '27AAAAA0000A1Z5',
    vendor: 'Shree Vendors',
    number: 'GRN/26',
    date: '2 Dec 2026',
    lot: '18',
    bill: '125000.50',
    pieces: '$count',
    gross: '40.250',
    net: '38.100',
    fields: const [],
    items: [
      for (var index = 0; index < count; index++)
        StockItem(
          itemCode: 'ITM$index',
          name: 'Gold ring $index',
          gross: '2.100',
          net: '1.900',
          extras: const {
            'categoryname': 'Ring',
            'purityname': '22K',
            'quantity': '1',
            'grosswt': '2.100',
            'netwt': '1.900',
            'stonewt': '0.200',
            'stoneamount': '500',
            'diamondamount': '0',
            'makingfixedamt': '250',
            'metalrate': '6200',
            'totalitemamt': '12000',
          },
        ),
    ],
    values: const {
      'VendorAddress': 'Shop 4, Zaveri Bazar, Mumbai',
      'State': 'Maharashtra',
      'VendorGstNo': '27BBBBB0000B1Z5',
      'CategoryName': 'Bullion',
      'GRNNo': 'GRN/26',
      'InwardNo': 'IN-9',
      'PurchaseOrderNo': 'PO-14',
      'BranchName': 'Main',
      'LotNumber': '18',
      'BalanceAmount': '500',
      'TotalNetAmount': '125000.50',
      'TotalGSTAmount': '3750',
      'Discount': '0',
      'TotalPurchaseAmount': '128750.50',
      'Remark': 'Received in good condition',
    },
  );
}
