import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sparkle_rfid_plus/features/invoice/presentation/pages/invoice_entry_page.dart';

void main() {
  testWidgets('invoice entry fits a phone width', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: InvoiceEntryPage()));
    await tester.pump();

    expect(find.text('ADD INVOICE ENTRY'), findsOneWidget);
    expect(find.text('Order Details'), findsOneWidget);
    expect(find.text('Add Customer'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(tester.takeException(), isNull);

    ScrollableState? page;
    for (final state in tester.stateList<ScrollableState>(
      find.byType(Scrollable),
    )) {
      if (state.position.axis != Axis.vertical) continue;
      if (page == null ||
          state.position.maxScrollExtent > page.position.maxScrollExtent) {
        page = state;
      }
    }
    page!.position.jumpTo(700);
    await tester.pump();
    expect(find.text('Item Details'), findsOneWidget);
    expect(find.text('Discount/gm'), findsOneWidget);
    expect(tester.takeException(), isNull);
    page.position.jumpTo(page.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('Amount Summary'), findsOneWidget);
    expect(find.text('BALANCE SETTLE'), findsOneWidget);
    expect(find.text('Total Amount'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
