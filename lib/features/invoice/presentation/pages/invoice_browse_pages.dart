import 'package:flutter/material.dart';

import '../../../../core/theme/sheet_inset.dart';
import '../../invoice_models.dart';
import '../invoice_fields.dart';
import '../../../../core/theme/app_haptics.dart';

class InvoiceListPage extends StatefulWidget {
  const InvoiceListPage({super.key});

  @override
  State<InvoiceListPage> createState() => _InvoiceListPageState();
}

class _InvoiceListPageState extends State<InvoiceListPage> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<SavedInvoice> get _rows {
    final needle = _query.text.trim().toLowerCase();
    if (needle.isEmpty) return InvoiceMemory.saved;
    return [
      for (final invoice in InvoiceMemory.saved)
        if (invoice.number.toLowerCase().contains(needle) ||
            invoice.customer.toLowerCase().contains(needle) ||
            invoice.mobile.contains(needle))
          invoice,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      appBar: _invoiceBar('Invoice List'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          InvoiceBox(
            label: 'Search',
            controller: _query,
            hint: 'Invoice no, customer or mobile',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            const _EmptyNote(
              text: 'No invoices yet. Save one from Add Invoice Entry.',
            )
          else
            for (final invoice in rows) ...[
              _InvoiceCard(invoice: invoice),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class InvoiceDashboardPage extends StatelessWidget {
  const InvoiceDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final rows = InvoiceMemory.saved;
    final total = rows.fold<double>(0, (sum, row) => sum + row.total);
    final balance = rows.fold<double>(0, (sum, row) => sum + row.balance);
    final fine = rows.fold<double>(0, (sum, row) => sum + row.fine);
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      appBar: _invoiceBar('Invoice Dashboard'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          invoiceGrid(context, [
            _StatCard(label: 'Invoices', value: '${rows.length}'),
            _StatCard(label: 'Total amount', value: money(total)),
            _StatCard(label: 'Balance', value: money(balance)),
            _StatCard(label: 'Fine gold', value: grams(fine)),
          ], columns: 2),
          const SizedBox(height: 12),
          InvoiceSection(
            icon: Icons.receipt_long_outlined,
            title: 'Recent invoices',
            subtitle: 'Latest bills saved on this device',
            child: rows.isEmpty
                ? const _EmptyNote(text: 'No invoices saved yet.')
                : Column(
                    children: [
                      for (final invoice in rows.take(8)) ...[
                        _InvoiceCard(invoice: invoice),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

AppBar _invoiceBar(String title) {
  return AppBar(
    backgroundColor: InvoiceColors.primary,
    foregroundColor: Colors.white,
    elevation: 0,
    surfaceTintColor: Colors.white,
    title: Text(
      title,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
    bottom: const PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: Divider(height: 1, color: InvoiceColors.line),
    ),
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: InvoiceColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: InvoiceColors.muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              color: InvoiceColors.ink,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({required this.invoice});

  final SavedInvoice invoice;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: InvoiceColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: AppHaptics.press(() => _details(context)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      invoice.number,
                      style: const TextStyle(
                        color: InvoiceColors.title,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Text(
                    invoice.dateLabel,
                    style: const TextStyle(
                      color: InvoiceColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                invoice.customer,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              if (invoice.mobile.isNotEmpty)
                Text(
                  invoice.mobile,
                  style: const TextStyle(
                    color: InvoiceColors.muted,
                    fontSize: 12,
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    'Total ${money(invoice.total)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Balance ${money(invoice.balance)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${invoice.items} items',
                    style: const TextStyle(
                      fontSize: 12,
                      color: InvoiceColors.muted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _details(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (context) {
        return SheetInset(
          child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                invoice.number,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${invoice.customer} · ${invoice.branch}',
                style: const TextStyle(color: InvoiceColors.muted),
              ),
              const SizedBox(height: 12),
              _line('Date', invoice.dateLabel),
              _line('Mobile', invoice.mobile.isEmpty ? '—' : invoice.mobile),
              _line('Items', '${invoice.items}'),
              _line('Fine gold', grams(invoice.fine)),
              _line('Paid', money(invoice.paid)),
              _line('Total', money(invoice.total)),
              _line('Balance', money(invoice.balance)),
              _line('Adjust in bill', invoice.adjustInBill ? 'Yes' : 'No'),
              _line('Credit', invoice.credit ? 'Yes' : 'No'),
            ],
          ),
          ),
        );
      },
    );
  }

  Widget _line(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: InvoiceColors.muted, fontSize: 13),
            ),
          ),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: InvoiceColors.line),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: InvoiceColors.hint),
      ),
    );
  }
}
