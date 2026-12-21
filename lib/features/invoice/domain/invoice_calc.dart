import 'dart:math' as math;

/// One invoice line. JSON keys match AdminInvoiceEntryNew / AddInvoiceNew.
class InvoiceSku {
  InvoiceSku();

  int id = 0;
  int labelledStockId = 0;
  String stockKeepingUnit = '';
  String itemCode = '';
  int skuId = 0;
  int categoryId = 0;
  String categoryName = '';
  int productId = 0;
  String productName = '';
  int designId = 0;
  String designName = '';
  int purityId = 0;
  String purityName = '';
  double totalWt = 0;
  double packingWeight = 0;
  double grossWt = 0;
  double netWt = 0;

  /// Gross before cut. Not sent to the API. Keeps a second calculate from cutting twice.
  double uncutGrossWt = 0;
  double stoneWt = 0;
  int stonePieces = 0;
  double stoneAmount = 0;
  double diamondWeight = 0;
  int diamondPieces = 0;
  double diamondAmount = 0;
  List<Map<String, dynamic>> stones = [];
  List<Map<String, dynamic>> diamonds = [];
  double metalRate = 0;
  double finePercent = 0;
  double makingPercent = 0;
  double makingPerGram = 0;
  double makingFixedAmt = 0;
  double makingFixedWastage = 0;
  double fineWt = 0;
  double wastageWt = 0;
  double fineWastageWt = 0;
  double qty = 1;
  int pieces = 1;
  double cutGrossWt = 0;
  double cutNetWt = 0;
  double mrp = 0;
  double mrpWithoutGst = 0;
  bool isMrpTaxInclusive = false;
  double discountPercent = 0;
  double discountPerGm = 0;
  double itemWiseDiscount = 0;
  double hallmarkAmount = 0;
  double metalAmount = 0;
  double totalMakingAmount = 0;
  double itemAmount = 0;
  double itemGSTAmount = 0;
  double totalItemAmount = 0;
  bool rateCut = false;
  bool oldGoldPurchase = false;
  double amount = 0;
  String urdDescription = '';
  String urdNo = '';
  String huidCode = '';
  String size = '';
  String soldBy = '';
  String deliveryStatus = 'Delivered';
  String boxName = '';
  String packetName = '';
  double incentiveAmount = 0;
  String rfidCode = '';
  String billType = 'sale';
  bool repair = false;
  bool internalSale = false;
  int quotationItemId = 0;
  int challanId = 0;
  int challanItemId = 0;
  int orderedItemId = 0;
  String orderNo = '';
  double availableWt = 0;
  String description = '';

  bool get isPurchase => billType == 'purchase';
  bool get isSaleLike => !isPurchase;
}

class InvoicePayment {
  InvoicePayment();

  String mode = 'Cash';
  double amount = 0;
  String status = 'received';
  String description = '';
  String paymentSource = 'Sale Bill';
  String metalType = '';
  String metalPurity = '';
  double metalFinePaid = 0;
  double metalCashRatePerGram = 0;
  double metalCashTotalAmount = 0;
  String advanceFrom = '';
  String creditNoteNo = '';
  String salesman = '';
  DateTime? paidOn;
  String bankName = '';
  double cardCommission = 0;
  double gold = 0;
  double silver = 0;
  double platinum = 0;
  double loyaltyPointsUsed = 0;
  String enrollmentId = '';
  String squarePaymentId = '';
  int bankId = 0;
}

class InvoiceTotals {
  double totalFineMetal = 0;
  double totalTaxableAmount = 0;
  double totalUrdAmount = 0;
  double totalGst = 0;
  double totalRODiscount = 0;
  double totalBillAmount = 0;
  double totalPaidAmount = 0;
  double totalPaidMetal = 0;
  double totalBalanceMetal = 0;
  double totalAdvanceAmount = 0;
  double totalCreditNoteAmount = 0;
  double totalBalanceAmount = 0;
  double totalDiamondAmount = 0;
  double tds = 0;
  double finePercent = 0;
  double wastagePercent = 0;
}

const invoiceCashModes = ['Cash', 'Card', 'UPI', 'RTGS', 'Cheque'];
const invoiceMetalModes = ['Metal', 'Cash to Metal', 'Metal to Cash'];
const invoiceReceiveOnlyModes = [
  'Advance Used',
  'URD Adjust',
  'Credit Note Used',
  'Loyalty Points',
  'Gold Scheme',
];
const invoiceCategoryWiseClients = {'LS000390', 'LS000030'};

const _panPattern = r'^[A-Z]{5}[0-9]{4}[A-Z]$';

