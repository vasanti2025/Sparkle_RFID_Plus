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
    case 'TotalWt':
      return weight(sku.totalWt > 0 ? sku.totalWt : sku.grossWt + sku.packingWeight);
    case 'PackingWeight':
      return weight(sku.packingWeight);
    case 'GrossWt':
      return weight(sku.grossWt);
    case 'Qty':
      return sku.qty == 0 ? '' : '${sku.qty.round()}';
    case 'Pieces':
      return sku.pieces == 0 ? '' : '${sku.pieces}';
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
    case 'MrpWithoutGst':
      return cash(sku.mrpWithoutGst);
    case 'HallmarkAmount':
      return cash(sku.hallmarkAmount);
    case 'discountPercent':
      return weight(sku.discountPercent);
    case 'DiscountPerGm':
      return cash(sku.discountPerGm);
    case 'ItemWiseDiscount':
      return cash(sku.itemWiseDiscount);
    case 'CutGrossWt':
      return weight(sku.cutGrossWt);
    case 'CutNetWt':
      return weight(sku.cutNetWt);
    case 'MetalAmount':
      return money(sku.metalAmount);
    case 'TotalMakingAmount':
      return money(sku.totalMakingAmount);
    case 'IncentiveAmount':
      return cash(sku.incentiveAmount);
    case 'DeliveryStatus':
      return sku.deliveryStatus;
    case 'Box':
      return sku.boxName;
    case 'Packet':
      return sku.packetName;
    case 'soldBy':
      return sku.soldBy;
    case 'Amount':
      return cash(sku.amount);
    case 'URDDescription':
      return sku.urdDescription;
    case 'HUIDCode':
      return sku.huidCode;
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
    case 'TotalWt':
      sku.totalWt = readNum(value);
    case 'PackingWeight':
      sku.packingWeight = readNum(value);
    case 'GrossWt':
      sku.grossWt = readNum(value);
    case 'Qty':
      sku.qty = readNum(value).roundToDouble();
      if (sku.qty <= 0) sku.qty = 1;
    case 'Pieces':
      sku.pieces = readNum(value).round();
      if (sku.pieces <= 0) sku.pieces = 1;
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
    case 'MrpWithoutGst':
      sku.mrpWithoutGst = readNum(value);
    case 'HallmarkAmount':
      sku.hallmarkAmount = readNum(value);
    case 'discountPercent':
      sku.discountPercent = readNum(value);
    case 'DiscountPerGm':
      sku.discountPerGm = readNum(value);
    case 'ItemWiseDiscount':
      sku.itemWiseDiscount = readNum(value);
    case 'CutGrossWt':
      sku.cutGrossWt = readNum(value);
    case 'CutNetWt':
      sku.cutNetWt = readNum(value);
    case 'IncentiveAmount':
      sku.incentiveAmount = readNum(value);
    case 'Box':
      sku.boxName = value.trim();
    case 'Packet':
      sku.packetName = value.trim();
    case 'Amount':
      sku.amount = readNum(value);
    case 'URDDescription':
      sku.urdDescription = value.trim();
    case 'HUIDCode':
      sku.huidCode = value.trim();
    case 'soldBy':
      sku.soldBy = value.trim();
    case 'DeliveryStatus':
      sku.deliveryStatus = value.trim().isEmpty ? 'Delivered' : value.trim();
  }
}

/// Item form in the same order as the current invoice entry screen.
/// A server control can hide a field. Missing fields are still shown.
List<PageControl> invoiceItemFields(List<PageControl> incoming) {
  final known = {for (final control in incoming) control.key: control};
  final fields = <PageControl>[];
  for (final control in _itemFields) {
    final server = known[control.key];
    if (server != null && server.hidden) continue;
    fields.add(control);
  }
  for (final control in incoming) {
    if (control.hidden || _itemFieldKeys.contains(control.key)) continue;
    fields.add(control);
  }
  return fields;
}

const _itemFieldKeys = {
  'OldGoldPurchase',
  'SKU',
  'Category',
  'Product',
  'Design',
  'Purity',
  'TotalWt',
  'PackingWeight',
  'GrossWt',
  'StoneWt',
  'DiamondWeight',
  'NetWt',
  'Qty',
  'Pieces',
  'MetalRate',
  'FinePercent',
  'MakingPercent',
  'MakingPerGram',
  'MakingFixedWastage',
  'MakingFixedAmt',
  'StonePieces',
  'StoneAmount',
  'DiamondAmount',
  'HallmarkAmount',
  'MetalAmount',
  'TotalMakingAmount',
  'TotalItemAmount',
  'FineWt',
  'WastageWt',
  'FineWastageWt',
  'CutGrossWt',
  'CutNetWt',
  'MRP',
  'AddStone',
  'AddDiamond',
  'ItemGSTAmount',
  'ItemAmount',
  'MrpWithoutGst',
  'DeliveryStatus',
  'IncentiveAmount',
  'soldBy',
  'Box',
  'Packet',
  'ItemWiseDiscount',
  'DiscountPerGm',
  'discountPercent',
  'ItemCode',
  'HUIDCode',
  'IsMrpTaxInclusive',
  'Amount',
  'URDDescription',
  'BillType',
};

