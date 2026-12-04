import 'dart:convert';

import 'package:flutter/services.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/session/app_session.dart';
import '../../delivery/data/page_layout.dart';
import '../domain/invoice_calc.dart';
import '../domain/invoice_form.dart';
import '../invoice_models.dart';

const invoiceLayoutAsset = 'assets/invoice/invoice_entry_new.json';

/// Server `mob_invoice` when that page includes the invoice controls.
/// A partial or different permissions payload falls back to the bundled file.
Future<List<PageControl>> loadInvoiceControls() async {
  if (AppSession.clientCode.isNotEmpty && AppSession.userId.isNotEmpty) {
    try {
      final live = await PageLayoutApi().load(pageName: AppConstants.invoicePageName);
      final controls = live.isEmpty ? const <PageControl>[] : live.first.controls;
      if (_isInvoiceLayout(controls)) return controls;
    } catch (_) {}
  }
  final raw = await rootBundle.loadString(invoiceLayoutAsset);
  final modules = pageModulesFrom(jsonDecode(raw), pageName: AppConstants.invoicePageName);
  if (modules.isEmpty) return const [];
  return modules.first.controls;
}

bool _isInvoiceLayout(List<PageControl> controls) {
  var branch = false;
  var save = false;
  for (final control in controls) {
    if (control.key == 'Branch' && control.place == 'top') branch = true;
    if (control.key == 'save' && control.place == 'button') save = true;
  }
  return branch && save;
}

const invoiceRequiredKeys = {
  'invoiceDate',
  'Branch',
  'customerName',
  'GrossWt',
  'mode',
  'status',
  'amount',
};

bool invoiceFieldRequired(PageControl control) {
  if (control.readOnly || control.isAction) return false;
  return invoiceRequiredKeys.contains(control.key);
}

const invoiceListAliases = {
  'InvoiceNo': ['InvoiceNumber', 'VoucherNo'],
  'InvoiceDate': ['Date'],
  'BranchName': ['Branch'],
  'URDNo': ['UrdNo', 'URDNumber'],
  'ItemCode': ['ItemCodes', 'Itemcode'],
  'CustomerName': ['Customer', 'customerName'],
  'GrossWt': ['TotalGrossWt', 'TotalGrossWeight'],
  'NetWt': ['TotalNetWt', 'TotalNetWeight'],
  'FineWastageWt': ['TotalFineWastageWt', 'TotalFineWastageWeight', 'FinePlusWastageWt', 'FWWt'],
  'InvoiceAmount': ['TotalAmount', 'TotalTaxableAmount'],
  'TaxAmount': ['TotalGst', 'GSTAmount', 'TotalGSTAmount'],
  'NetAmount': ['TotalBillAmount', 'TotalNetAmount'],
  'PaidAmount': ['TotalPaidAmount', 'ReceivedAmount'],
  'PaidMetal': ['TotalPaidMetal'],
  'BalanceAmount': ['TotalBalanceAmount', 'BalanceAmt'],
};

const invoiceWeightKeys = {'GrossWt', 'NetWt', 'FineWastageWt', 'PaidMetal'};

const invoiceMoneyKeys = {
  'TotalItemAmount',
  'InvoiceAmount',
  'TaxAmount',
  'NetAmount',
  'PaidAmount',
  'BalanceAmount',
  'Amount',
};

String invoiceListKind(String key, String type) {
  if (invoiceWeightKeys.contains(key)) return 'wt';
  if (invoiceMoneyKeys.contains(key)) return 'money';
  if (type.toLowerCase().contains('date')) return 'date';
  return 'text';
}

List<PageControl> invoiceControlsIn(List<PageControl> controls, String place) {
  final rows = [for (final control in controls) if (control.place == place) control];
  rows.sort((a, b) => a.priority.compareTo(b.priority));
  return rows;
}

String invoiceControlText(InvoiceForm form, String key) {
  final totals = form.totals;
  switch (key) {
    case 'invoiceNumber':
      return form.invoiceNumber;
    case 'invoiceDate':
      return formatInvoiceDate(form.invoiceDate);
    case 'Branch':
      return form.branchName;
    case 'customerName':
      return form.customerName;
    case 'Mobile':
      return form.mobile;
    case 'SoldBy':
      return form.soldBy;
    case 'Quotation':
      return form.quotationNo;
    case 'Order':
      return form.orderNo;
    case 'discountPercent':
      return form.discountPercent == 0 ? '' : '${form.discountPercent}';
    case 'ManualRODiscountAmount':
      return form.manualRODiscountAmount == 0 ? '' : money(form.manualRODiscountAmount);
    case 'CourierCharge':
      return form.courierCharge == 0 ? '' : money(form.courierCharge);
    case 'TotalTaxableAmount':
      return money(totals.totalTaxableAmount);
    case 'TotalGst':
      return money(totals.totalGst);
    case 'TotalURDAmount':
      return money(totals.totalUrdAmount);
    case 'TotalPaidAmount':
      return money(totals.totalPaidAmount);
    case 'TotalBalanceAmount':
      return money(totals.totalBalanceAmount);
    case 'TotalFineMetal':
      return grams(totals.totalFineMetal);
    case 'TotalBillAmount':
      return money(totals.totalBillAmount);
    case 'TotalRODiscount':
      return money(totals.totalRODiscount);
    case 'AdjustInBillOrderBalanceAmount':
      return money(form.adjustInBillOrderBalanceAmount);
    case 'CreditBalanceAmount':
      return money(form.creditBalanceAmount);
    default:
      return '';
  }
}

