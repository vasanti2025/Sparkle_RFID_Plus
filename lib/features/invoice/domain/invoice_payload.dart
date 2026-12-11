import '../../../core/session/app_session.dart';
import '../invoice_models.dart';
import 'invoice_calc.dart';
import 'invoice_form.dart';

/// Same root object the web sends to AddInvoiceNew / UpdateInvoice.
Map<String, dynamic> invoiceSavePayload(InvoiceForm form) {
  form.recalculate();
  final totals = form.totals;
  final sameState = form.branchState.trim().isNotEmpty &&
      form.branchState.trim().toLowerCase() == form.customerState.trim().toLowerCase();
  final halfTax = totals.totalGst / 2;
  final settle = balanceSettleType(adjust: form.settleAdjust, credit: form.settleCredit);
  final sales = [for (final sku in form.skus) if (!sku.isPurchase) sku];
  final purchases = [for (final sku in form.skus) if (sku.isPurchase) sku];
  final payload = <String, dynamic>{
    ...form.source,
    'Id': form.id,
    'OfferId': form.offerId,
    'OfferName': form.offerName,
    'Offer': form.offerId == 0 ? '0' : '${form.offerId}',
    'GiftId': form.giftId,
    'GiftName': form.giftName,
    'CouponId': form.couponId,
    'CouponCode': form.selectedCouponCode,
    'BranchId': form.branchId,
    'TransactionAmtType': 'Credit',
    'TransactionMetalType': '',
    'MetalType': '',
    'TransactionDetails': 'received',
    'UrdWt': grams(_sum(purchases, (sku) => sku.netWt)),
    'UrdAmt': money(_sum(purchases, (sku) => sku.amount)),
    'UrdQuantity': money(_sum(purchases, (sku) => sku.qty)),
    'UrdGrossWt': money(_sum(purchases, (sku) => sku.grossWt)),
    'UrdNetWt': money(_sum(purchases, (sku) => sku.netWt)),
    'UrdStoneWt': money(_sum(purchases, (sku) => sku.stoneWt)),
    'URDNo': purchases.isEmpty ? '' : purchases.first.urdNo,
    'UrdPurchaseAmt': grams(_sum(purchases, (sku) => sku.amount)),
    'ClientCode': AppSession.clientCode,
    'CompanyId': _sourceInt(form.source, 'CompanyId'),
    'CounterId': _sourceInt(form.source, 'CounterId'),
    'EmployeeId': AppSession.employeeId,
    'CustomerId': '${form.customerId}',
    'Billedby': AppSession.employeeName.isEmpty ? form.branchName : AppSession.employeeName,
    'BranchIdName': form.branchName,
    'InvoiceNo': form.invoiceNumber.trim(),
    'InvoiceDate': _day(form.invoiceDate),
    'SaleType': 'Sale',
    'Soldby': form.soldBy,
    'SoldBy': form.soldBy,
    'SoldById': 0,
    'PaymentMode': form.payments.map((payment) => '${payment.status}:${_cash(payment.amount)}').join(','),
    'BillType': '${form.gstCheckboxConfirm}',
    'InvoiceStatus': totals.totalBalanceAmount <= 0.009 && form.payments.isNotEmpty ? 'Delivered' : 'Invoice Created',
    'Visibility': form.gstCheckboxConfirm ? 'Visible' : 'Hidden',
    'OrderType': form.isWholesaler ? 'Wholesale Tax Invoice' : 'Tax Invoice',
    'GSTApplied': '${form.gstCheckbox}',
    'gstCheckboxConfirm': '${form.gstCheckboxConfirm}',
    'AdditionTaxApplied': '${form.additionalTaxCheckbox}',
    'TotalAmount': money(totals.totalBillAmount),
    'TotalNetAmount': money(totals.totalTaxableAmount),
    'TotalGSTAmount': money(totals.totalGst),
    'TDS': money(totals.tds),
    'Discount': money(totals.totalRODiscount),
    'TotalPurchaseAmount': money(totals.totalBillAmount),
    'BalanceAmount': money(totals.totalBalanceAmount),
    'BalanceAmt': money(totals.totalBalanceAmount),
    'ReceivedAmount': money(totals.totalPaidAmount),
    'TotalPaidAmount': money(totals.totalPaidAmount),
    'TotalAdvanceAmount': money(totals.totalAdvanceAmount),
    'TotalCreditNoteAmount': money(totals.totalCreditNoteAmount),
    'TotalFineMetal': grams(totals.totalFineMetal),
    'TotalTaxableAmount': money(totals.totalTaxableAmount),
    'TotalURDAmount': money(totals.totalUrdAmount),
    'TotalGst': money(totals.totalGst),
    'TotalRODiscount': money(totals.totalRODiscount),
    'gstDiscout': money(form.gstDiscout),
    'discountPercent': money(form.discountPercent),
    'ManualRODiscountAmount': money(form.manualRODiscountAmount),
    'TotalBillAmount': money(totals.totalBillAmount),
    'TotalPaidMetal': grams(totals.totalPaidMetal),
    'TotalBalanceMetal': grams(totals.totalBalanceMetal),
    'TotalDiamondAmount': money(totals.totalDiamondAmount),
    'CourierCharge': money(form.courierCharge),
    'BalanceSettleType': settle,
    'CreditBalanceAmount': money(form.settleCredit ? form.creditBalanceAmount : 0),
    'AdjustInBillOrderBalanceAmount': money(form.settleAdjust ? form.adjustInBillOrderBalanceAmount : 0),
    'GrossWt': _textSum(sales, (sku) => sku.grossWt),
    'NetWt': _textSum(sales, (sku) => sku.netWt),
    'StoneWt': grams(_sum(sales, (sku) => sku.stoneWt)),
    'StonePieces': '${_sum(sales, (sku) => sku.stonePieces).round()}',
    'Qty': _textSum(sales, (sku) => sku.qty),
    'DiamondAmount': money(_sum(sales, (sku) => sku.diamondAmount)),
    'TotalDiamondPieces': '${_sum(sales, (sku) => sku.diamondPieces).round()}',
    'DiamondPieces': '${_sum(sales, (sku) => sku.diamondPieces).round()}',
    'TotalDiamondWeight': '${_sum(sales, (sku) => sku.diamondWeight)}',
    'DiamondWeight': '${_sum(sales, (sku) => sku.diamondWeight)}',
    'DiamondWt': '${_sum(sales, (sku) => sku.diamondWeight)}',
    'StoneAmount': money(_sum(sales, (sku) => sku.stoneAmount)),
    'TotalStoneAmount': money(_sum(sales, (sku) => sku.stoneAmount)),
    'TotalStonePieces': '${_sum(sales, (sku) => sku.stonePieces).round()}',
    'TotalStoneWeight': grams(_sum(sales, (sku) => sku.stoneWt)),
    'TotalMakingAmount': money(_sum(sales, (sku) => sku.totalMakingAmount)),
    'MetalAmount': money(_sum(sales, (sku) => sku.metalAmount)),
    'MakingCharg': money(_sum(sales, (sku) => sku.totalMakingAmount)),
    'HallmarkAmount': money(_sum(sales, (sku) => sku.hallmarkAmount)),
    'CreditAmount': '0',
    'CreditGold': '0',
    'CreditSilver': '0',
    'TotalSaleGold': '0',
    'TotalSaleSilver': '0',
    'TotalSaleUrdGold': '0',
    'TotalSaleUrdSilver': '0',
    'BalanceGold': '0',
    'BalanceSilver': '0',
    'TotalAdvancePaid': money(totals.totalAdvanceAmount),
    'TotalCreditNotePaid': money(totals.totalCreditNoteAmount),
    'FinePercent': '0',
    'WastagePercent': '0',
    'FinePercentAvg': '0',
    'WastagePercentAvg': '0',
    'FinePercentage': '0',
    'WastagePercentage': '0',
    'RoundOffAmount': form.manualRODiscountAmount == 0 ? null : money(form.manualRODiscountAmount),
    'CategoryId': sales.isEmpty ? '0' : '${sales.first.categoryId}',
    'QuotationId': form.quotationId,
    'QuotationNo': form.quotationNo,
    'SelectedCouponCode': form.selectedCouponCode,
    'TaxName': form.taxName,
    'TaxAmount': money(totals.totalGst),
    'CGST': money(sameState ? halfTax : 0),
    'SGST': money(sameState ? halfTax : 0),
    'IGST': money(sameState ? 0 : totals.totalGst),
    'IsInvoiceNoManual': form.invoiceNumber.trim().isNotEmpty &&
        !invoiceCategoryWiseClients.contains(AppSession.clientCode),
    'InvoiceItem': [for (final sku in form.skus) skuPayload(sku, form)],
    'Payments': [for (final payment in form.payments) paymentPayload(payment, form)],
  };
  return payload;
}