/// Web calculateAmount for one SKU. Weights stay at 3 decimals, money at 2.
void calculateSku(
  InvoiceSku sku, {
  required bool isGstOnItem,
  required double taxPercent,
}) {
  final baseGross = sku.totalWt > 0
      ? math.max(0.0, sku.totalWt - sku.packingWeight)
      : (sku.uncutGrossWt > 0 ? sku.uncutGrossWt : sku.grossWt);
  sku.uncutGrossWt = baseGross;
  sku.grossWt = _round3(math.max(0, baseGross - sku.cutGrossWt));
  final stoneDeduct = _stoneDeduct(sku);
  final diamondDeduct = _diamondDeduct(sku);
  sku.stoneWt = sku.stones.isEmpty ? sku.stoneWt : _round3(stoneDeduct);
  sku.diamondWeight = sku.diamonds.isEmpty ? sku.diamondWeight : _round3(diamondDeduct * 5);
  final baseNet = math.max(0.0, baseGross - stoneDeduct - diamondDeduct);
  final cutNet = sku.cutNetWt > 0 ? sku.cutNetWt : sku.cutGrossWt;
  sku.netWt = _round3(math.max(0, baseNet - cutNet));
  sku.fineWt = _round3(sku.finePercent / 100 * sku.netWt);
  sku.wastageWt = _round3(sku.makingPercent / 100 * sku.netWt);
  sku.fineWastageWt = _round3(sku.fineWt + sku.wastageWt + sku.makingFixedWastage);

  if (sku.repair) {
    sku.billType = 'repair';
  } else if (sku.internalSale) {
    sku.billType = 'internalsale';
  } else if (sku.oldGoldPurchase) {
    sku.billType = 'purchase';
  } else if (sku.itemCode.trim().isEmpty) {
    sku.billType = 'unlabelled';
  } else {
    sku.billType = 'sale';
  }

  if (sku.mrp > 0 && !sku.isPurchase) {
    if (sku.isMrpTaxInclusive && taxPercent > 0) {
      final base = sku.mrp / (1 + taxPercent / 100);
      sku.itemAmount = _round2(base);
      sku.itemGSTAmount = _round2(sku.mrp - sku.itemAmount);
      sku.totalItemAmount = _round2(sku.mrp);
    } else {
      sku.itemAmount = _round2(sku.mrp);
      sku.itemGSTAmount = taxPercent > 0 ? _round2(sku.mrp * taxPercent / 100) : 0;
      sku.totalItemAmount = _round2(sku.itemAmount + (isGstOnItem ? sku.itemGSTAmount : 0));
    }
    sku.metalAmount = 0;
    sku.totalMakingAmount = 0;
    return;
  }

  if (sku.oldGoldPurchase) {
    sku.rateCut = false;
    if (sku.metalRate > 0) sku.amount = _round2(sku.fineWt * sku.metalRate);
    sku.metalAmount = sku.amount;
    sku.itemAmount = sku.amount;
    sku.itemGSTAmount = 0;
    sku.totalItemAmount = sku.amount;
    sku.totalMakingAmount = 0;
    return;
  }

  final net = sku.netWt;
  final rate = sku.metalRate;
  sku.rateCut = rate > 0;
  final useRate = sku.rateCut;
  double making;
  double base;
  if (useRate) {
    making = (sku.makingPercent / 100) * net * rate +
        sku.makingPerGram * net +
        rate * sku.makingFixedWastage +
        sku.makingFixedAmt;
    sku.metalAmount = _round2(rate * net);
    base = sku.metalAmount + making + sku.stoneAmount + sku.hallmarkAmount + sku.diamondAmount;
  } else {
    making = sku.makingPerGram * net + sku.makingFixedAmt;
    sku.metalAmount = 0;
    base = making + sku.hallmarkAmount + sku.stoneAmount + sku.diamondAmount;
  }
  sku.totalMakingAmount = _round2(making);
  final discount = base * sku.discountPercent / 100 + sku.discountPerGm * net;
  sku.itemAmount = _round2(math.max(0, base - discount));
  if (useRate) {
    sku.fineWt = 0;
    sku.wastageWt = 0;
    sku.fineWastageWt = 0;
  }
  sku.itemGSTAmount = taxPercent > 0 ? _round2(sku.itemAmount * taxPercent / 100) : 0;
  if (isGstOnItem) {
    sku.totalItemAmount = _round2(sku.itemAmount + sku.itemGSTAmount);
  } else {
    sku.totalItemAmount = sku.itemAmount;
  }
}

