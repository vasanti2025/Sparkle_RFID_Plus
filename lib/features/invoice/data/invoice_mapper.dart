import 'dart:convert';

import '../domain/invoice_calc.dart';
import '../domain/invoice_form.dart';

List<Map<String, dynamic>> invoiceRows(dynamic body) {
  if (body is List) {
    return [for (final row in body) if (row is Map) Map<String, dynamic>.from(row)];
  }
  if (body is Map) {
    for (final key in const ['data', 'Data', 'items', 'Items', 'Result', 'result', 'Invoice']) {
      final nested = body[key];
      if (nested is List || nested is Map) {
        final rows = invoiceRows(nested);
        if (rows.isNotEmpty) return rows;
      }
    }
    if (body['InvoiceNo'] != null || body['Id'] != null || body['InvoiceItem'] != null) {
      return [Map<String, dynamic>.from(body)];
    }
  }
  return const [];
}

/// Invoice list rows, including a list nested under an unknown key.
List<Map<String, dynamic>> invoiceListRows(dynamic body) {
  final lists = <List<Map<String, dynamic>>>[];
  _gatherInvoiceLists(body, lists, 0);
  for (final rows in lists) {
    if (rows.any(_hasInvoiceNo)) return rows;
  }
  if (lists.isNotEmpty) return lists.first;
  return invoiceRows(body);
}

void _gatherInvoiceLists(dynamic body, List<List<Map<String, dynamic>>> lists, int depth) {
  if (body == null || depth > 5) return;
  if (body is String) {
    final text = body.trim();
    if (!text.startsWith('{') && !text.startsWith('[')) return;
    try {
      _gatherInvoiceLists(jsonDecode(text), lists, depth + 1);
    } catch (_) {}
    return;
  }
  if (body is List) {
    final maps = [for (final row in body) if (row is Map) Map<String, dynamic>.from(row)];
    if (maps.isNotEmpty) {
      lists.add(maps);
      return;
    }
    for (final row in body) {
      _gatherInvoiceLists(row, lists, depth + 1);
    }
    return;
  }
  if (body is Map) {
    for (final value in body.values) {
      _gatherInvoiceLists(value, lists, depth + 1);
    }
  }
}

bool _hasInvoiceNo(Map<String, dynamic> row) {
  return row['InvoiceNo'] != null || row['invoiceNo'] != null || row['InvoiceNumber'] != null || row['InvoiceId'] != null;
}

InvoiceForm invoiceFormFromApi(Map<String, dynamic> row) {
  final form = InvoiceForm();
  form.source = Map<String, dynamic>.from(row);
  form.id = _int(row['Id'] ?? row['InvoiceId']);
  form.invoiceNumber = _text(row['InvoiceNo'] ?? row['invoiceNumber']);
  form.customerId = _int(row['CustomerId']);
  form.customerName = _text(row['CustomerName'] ?? row['customerName']);
  form.mobile = _text(row['Mobile']);
  form.customerPan = _text(row['PanNo'] ?? row['PAN']);
  form.customerState = _text(row['CustomerState'] ?? row['State']);
  form.branchId = _int(row['BranchId']);
  form.branchName = _text(row['BranchName']);
  form.branchState = _text(row['BranchState']);
  form.soldBy = _text(row['SoldBy']);
  form.gstCheckbox = _bool(row['GSTApplied'] ?? row['gstCheckbox'], fallback: true);
  form.gstCheckboxConfirm = _bool(row['gstCheckboxConfirm'], fallback: form.gstCheckbox);
  form.courierCharge = _num(row['CourierCharge']);
  form.gstDiscout = _num(row['gstDiscout']);
  form.discountPercent = _num(row['discountPercent']);
  form.manualRODiscountAmount = _num(row['ManualRODiscountAmount']);
  form.advanceamount = _num(row['advanceamount'] ?? row['AdvanceAmount']);
  form.totalFineGold = _num(row['TotalFineGold'] ?? row['FineGold']);
  form.quotationId = _int(row['QuotationId']);
  form.quotationNo = _text(row['QuotationNo']);
  form.taxPercent = _num(row['TaxAmount']) == 0 ? 3 : _num(row['TaxAmount']);
  form.taxName = _text(row['TaxName']).isEmpty ? 'GST' : _text(row['TaxName']);
  final items = row['InvoiceItem'] ?? row['skus'];
  if (items is List) {
    for (final item in items) {
      if (item is Map) form.skus.add(skuFromApi(Map<String, dynamic>.from(item)));
    }
  }
  final payments = row['Payments'] ?? row['paymentTypes'];
  if (payments is List) {
    for (final payment in payments) {
      if (payment is Map) {
        final parsed = paymentFromApi(Map<String, dynamic>.from(payment));
        if (parsed.mode == 'Advance Used') form.previousAdvanceUsed += parsed.amount;
        form.payments.add(parsed);
      }
    }
  }
  form.recalculate();
  return form;
}

