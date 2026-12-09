import 'package:flutter/material.dart';

import '../../../../core/error/exceptions.dart';
import '../../data/invoice_api.dart';
import '../../domain/invoice_form.dart';
import '../../invoice_models.dart';
import '../invoice_fields.dart';
import 'sparkle_invoice_form_page.dart';
import '../../../../core/theme/app_haptics.dart';

class SparkleInvoiceDetailPage extends StatefulWidget {
  const SparkleInvoiceDetailPage({super.key, required this.invoiceId});

  final int invoiceId;

  @override
  State<SparkleInvoiceDetailPage> createState() => _SparkleInvoiceDetailPageState();
}

class _SparkleInvoiceDetailPageState extends State<SparkleInvoiceDetailPage> {
  final _api = InvoiceApi();
  var _loading = true;
  String? _error;
  InvoiceForm? _form;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final form = await _api.byId(widget.invoiceId);
      if (!mounted) return;
      setState(() {
        _form = form;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ServerException ? error.message : 'Invoice could not be opened';
      });
    }
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SparkleInvoiceFormPage(invoiceId: widget.invoiceId)),
    );
    if (saved == true && mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      appBar: AppBar(
        backgroundColor: InvoiceColors.primary,
        foregroundColor: Colors.white,
        title: Text(
          form == null || form.invoiceNumber.isEmpty ? 'Invoice' : form.invoiceNumber,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        actions: [
          if (form != null)
            IconButton(onPressed: AppHaptics.press(_edit), icon: const Icon(Icons.edit_outlined), tooltip: 'Edit'),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: InvoiceColors.title))
          : form == null
              ? Center(child: Text(_error ?? 'Invoice could not be opened', style: const TextStyle(color: InvoiceColors.muted)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    _block('Invoice', [
                      _line('Voucher No', form.invoiceNumber),
                      _line('Invoice Date', formatInvoiceDate(form.invoiceDate)),
                      _line('Branch', form.branchName),
                      _line('Customer', form.customerName),
                      _line('Mobile', form.mobile),
                      _line('Sold By', form.soldBy),
                      _line('GST', form.gstCheckbox ? 'Yes' : 'No'),
                    ]),
                    const SizedBox(height: 10),
                    _block('Items', [
                      if (form.skus.isEmpty) _line('Items', 'None'),
                      for (final sku in form.skus) ...[
                        _line('Item Code', sku.itemCode.isEmpty ? (sku.oldGoldPurchase ? 'URD' : '-') : sku.itemCode),
                        _line('URD No', sku.urdNo),
                        _line('Gross Wt', grams(sku.grossWt)),
                        _line('Net Wt', grams(sku.netWt)),
                        _line('F+W Wt', grams(sku.fineWastageWt)),
                        _line('Item Amount', money(sku.itemAmount)),
                        _line('Tax', money(sku.itemGSTAmount)),
                        _line('Total', money(sku.oldGoldPurchase ? sku.amount : sku.totalItemAmount)),
                        const Divider(height: 16),
                      ],
                    ]),
                    const SizedBox(height: 10),
                    _block('Payments', [
                      if (form.payments.isEmpty) _line('Payments', 'None'),
                      for (final payment in form.payments)
                        _line(payment.mode, '${money(payment.amount)}  ${payment.status}'),
                    ]),
                    const SizedBox(height: 10),
                    _block('Amounts', [
                      _line('Invoice Amount', money(form.totals.totalTaxableAmount)),
                      _line('Tax Amount', money(form.totals.totalGst)),
                      _line('Net Amount', money(form.totals.totalBillAmount)),
                      _line('Paid Amount', money(form.totals.totalPaidAmount)),
                      _line('Paid Metal', grams(form.totals.totalPaidMetal)),
                      _line('Balance Amount', money(form.totals.totalBalanceAmount)),
                    ]),
                  ],
                ),
    );
  }

  Widget _block(String title, List<Widget> lines) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: InvoiceColors.card),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, color: InvoiceColors.title)),
            const SizedBox(height: 8),
            ...lines,
          ],
        ),
      ),
    );
  }

  Widget _line(String label, String value) {
    final shown = value.trim().isEmpty ? '-' : value.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 120, child: Text(label, style: const TextStyle(fontSize: 13, color: InvoiceColors.muted))),
          Expanded(child: Text(shown, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: InvoiceColors.ink))),
        ],
      ),
    );
  }
}
