import 'invoice_calc.dart';

/// Create/edit state. Field names match the web invoice entry form.
class InvoiceForm {
  int id = 0;
  String invoiceNumber = '';
  DateTime invoiceDate = DateTime.now();
  int branchId = 0;
  String branchName = '';
  int customerId = 0;
  String customerName = '';
  Map<String, dynamic> customerSource = {};
  String mobile = '';
  String customerPan = '';
  String customerState = '';
  double totalFineGold = 0;
  double advanceamount = 0;
  double balanceamount = 0;
  double previousAdvanceUsed = 0;
  String soldBy = '';
  bool gstCheckbox = true;
  bool gstCheckboxConfirm = true;
  int quotationId = 0;
  String quotationNo = '';
  String orderNo = '';
  int offerId = 0;
  String offerName = '';
  int giftId = 0;
  String giftName = '';
  int couponId = 0;
  String selectedCouponCode = '';
  double courierCharge = 0;
  bool additionalTaxCheckbox = false;
  double additionalTax = 0;
  double gstDiscout = 0;
  double discountPercent = 0;
  double manualRODiscountAmount = 0;
  final List<InvoiceSku> skus = [];
  final List<InvoicePayment> payments = [];
  bool settleAdjust = false;
  bool settleCredit = false;
  double adjustInBillOrderBalanceAmount = 0;
  double creditBalanceAmount = 0;
  double taxPercent = 3;
  String taxName = 'GST';
  bool isGstOnItem = false;
  bool showTds = false;
  bool isWholesaler = false;
  bool applyIndianRules = true;
  bool panAccepted = false;
  String branchState = '';
  String branchCountry = 'India';
  int sourceCustomerId = 0;
  int categoryId = 0;
  Map<String, dynamic> source = const {};
  InvoiceTotals totals = InvoiceTotals();

  void recalculate() {
    totals = calculateInvoice(
      skus: skus,
      payments: payments,
      gstApplied: gstCheckbox,
      isGstOnItem: isGstOnItem && gstCheckbox,
      taxPercent: gstCheckbox ? taxPercent : 0,
      gstDiscount: gstDiscout,
      discountPercent: discountPercent,
      manualRoDiscount: manualRODiscountAmount,
      courierCharge: courierCharge,
      additionalTax: additionalTax,
      additionalTaxOn: additionalTaxCheckbox,
      showTds: showTds && branchCountry.toLowerCase() == 'india',
    );
  }

  List<String> validate() {
    recalculate();
    return validateInvoice(
      branchId: branchId,
      customerName: customerName,
      skus: skus,
      totals: totals,
      payments: payments,
      gstApplied: gstCheckbox,
      taxPercent: taxPercent,
      settleAdjust: settleAdjust,
      settleCredit: settleCredit,
      adjustAmount: adjustInBillOrderBalanceAmount,
      creditAmount: creditBalanceAmount,
      customerAdvance: advanceamount,
      previousAdvanceUsed: previousAdvanceUsed,
      applyIndianRules: applyIndianRules && branchCountry.toLowerCase() == 'india',
      customerPan: customerPan,
      sourceCustomerId: sourceCustomerId,
      customerId: customerId,
      panAccepted: panAccepted,
    );
  }
}