Map<String, dynamic> skuPayload(InvoiceSku sku, InvoiceForm form) {
  final gst = '${form.gstCheckbox}';
  return {
    'Id': sku.id,
    'LabelledStockId': '${sku.labelledStockId}',
    'UnlProductId': '${sku.labelledStockId}',
    'StockKeepingUnit': sku.stockKeepingUnit,
    'SKU': sku.stockKeepingUnit,
    'ItemCode': sku.itemCode,
    'SKUId': '${sku.skuId}',
    'ClientCode': AppSession.clientCode,
    'BranchId': form.branchId,
    'CounterId': _sourceInt(form.source, 'CounterId'),
    'EmployeeId': AppSession.employeeId,
    'CustomerId': form.customerId,
    'CategoryId': '${sku.categoryId}',
    'CategoryName': sku.categoryName,
    'ProductId': '${sku.productId}',
    'ProductName': sku.productName,
    'DesignId': '${sku.designId}',
    'DesignName': sku.designName,
    'PurityId': '${sku.purityId}',
    'Purity': sku.purityName,
    'PurityName': sku.purityName,
    'TotalWt': grams(sku.totalWt > 0 ? sku.totalWt : sku.grossWt),
    'PackingWeight': grams(sku.packingWeight),
    'GrossWt': grams(sku.grossWt),
    'NetWt': grams(sku.netWt),
    'StoneWt': grams(sku.stoneWt),
    'TotalStoneWeight': grams(sku.stoneWt),
    'StonePieces': '${sku.stonePieces}',
    'TotalStonePieces': '${sku.stonePieces}',
    'StoneAmount': money(sku.stoneAmount),
    'TotalStoneAmount': money(sku.stoneAmount),
    'DiamondWeight': grams(sku.diamondWeight),
    'TotalDiamondWeight': grams(sku.diamondWeight),
    'DiamondPieces': '${sku.diamondPieces}',
    'DiamondAmount': money(sku.diamondAmount),
    'TotalDiamondAmount': money(sku.diamondAmount),
    'Stones': sku.stones,
    'Diamonds': sku.diamonds,
    'MetalRate': money(sku.metalRate),
    'Quantity': '${sku.qty}',
    'FinePercentage': grams(sku.finePercent),
    'FinePercent': grams(sku.finePercent),
    'MakingPercentage': grams(sku.makingPercent),
    'MakingPercent': grams(sku.makingPercent),
    'MakingPerGram': money(sku.makingPerGram),
    'MakingFixedAmt': money(sku.makingFixedAmt),
    'MakingFixedWastage': grams(sku.makingFixedWastage),
    'FineWt': grams(sku.fineWt),
    'WastageWt': grams(sku.wastageWt),
    'FineWastageWt': grams(sku.fineWastageWt),
    'Qty': '${sku.qty}',
    'Pieces': '${sku.pieces}',
    'CutGrossWt': grams(sku.cutGrossWt),
    'CutNetWt': grams(sku.cutNetWt),
    'MRPWithoutGst': money(sku.mrpWithoutGst),
    'DiscountPerGm': money(sku.discountPerGm),
    'ItemWiseDiscount': money(sku.itemWiseDiscount),
    'Box': sku.boxName,
    'Packet': sku.packetName,
    'DeliveryStatus': sku.deliveryStatus,
    'MRP': money(sku.mrp),
    'IsMrpTaxInclusive': sku.isMrpTaxInclusive,
    'HallmarkAmount': money(sku.hallmarkAmount),
    'MetalAmount': money(sku.metalAmount),
    'TotalMakingAmount': money(sku.totalMakingAmount),
    'ItemAmount': money(sku.itemAmount),
    'ItemGSTAmount': money(sku.itemGSTAmount),
    'TotalItemAmount': money(sku.isPurchase ? sku.amount : sku.totalItemAmount),
    'RateCut': sku.rateCut,
    'OldGoldPurchase': sku.oldGoldPurchase,
    'Amount': money(sku.amount),
    'URDDescription': sku.urdDescription,
    'URDNo': sku.urdNo,
    'HUIDCode': sku.huidCode,
    'Size': sku.size,
    'soldBy': sku.soldBy,
    'IncentiveAmount': money(sku.incentiveAmount),
    'RFIDCode': sku.rfidCode,
    'BillType': sku.billType,
    'DeliveredStatus': sku.deliveryStatus.toLowerCase() == 'delivered',
    'Status': 'Sold',
    'OnlineStatus': 'Billed',
    'GSTApplied': gst,
    'gstCheckboxConfirm': '${form.gstCheckboxConfirm}',
    'ProductCode': '',
    'ProductNo': '',
    'HSNCode': '',
    'Images': '',
    'Price': '0.000',
    'MakingCharg': money(sku.totalMakingAmount),
    'SoldBy': sku.soldBy,
    'SoldById': 0,
    'QuotationItemId': sku.quotationItemId,
    'ChallanId': sku.challanId,
    'ChallanItemId': sku.challanItemId,
    'OrderedItemId': sku.orderedItemId,
    'OrderNo': sku.orderNo,
  };
}

