import 'package:flutter_test/flutter_test.dart';
import 'package:sparkle_rfid_plus/features/grn/domain/grn_math.dart';
import 'package:sparkle_rfid_plus/features/quotation/domain/entities/stock_item.dart';

void main() {
  test('total weight updates gross, net, fine, wastage, and quotation amounts', () {
    final priced = priceGrnLine(
      const StockItem(
        itemCode: 'SKU1',
        name: 'Ring',
        extras: {
          'totalwt': '10',
          'packingwt': '1',
          'stonewt': '1',
          'diamondwt': '5',
          'finepercent': '50',
          'wastagepercent': '10',
          'fixedwastage': '0.2',
          'ratepergram': '1000',
          'makingpergram': '10',
          'fixedmaking': '20',
          'stoneamount': '100',
          'diamondamount': '50',
        },
      ),
    );

    expect(priced.gross, '9.000');
    expect(priced.net, '7.000');
    expect(priced.extras['finewt'], '3.500');
    expect(priced.extras['wastagewt'], '0.900');
    expect(priced.extras['finewastagewt'], '4.400');
    expect(priced.extras['metalamt'], '7000.00');
    expect(priced.extras['makingamt'], '990.00');
    expect(priced.extras['itemamt'], '8140.00');
  });

  test('tag, packing, stone, diamond, fine percent, and typed wastage stay in the result', () {
    final priced = priceGrnLine(
      const StockItem(
        itemCode: 'SKU1',
        name: 'Ring',
        extras: {
          'totalweight': '10',
          'packingweight': '1',
          'tagweight': '0.5',
          'stoneweight': '1',
          'diamondweight': '5',
          'finepercentage': '50',
          'wastageweight': '0.4',
          'ratepergram': '1000',
        },
      ),
    );

    expect(priced.gross, '8.500');
    expect(priced.net, '6.500');
    expect(priced.extras['finewt'], '3.250');
    expect(priced.extras['wastagewt'], '0.400');
    expect(priced.extras['finewastagewt'], '3.650');
    expect(priced.extras['metalamt'], '6500.00');
    expect(priced.extras['tagwt'], '0.500');
  });

  test('typed wastage weight is kept when that field is being edited', () {
    final priced = priceGrnLine(
      const StockItem(
        itemCode: 'SKU1',
        name: 'Ring',
        gross: '8',
        extras: {
          'wastagepercent': '10',
          'wastagewt': '1.25',
        },
      ),
      lockGross: true,
      lockWastage: true,
    );

    expect(priced.extras['wastagewt'], '1.250');
    expect(priced.extras['finewastagewt'], '1.250');
  });

  test('packing and tag weight reduce net weight', () {
    final priced = priceGrnLine(
      const StockItem(
        itemCode: 'SKU1',
        name: 'Ring',
        gross: '10',
        net: '10',
        extras: {
          'totalwt': '10',
          'packingwt': '1',
          'tagwt': '0.5',
        },
      ),
    );

    expect(priced.gross, '8.500');
    expect(priced.net, '8.500');
  });

  test('editing gross keeps that gross and still updates net', () {
    final priced = priceGrnLine(
      const StockItem(
        itemCode: 'SKU1',
        name: 'Ring',
        gross: '7',
        extras: {
          'totalwt': '10',
          'stonewt': '1',
          'diamondwt': '5',
        },
      ),
      lockGross: true,
    );

    expect(priced.gross, '7.000');
    expect(priced.net, '5.000');
  });
}