String skuControlText(InvoiceSku sku, String key, {bool blankZero = false}) {
  String weight(double value) => blankZero && value == 0 ? '' : grams(value);
  String cash(double value) => blankZero && value == 0 ? '' : money(value);
  switch (key) {
    case 'ItemCode':
      return sku.itemCode;
    case 'GrossWt':
      return weight(sku.grossWt);
    case 'Qty':
      return sku.qty == 0 ? '' : '${sku.qty}';
    case 'StoneWt':
      return weight(sku.stoneWt);
    case 'StonePieces':
      return sku.stonePieces == 0 ? '' : '${sku.stonePieces}';
    case 'StoneAmount':
      return cash(sku.stoneAmount);
    case 'DiamondWeight':
      return weight(sku.diamondWeight);
    case 'DiamondPieces':
      return sku.diamondPieces == 0 ? '' : '${sku.diamondPieces}';
    case 'DiamondAmount':
      return cash(sku.diamondAmount);
    case 'MetalRate':
      return cash(sku.metalRate);
    case 'FinePercent':
      return weight(sku.finePercent);
    case 'MakingPercent':
      return weight(sku.makingPercent);
    case 'MakingPerGram':
      return cash(sku.makingPerGram);
    case 'MakingFixedAmt':
      return cash(sku.makingFixedAmt);
    case 'MakingFixedWastage':
      return weight(sku.makingFixedWastage);
    case 'MRP':
      return cash(sku.mrp);
    case 'HallmarkAmount':
      return cash(sku.hallmarkAmount);
    case 'discountPercent':
      return weight(sku.discountPercent);
    case 'Amount':
      return cash(sku.amount);
    case 'HUIDCode':
      return sku.huidCode;
    case 'soldBy':
      return sku.soldBy;
    case 'NetWt':
      return grams(sku.netWt);
    case 'FineWt':
      return grams(sku.fineWt);
    case 'WastageWt':
      return grams(sku.wastageWt);
    case 'FineWastageWt':
      return grams(sku.fineWastageWt);
    case 'ItemAmount':
      return money(sku.itemAmount);
    case 'ItemGSTAmount':
      return money(sku.itemGSTAmount);
    case 'TotalItemAmount':
      return money(sku.isPurchase ? sku.amount : sku.totalItemAmount);
    case 'BillType':
      return sku.billType;
    default:
      return '';
  }
}

void applySkuControl(InvoiceSku sku, String key, String value) {
  switch (key) {
    case 'ItemCode':
      sku.itemCode = value.trim();
    case 'GrossWt':
      sku.grossWt = readNum(value);
    case 'Qty':
      sku.qty = readNum(value);
      if (sku.qty <= 0) sku.qty = 1;
    case 'StoneWt':
      sku.stoneWt = readNum(value);
    case 'StonePieces':
      sku.stonePieces = readNum(value).round();
    case 'StoneAmount':
      sku.stoneAmount = readNum(value);
    case 'DiamondWeight':
      sku.diamondWeight = readNum(value);
    case 'DiamondPieces':
      sku.diamondPieces = readNum(value).round();
    case 'DiamondAmount':
      sku.diamondAmount = readNum(value);
    case 'MetalRate':
      sku.metalRate = readNum(value);
      sku.rateCut = sku.metalRate > 0;
    case 'FinePercent':
      sku.finePercent = readNum(value);
    case 'MakingPercent':
      sku.makingPercent = readNum(value);
    case 'MakingPerGram':
      sku.makingPerGram = readNum(value);
    case 'MakingFixedAmt':
      sku.makingFixedAmt = readNum(value);
    case 'MakingFixedWastage':
      sku.makingFixedWastage = readNum(value);
    case 'MRP':
      sku.mrp = readNum(value);
    case 'HallmarkAmount':
      sku.hallmarkAmount = readNum(value);
    case 'discountPercent':
      sku.discountPercent = readNum(value);
    case 'Amount':
      sku.amount = readNum(value);
    case 'HUIDCode':
      sku.huidCode = value.trim();
    case 'soldBy':
      sku.soldBy = value.trim();
  }
}

bool skuFlag(InvoiceSku sku, String key) {
  switch (key) {
    case 'IsMrpTaxInclusive':
      return sku.isMrpTaxInclusive;
    case 'OldGoldPurchase':
      return sku.oldGoldPurchase;
    default:
      return false;
  }
}

void applySkuFlag(InvoiceSku sku, String key, bool value) {
  switch (key) {
    case 'IsMrpTaxInclusive':
      sku.isMrpTaxInclusive = value;
    case 'OldGoldPurchase':
      sku.oldGoldPurchase = value;
  }
}