Map<String, dynamic> paymentPayload(InvoicePayment payment, InvoiceForm form) {
  final mode = payment.mode == 'URD Adjust' ? 'UsedUrd' : payment.mode;
  final companyId = AppSession.companyId > 0 ? AppSession.companyId : _sourceInt(form.source, 'CompanyId');
  return {
    'ClientCode': AppSession.clientCode,
    'PaymentSource': payment.paymentSource.isEmpty ? 'Sale Bill' : payment.paymentSource,
    'Description': payment.description,
    'TransactionDetails': '',
    'PaymentModeType': mode,
    'CreditDebit': 'Credit',
    'Amount': _cash(payment.amount),
    'TransactionType': payment.status,
    'VendorId': 0,
    'InvoiceNumber': form.invoiceNumber,
    'CustomerId': form.customerId,
    'BillType': 'sale',
    'PaymentVisibility': 'Active',
    'FinancialYear': '${form.invoiceDate.year}',
    'Branch': form.branchName,
    'CompanyId': companyId,
    'CounterId': _sourceInt(form.source, 'CounterId'),
    'BranchId': form.branchId,
    'EmployeId': AppSession.employeeId,
    'BankId': payment.bankId,
    'MetalType': payment.metalType,
    'FineGold': payment.gold == 0 ? '' : grams(payment.gold),
    'FineSilver': payment.silver == 0 ? '' : grams(payment.silver),
    'FineOtherMetal': payment.platinum == 0 ? '' : grams(payment.platinum),
    'GoldRate': '',
    'SilverRate': '',
    'OtherMetalRate': '',
    'GoldAmount': '0',
    'SilverAmount': '',
    'OtherMetalAmount': '',
    'OldGoldGrosswt': '',
    'OldSilverGrosswt': '',
    'OtherMetalGrossWt': '0',
    'GoldPurity': payment.metalPurity,
    'SilverPurity': '',
    'OtherMetalPurity': '',
    'PurchaseOrderId': 0,
    'OrderId': 0,
    'InvoiceId': form.id,
    'RDPurchaseId': 0,
    'CustomerName': _customerLabel(form),
    'VendorName': '',
    'InwardNo': '0',
    'Status': 'Sold',
    'TDS': '0',
    'PaymentModeDate': _day(payment.paidOn ?? DateTime.now()),
    'BankName': payment.bankName,
    'ChargesPercent': payment.cardCommission,
    'ChargesAmount': payment.amount * payment.cardCommission / 100,
    'CardCommission': payment.cardCommission,
    'AccountNumber': '',
    'CreditNoteId': 0,
    'ChequeNo': payment.mode == 'Cheque' ? payment.description : '',
    'UsedLoyaltyPoints': payment.loyaltyPointsUsed,
    'EnrollmentId': int.tryParse(payment.enrollmentId) ?? 0,
    'SchemeEnrollmentId': 0,
    'EnrollmentNo': 0,
    'SchemeId': 0,
    'BenefitAmount': 0,
    'SchemeBenefitAmount': 0,
    'InstallmentAmount': 0,
    'GoldSchemeInstallmentId': 0,
    'BalanceSettleType': '',
  };
}

