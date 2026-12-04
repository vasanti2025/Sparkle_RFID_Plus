import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkle_rfid_plus/features/invoice/presentation/pages/sparkle_invoice_form_page.dart';

void main() {
  testWidgets('create invoice shows its fields', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: SparkleInvoiceFormPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Invoice No'), findsWidgets);
    expect(find.textContaining('Branch'), findsWidgets);
    expect(find.textContaining('Customer Name'), findsWidgets);
    expect(find.text('Save'), findsOneWidget);
  });
}