InvoiceTotals calculateInvoice({
  required List<InvoiceSku> skus,
  required List<InvoicePayment> payments,
  required bool gstApplied,
  required bool isGstOnItem,
  required double taxPercent,
  required double gstDiscount,
  required double discountPercent,
  required double manualRoDiscount,
  required double courierCharge,
  required double additionalTax,
  required bool additionalTaxOn,
  required bool showTds,
}) {
  for (final sku in skus) {
    calculateSku(sku, isGstOnItem: isGstOnItem, taxPercent: taxPercent);
  }
  final totals = InvoiceTotals();
  var inclusiveBase = 0.0;
  for (final sku in skus) {
    totals.totalDiamondAmount += sku.diamondAmount;
    if (sku.isPurchase) {
      totals.totalUrdAmount += sku.amount;
      continue;
    }
    totals.totalTaxableAmount += sku.itemAmount;
    totals.totalFineMetal += sku.fineWastageWt;
    if (sku.mrp > 0 && sku.isMrpTaxInclusive) inclusiveBase += sku.itemAmount;
  }
  totals.totalTaxableAmount = _round2(totals.totalTaxableAmount);
  totals.totalUrdAmount = _round2(totals.totalUrdAmount);
  totals.totalFineMetal = _round3(totals.totalFineMetal);
  totals.totalDiamondAmount = _round2(totals.totalDiamondAmount);
  totals.totalRODiscount = _round2(manualRoDiscount + totals.totalTaxableAmount * discountPercent / 100);
  final taxBase = math.max(0, totals.totalTaxableAmount - inclusiveBase);
  if (gstApplied && !isGstOnItem) {
    totals.totalGst = _round2(math.max(0, taxBase * taxPercent / 100 - gstDiscount));
  }
  if (showTds && totals.totalTaxableAmount > 5000000) {
    totals.tds = _round2(totals.totalTaxableAmount * 0.001);
  }
  final extra = additionalTaxOn ? additionalTax : 0;
  if (gstApplied && !isGstOnItem) {
    totals.totalBillAmount = _round2(
      totals.totalTaxableAmount +
          totals.totalGst -
          totals.totalRODiscount -
          totals.totalUrdAmount -
          gstDiscount +
          courierCharge +
          totals.tds +
          extra,
    );
  } else {
    totals.totalBillAmount = _round2(
      totals.totalTaxableAmount -
          totals.totalRODiscount -
          totals.totalUrdAmount -
          gstDiscount +
          courierCharge +
          totals.tds +
          extra,
    );
  }

  for (final payment in payments) {
    final mode = payment.mode;
    if (mode == 'Advance Used') {
      totals.totalAdvanceAmount += payment.amount;
    } else if (mode == 'Credit Note Used') {
      totals.totalCreditNoteAmount += payment.amount;
    }
    if (mode == 'Metal' || mode == 'Cash to Metal') {
      totals.totalPaidMetal += payment.metalFinePaid;
    }
    final countsAsCash = mode != 'Metal' && mode != 'Cash to Metal';
    if (!countsAsCash) {
      // Fine weight is already in TotalPaidMetal.
    } else if (payment.status == 'paid') {
      totals.totalPaidAmount -= payment.amount;
    } else {
      totals.totalPaidAmount += payment.amount;
    }
  }
  totals.totalPaidAmount = _round2(totals.totalPaidAmount);
  totals.totalAdvanceAmount = _round2(totals.totalAdvanceAmount);
  totals.totalCreditNoteAmount = _round2(totals.totalCreditNoteAmount);
  totals.totalPaidMetal = _round3(totals.totalPaidMetal);
  totals.totalBalanceMetal = _round3(totals.totalFineMetal - totals.totalPaidMetal);
  var balance = _round2(totals.totalBillAmount - totals.totalPaidAmount);
  if (balance.abs() <= 0.99) balance = 0;
  totals.totalBalanceAmount = balance;
  return totals;
}