Map<String, dynamic> customerLedgerPayload(InvoiceForm form) {
  final totals = form.totals;
  final source = Map<String, dynamic>.from(form.customerSource);
  final balance = _money(source['BalanceAmount']) + totals.totalBalanceAmount;
  final advance = _money(source['AdvanceAmount']) - totals.totalAdvanceAmount;
  final fine = _money(source['FineGold']) - totals.totalBalanceMetal;
  source['Id'] = form.customerId;
  source['ClientCode'] = AppSession.clientCode;
  source['BranchId'] = form.branchId > 0 ? form.branchId : source['BranchId'];
  source['BalanceAmount'] = balance.toStringAsFixed(3);
  source['AdvanceAmount'] = (advance < 0 ? 0 : advance).toStringAsFixed(3);
  source['FineGold'] = fine.toStringAsFixed(3);
  if (form.customerPan.trim().isNotEmpty) source['PanNo'] = form.customerPan.trim().toUpperCase();
  source.putIfAbsent('Addresses', () => const <Map<String, dynamic>>[]);
  form.customerSource = source;
  return source;
}

double _money(Object? value) => double.tryParse('$value'.trim()) ?? 0;

double _sum(List<InvoiceSku> skus, num Function(InvoiceSku sku) pick) {
  return skus.fold<double>(0, (sum, sku) => sum + pick(sku));
}

String _textSum(List<InvoiceSku> skus, num Function(InvoiceSku sku) pick) {
  final total = _sum(skus, pick);
  return total == total.roundToDouble() ? '${total.toInt()}' : grams(total);
}

String _cash(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toString();
}

String _customerLabel(InvoiceForm form) {
  final name = form.customerName.trim();
  final mobile = form.mobile.trim().isNotEmpty ? form.mobile.trim() : '${form.customerSource['Mobile'] ?? ''}'.trim();
  if (name.isEmpty) return mobile;
  if (mobile.isEmpty) return name;
  return '$name - $mobile';
}

String _day(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

int _sourceInt(Map<String, dynamic> source, String key) {
  final value = source[key];
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}
