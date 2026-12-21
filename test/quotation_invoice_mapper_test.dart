import 'package:flutter_test/flutter_test.dart';
import 'package:sparkle_rfid_plus/features/invoice/data/invoice_mapper.dart';

void main() {
  test('quotation item becomes a new invoice line', () {
    final sku = skuFromQuotationItem({
      'Id': 44,
      'ItemCode': 'RG-1',
      'ProductName': 'Ring',
      'GrossWt': '10.500',
      'NetWt': '10.200',
      'MetalRate': '6500',
      'Quantity': '2',
      'LabelledStockId': 9,
    });

    expect(sku.id, 0);
    expect(sku.quotationItemId, 44);
    expect(sku.labelledStockId, 9);
    expect(sku.itemCode, 'RG-1');
    expect(sku.productName, 'Ring');
    expect(sku.grossWt, 10.5);
    expect(sku.netWt, 10.2);
    expect(sku.qty, 2);
  });

  test('quotation item rows are read from the quotation payload', () {
    final rows = quotationItemRows({
      'QuotationItem': [
        {'Id': 1, 'ItemCode': 'A'},
        {'Id': 2, 'ItemCode': 'B'},
      ],
    });
    expect(rows, hasLength(2));
    expect(rows.last['ItemCode'], 'B');
  });

  test('empty quotation item list does not hide later item rows', () {
    final rows = quotationItemRows({
      'QuotationItem': [],
      'Items': [
        {'Id': 3, 'ItemCode': 'C'},
      ],
    });
    expect(rows, hasLength(1));
    expect(rows.first['ItemCode'], 'C');
  });
}