final List<PageControl> _itemFields = [
  _item(1, 'OldGoldPurchase', 'URD Purchase', 'checkbox', 'ReadWrite'),
  _item(48, 'URDDescription', 'URD Description', 'input', 'ReadWrite'),
  _item(2, 'SKU', 'Enter Sku', 'dropdown', 'ReadWrite', placeholder: 'Enter Sku'),
  _item(3, 'Category', 'Category', 'dropdown', 'ReadWrite', placeholder: 'Select category', mandatory: true),
  _item(4, 'Product', 'Product', 'dropdown', 'ReadWrite', placeholder: 'Select product', mandatory: true),
  _item(5, 'Design', 'Design', 'dropdown', 'ReadWrite', placeholder: 'Select design', mandatory: true),
  _item(6, 'Purity', 'Purity', 'dropdown', 'ReadWrite', placeholder: 'Select purity', mandatory: true),
  _item(7, 'TotalWt', 'Total Wt', 'number', 'ReadWrite', placeholder: '0.000', mandatory: true),
  _item(8, 'PackingWeight', 'Packing Weight', 'number', 'ReadWrite', placeholder: '0.000'),
  _item(9, 'GrossWt', 'Gross Weight', 'number', 'ReadOnly'),
  _item(10, 'StoneWt', 'Stone Wt', 'number', 'ReadWrite', placeholder: '0.000'),
  _item(11, 'DiamondWeight', 'Diamond Weight (ct)', 'number', 'ReadWrite', placeholder: '0.000'),
  _item(12, 'NetWt', 'Net Weight', 'number', 'ReadOnly'),
  _item(13, 'Qty', 'Quantity', 'number', 'ReadWrite', placeholder: '1'),
  _item(14, 'Pieces', 'Pieces', 'number', 'ReadWrite', placeholder: '1'),
  _item(15, 'MetalRate', 'Rate/Gm', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(16, 'FinePercent', 'Fine %', 'number', 'ReadWrite', placeholder: '0.000'),
  _item(17, 'MakingPercent', 'Making %', 'number', 'ReadWrite', placeholder: '0.000'),
  _item(18, 'MakingPerGram', 'Making/Gram', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(19, 'MakingFixedWastage', 'Making Fixed Wt', 'number', 'ReadWrite', placeholder: '0.000'),
  _item(20, 'MakingFixedAmt', 'Fixed Amount', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(21, 'StonePieces', 'Stone Pieces', 'number', 'ReadWrite', placeholder: '0'),
  _item(22, 'StoneAmount', 'Stone Amount', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(23, 'DiamondAmount', 'Diamond Amount', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(24, 'HallmarkAmount', 'Hallmark', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(25, 'MetalAmount', 'Metal Amount', 'number', 'ReadOnly'),
  _item(26, 'TotalMakingAmount', 'Total Making Amount', 'number', 'ReadOnly'),
  _item(27, 'TotalItemAmount', 'Total Item Amount', 'number', 'ReadOnly'),
  _item(28, 'FineWt', 'Fine Wt', 'number', 'ReadOnly'),
  _item(29, 'WastageWt', 'Wastage Wt', 'number', 'ReadOnly'),
  _item(30, 'FineWastageWt', 'Fine Wastage Wt', 'number', 'ReadOnly'),
  _item(31, 'CutGrossWt', 'Cut Gross Wt', 'number', 'ReadWrite', placeholder: '0.000'),
  _item(32, 'CutNetWt', 'Cut Net Wt', 'number', 'ReadWrite', placeholder: '0.000'),
  _item(33, 'MRP', 'MRP / Retail', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(34, 'AddStone', 'Add Stone', 'button', 'ReadWrite'),
  _item(35, 'AddDiamond', 'Add Diamond', 'button', 'ReadWrite'),
  _item(36, 'ItemGSTAmount', 'Tax Amount', 'number', 'ReadOnly'),
  _item(37, 'ItemAmount', 'Item Amount', 'number', 'ReadOnly'),
  _item(38, 'MrpWithoutGst', 'MRP W/O GST', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(39, 'DeliveryStatus', 'Delivery Status', 'dropdown', 'ReadWrite', options: ['Delivered', 'Pending', 'Partial']),
  _item(40, 'IncentiveAmount', 'Incentive Amount', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(41, 'soldBy', 'Sold By', 'input', 'ReadWrite', placeholder: 'Sold by'),
  _item(42, 'Box', 'Box', 'input', 'ReadWrite', placeholder: 'Box'),
  _item(43, 'Packet', 'Packet', 'input', 'ReadWrite', placeholder: 'Packet'),
  _item(44, 'ItemWiseDiscount', 'Item Wise Discount', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(45, 'DiscountPerGm', 'Discount/gm', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(46, 'discountPercent', 'Discount %', 'number', 'ReadWrite', placeholder: '0'),
  _item(47, 'ItemCode', 'Item Code', 'input', 'ReadWrite', placeholder: 'Item code'),
  _item(48, 'HUIDCode', 'HUID', 'input', 'ReadWrite', placeholder: 'HUID'),
  _item(49, 'IsMrpTaxInclusive', 'MRP includes tax', 'checkbox', 'ReadWrite'),
  _item(50, 'Amount', 'URD Amount', 'number', 'ReadWrite', placeholder: '0.00'),
  _item(51, 'BillType', 'Bill Type', 'input', 'ReadOnly'),
];

PageControl _item(
  int id,
  String key,
  String label,
  String type,
  String visibility, {
  String placeholder = '',
  bool mandatory = false,
  List<String> options = const [],
}) {
  return PageControl(
    id: 127200 + id,
    key: key,
    label: label,
    placeholder: placeholder,
    priority: id,
    type: type,
    visibility: visibility,
    place: 'item',
    options: options,
    mandatory: mandatory,
  );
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
