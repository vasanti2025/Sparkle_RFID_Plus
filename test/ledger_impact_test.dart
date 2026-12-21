import 'package:flutter_test/flutter_test.dart';
import 'package:sparkle_rfid_plus/features/invoice/data/invoice_api.dart';

void main() {
  test('voucher details become accounting impact rows', () {
    final lines = ledgerImpactLines({
      'Data': [
        {
          'VoucherNo': '1/2026-2027',
          'VoucherDetails': [
            {'LedgerName': 'RAM', 'DebitAmount': 204.87, 'CreditAmount': 0},
            {'LedgerName': 'Labour Charges Sales : 24CT', 'DebitAmount': 0, 'CreditAmount': 198.90},
            {'LedgerName': 'Goods & Service Tax : Central', 'Debit': 0, 'Credit': 2.99},
            {'LedgerName': 'Goods & Service Tax : State', 'DebitAmount': 0, 'CreditAmount': 2.89},
          ],
        },
      ],
    });

    expect(lines, hasLength(4));
    expect(lines.first.voucherNo, '1/2026-2027');
    expect(lines.first.ledgerName, 'RAM');
    expect(lines.first.debit, 204.87);
    expect(lines[1].ledgerName, 'Labour Charges Sales : 24CT');
    expect(lines[1].credit, 198.90);
    final debit = lines.fold<double>(0, (sum, line) => sum + line.debit);
    final credit = lines.fold<double>(0, (sum, line) => sum + line.credit);
    expect(debit, closeTo(204.87, 0.001));
    expect(credit, closeTo(204.78, 0.001));
  });

  test('same ledger on one voucher is added together', () {
    final lines = ledgerImpactLines([
      {
        'Voucher': {'VoucherNo': '1/2026-2027'},
        'VoucherDetails': [
          {'Ledger': {'LedgerName': 'RAM'}, 'Debit': '100.00', 'Credit': '0'},
          {'LedgerName': 'RAM', 'DebitAmount': '104.87', 'CreditAmount': '0'},
        ],
      },
    ]);
    expect(lines, hasLength(1));
    expect(lines.single.debit, closeTo(204.87, 0.001));
  });

  test('nested voucher details keep each ledger name', () {
    final lines = ledgerImpactLines({
      'Data': [
        {
          'Voucher': {
            'VoucherNo': '110/2026-2027',
            'VoucherDetails': [
              {'LedgerName': 'Metal Sales A/c : 22CT', 'DebitAmount': 0, 'CreditAmount': 10000},
              {'LedgerName': 'Cash in Hand A/C', 'DebitAmount': 300, 'CreditAmount': 0},
              {'LedgerName': 'Goods & Service Tax : Integrated', 'DebitAmount': 0, 'CreditAmount': 300},
              {'LedgerName': 'MAHESH', 'DebitAmount': 10000, 'CreditAmount': 0},
            ],
          },
        },
      ],
    });
    expect(lines.map((line) => line.ledgerName), [
      'Metal Sales A/c : 22CT',
      'Cash in Hand A/C',
      'Goods & Service Tax : Integrated',
      'MAHESH',
    ]);
    expect(lines.last.debit, 10000);
  });
}