/// Empty list means the invoice can be saved.
List<String> validateInvoice({
  required int branchId,
  required String customerName,
  required List<InvoiceSku> skus,
  required InvoiceTotals totals,
  required List<InvoicePayment> payments,
  required bool gstApplied,
  required double taxPercent,
  required bool settleAdjust,
  required bool settleCredit,
  required double adjustAmount,
  required double creditAmount,
  required double customerAdvance,
  required double previousAdvanceUsed,
  required bool applyIndianRules,
  required String customerPan,
  required int sourceCustomerId,
  required int customerId,
  required bool panAccepted,
}) {
  final errors = <String>[];
  if (branchId <= 0) errors.add('Branch is required');
  if (gstApplied && taxPercent <= 0) errors.add('Tax is not loaded for this branch');
  if (skus.isEmpty) errors.add('Add at least one item');
  if (skus.isNotEmpty && skus.every((sku) => sku.isPurchase)) {
    errors.add('Only URD Purchases cannot be executed from the Invoice screen. Please use the URD Purchase screen instead.');
  }
  if (skus.isNotEmpty && customerName.trim().isEmpty) {
    errors.add('Select a customer before adding items');
  }
  if (totals.totalBillAmount >= 0 && (totals.totalPaidAmount - totals.totalBillAmount) > 1) {
    errors.add('Paid amount is more than the bill');
  }
  if (gstApplied && totals.totalFineMetal > 0) {
    errors.add('GST and fine metal cannot be billed together');
  }
  if (totals.totalBalanceAmount < 0) {
    final due = _round2(totals.totalBalanceAmount.abs());
    final settled = _round2(adjustAmount + creditAmount);
    if (!settleAdjust && !settleCredit) {
      errors.add('Balance is negative. Settle it as adjust or credit');
    } else if ((settled - due).abs() > 0.001) {
      errors.add('Settle amounts must equal the amount due');
    }
  }
  for (final sku in skus) {
    if (sku.billType == 'unlabelled' && sku.availableWt > 0 && sku.netWt > sku.availableWt + 0.0005) {
      errors.add('Unlabelled weight is more than available stock');
    }
    if (sku.challanId > 0 && sourceCustomerId > 0 && customerId > 0 && sourceCustomerId != customerId) {
      errors.add('Challan customer must match this invoice');
    }
  }
  if (applyIndianRules) {
    for (final payment in payments) {
      if (payment.mode == 'Cash' && payment.amount >= 200000) {
        errors.add('A single cash payment cannot be 200000 or more');
      }
    }
    if (totals.totalBillAmount > 200000 && customerPan.trim().isEmpty && !panAccepted) {
      errors.add('PAN_REQUIRED');
    } else if (customerPan.trim().isNotEmpty && !RegExp(_panPattern).hasMatch(customerPan.trim().toUpperCase())) {
      errors.add('Enter a valid PAN');
    }
  }
  final advanceUsed = payments.where((payment) => payment.mode == 'Advance Used').fold<double>(0, (sum, payment) => sum + payment.amount);
  final availableAdvance = customerAdvance + previousAdvanceUsed;
  if (advanceUsed - availableAdvance > 0.05) {
    errors.add('Advance used is more than the customer advance');
  }
  for (final payment in payments) {
    if (payment.mode == 'URD Adjust' && payment.advanceFrom.trim().isEmpty) {
      errors.add('URD Adjust needs the URD bill it is adjusted from');
    }
    if (payment.mode == 'Credit Note Used' && payment.creditNoteNo.trim().isEmpty) {
      errors.add('Select a credit note');
    }
    if (invoiceMetalModes.contains(payment.mode)) {
      if (payment.metalPurity.trim().isEmpty || payment.metalFinePaid <= 0 || payment.metalCashRatePerGram <= 0) {
        errors.add('Metal payment needs purity, fine weight and rate');
      }
    }
  }
  return errors;
}

String balanceSettleType({required bool adjust, required bool credit}) {
  if (adjust && credit) return 'Both';
  if (credit) return 'Credit';
  if (adjust) return 'AdjustInBillOrder';
  return '';
}

double _stoneDeduct(InvoiceSku sku) {
  if (sku.stones.isEmpty) return sku.stoneWt;
  var total = 0.0;
  for (final stone in sku.stones) {
    final deduct = '${stone['StoneDeduct'] ?? 'Yes'}'.trim().toLowerCase();
    if (deduct == 'no') continue;
    final weight = double.tryParse('${stone['StoneWeight'] ?? stone['Weight'] ?? 0}') ?? 0;
    final unit = '${stone['Unit'] ?? stone['StoneUnit'] ?? ''}'.toLowerCase();
    total += unit.contains('gram') || unit == 'gm' || unit == 'g' ? weight : weight * 0.2;
  }
  return total;
}

double _diamondDeduct(InvoiceSku sku) {
  if (sku.diamonds.isEmpty) return sku.diamondWeight / 5;
  var total = 0.0;
  for (final diamond in sku.diamonds) {
    final deduct = '${diamond['DiamondDeduct'] ?? ''}'.trim().toLowerCase();
    if (deduct.isNotEmpty && deduct != 'yes') continue;
    final weight = double.tryParse('${diamond['DiamondWeight'] ?? diamond['Weight'] ?? 0}') ?? 0;
    total += weight / 5;
  }
  return total;
}

double _round2(double value) => (value * 100).roundToDouble() / 100;

double _round3(double value) => (value * 1000).roundToDouble() / 1000;