InvoiceSku skuFromApi(Map<String, dynamic> row) {
  final sku = InvoiceSku();
  sku.id = _int(row['Id']);
  sku.labelledStockId = _int(row['LabelledStockId'] ?? row['Id']);
  sku.itemCode = _text(row['ItemCode']);
  sku.stockKeepingUnit = _text(row['StockKeepingUnit'] ?? row['SKU'] ?? row['SKUName']);
  sku.skuId = _int(row['SKUId']);
  sku.categoryId = _int(row['CategoryId']);
  sku.categoryName = _text(row['CategoryName']);
  sku.productId = _int(row['ProductId']);
  sku.productName = _text(row['ProductName']);
  sku.designId = _int(row['DesignId']);
  sku.designName = _text(row['DesignName']);
  sku.purityId = _int(row['PurityId']);
  sku.purityName = _text(row['PurityName']);
  sku.totalWt = _num(row['TotalWt'] ?? row['TotalWeight']);
  sku.packingWeight = _num(row['PackingWeight'] ?? row['PackingWt']);
  sku.grossWt = _num(row['GrossWt'] ?? row['GrossWeight']);
  if (sku.totalWt <= 0 && sku.grossWt > 0) sku.totalWt = sku.grossWt + sku.packingWeight;
  sku.netWt = _num(row['NetWt'] ?? row['NetWeight']);
  sku.stoneWt = _num(row['StoneWt'] ?? row['TotalStoneWeight']);
  sku.stonePieces = _int(row['StonePieces'] ?? row['TotalStonePieces']);
  sku.stoneAmount = _num(row['StoneAmount'] ?? row['TotalStoneAmount']);
  sku.diamondWeight = _num(row['DiamondWeight'] ?? row['TotalDiamondWeight']);
  sku.diamondPieces = _int(row['DiamondPieces']);
  sku.diamondAmount = _num(row['DiamondAmount'] ?? row['TotalDiamondAmount']);
  sku.metalRate = _num(row['MetalRate'] ?? row['Rate'] ?? row['TodaysRate'] ?? row['TodayRate'] ?? row['RatePerGram']);
  if (sku.metalRate <= 0) {
    sku.metalRate = _num(row['TodaysRate'] ?? row['TodayRate'] ?? row['RatePerGram']);
  }
  sku.finePercent = _num(row['FinePercent']);
  sku.makingPercent = _num(row['MakingPercent'] ?? row['MakingPercentage']);
  sku.makingPerGram = _num(row['MakingPerGram']);
  sku.makingFixedAmt = _num(row['MakingFixedAmt']);
  sku.makingFixedWastage = _num(row['MakingFixedWastage']);
  sku.qty = _num(row['Qty']) == 0 ? 1 : _num(row['Qty']).roundToDouble();
  sku.pieces = _int(row['Pieces']);
  if (sku.pieces <= 0) sku.pieces = sku.qty.round();
  sku.cutGrossWt = _num(row['CutGrossWt']);
  sku.cutNetWt = _num(row['CutNetWt']);
  sku.mrp = _num(row['MRP']);
  sku.mrpWithoutGst = _num(row['MRPWithoutGst'] ?? row['MrpWithoutGst']);
  sku.discountPerGm = _num(row['DiscountPerGm']);
  sku.itemWiseDiscount = _num(row['ItemWiseDiscount']);
  sku.isMrpTaxInclusive = _bool(row['IsMrpTaxInclusive'], fallback: false);
  sku.hallmarkAmount = _num(row['HallmarkAmount'] ?? row['Hallmark']);
  sku.rateCut = _bool(row['RateCut'], fallback: sku.metalRate > 0);
  sku.oldGoldPurchase = _bool(row['OldGoldPurchase'], fallback: false);
  sku.amount = _num(row['Amount']);
  sku.urdDescription = _text(row['URDDescription']);
  sku.urdNo = _text(row['URDNo']);
  sku.huidCode = _text(row['HUIDCode']);
  sku.rfidCode = _text(row['RFIDCode']);
  sku.soldBy = _text(row['soldBy'] ?? row['SoldBy']);
  sku.incentiveAmount = _num(row['IncentiveAmount']);
  sku.boxName = _text(row['Box'] ?? row['BoxName']);
  sku.packetName = _text(row['Packet'] ?? row['PacketName']);
  sku.deliveryStatus = _text(row['DeliveryStatus']).isEmpty
      ? (_bool(row['DeliveredStatus'], fallback: true) ? 'Delivered' : 'Pending')
      : _text(row['DeliveryStatus']);
  sku.challanId = _int(row['ChallanId']);
  sku.repair = _text(row['BillType']) == 'repair';
  sku.internalSale = _text(row['BillType']) == 'internalsale';
  if (row['Stones'] is List) {
    sku.stones = [for (final stone in row['Stones'] as List) if (stone is Map) Map<String, dynamic>.from(stone)];
  }
  if (row['Diamonds'] is List) {
    sku.diamonds = [for (final stone in row['Diamonds'] as List) if (stone is Map) Map<String, dynamic>.from(stone)];
  }
  return sku;
}

InvoiceSku skuFromStock(Map<String, dynamic> row, {double metalRate = 0}) {
  final sku = skuFromApi(row);
  if (sku.metalRate <= 0) sku.metalRate = metalRate;
  sku.rateCut = sku.metalRate > 0;
  if (sku.labelledStockId == 0) sku.labelledStockId = _int(row['Id']);
  return sku;
}

/// Quotation lines copied onto a new invoice. The quotation item id stays on
/// [InvoiceSku.quotationItemId]; the invoice line id starts at 0.
InvoiceSku skuFromQuotationItem(Map<String, dynamic> row) {
  final sku = skuFromApi(row);
  final lineId = _int(row['Id']);
  final quotedId = _int(row['QuotationItemId'] ?? row['quotationitemid']);
  sku.quotationItemId = lineId > 0 ? lineId : quotedId;
  sku.id = 0;
  sku.labelledStockId = _int(row['LabelledStockId']);
  if (row['Qty'] == null && row['Quantity'] != null) {
    final quantity = _num(row['Quantity']);
    if (quantity > 0) sku.qty = quantity;
  }
  if (sku.pieces <= 0) sku.pieces = sku.qty.round();
  if (sku.finePercent == 0) sku.finePercent = _num(row['FinePercentage']);
  if (sku.makingPercent == 0) sku.makingPercent = _num(row['MakingPercentage']);
  if (sku.stoneAmount == 0) sku.stoneAmount = _num(row['TotalStoneAmount']);
  if (sku.diamondAmount == 0) sku.diamondAmount = _num(row['TotalDiamondAmount']);
  if (sku.itemCode.trim().isEmpty) sku.itemCode = _text(row['RFIDCode']);
  return sku;
}

List<Map<String, dynamic>> quotationItemRows(Map<String, dynamic> source) {
  for (final key in const ['QuotationItem', 'QuotationItems', 'quotationItem', 'quotationItems', 'Items', 'items']) {
    final value = source[key];
    if (value is List) {
      final rows = [for (final row in value) if (row is Map) Map<String, dynamic>.from(row)];
      if (rows.isNotEmpty) return rows;
    }
    if (value is Map) return [Map<String, dynamic>.from(value)];
  }
  return const [];
}

InvoicePayment paymentFromApi(Map<String, dynamic> row) {
  final payment = InvoicePayment();
  final mode = _text(row['PaymentModeType'] ?? row['mode']);
  payment.mode = mode == 'UsedUrd' ? 'URD Adjust' : (mode.isEmpty ? 'Cash' : mode);
  payment.amount = _num(row['Amount'] ?? row['amount']);
  payment.status = _text(row['TransactionType'] ?? row['status']).isEmpty
      ? 'received'
      : _text(row['TransactionType'] ?? row['status']);
  payment.description = _text(row['Description'] ?? row['description']);
  payment.metalFinePaid = _num(row['MetalFinePaid']);
  payment.metalCashRatePerGram = _num(row['MetalCashRatePerGram']);
  payment.metalPurity = _text(row['MetalPurity']);
  payment.advanceFrom = _text(row['advanceFrom']);
  payment.creditNoteNo = _text(row['creditNoteNo']);
  payment.bankId = _int(row['BankId'] ?? row['bankId']);
  payment.bankName = _text(row['BankName']);
  payment.salesman = _text(row['Salesman'] ?? row['SoldBy']);
  payment.cardCommission = _num(row['CardCommission'] ?? row['ChargesPercent']);
  payment.gold = _num(row['FineGold'] ?? row['GoldAmount']);
  payment.silver = _num(row['FineSilver'] ?? row['SilverAmount']);
  payment.platinum = _num(row['FineOtherMetal'] ?? row['OtherMetalAmount']);
  return payment;
}

double _num(Object? value) => double.tryParse('${value ?? ''}'.replaceAll(',', '')) ?? 0;

int _int(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? 0;
}

String _text(Object? value) => value?.toString().trim() ?? '';

bool _bool(Object? value, {required bool fallback}) {
  if (value is bool) return value;
  final text = '${value ?? ''}'.toLowerCase();
  if (text == 'true' || text == '1') return true;
  if (text == 'false' || text == '0') return false;
  return fallback;
}
