import 'dart:convert';

import '../../quotation/domain/entities/quotation_field.dart';

/// Kept in the app. The GRN form loads mob_grn from GetAllUserPermissions.
const grnStaticPermissionJson = r'''
[
  {
    "Modules": [
      {
        "PageName": "purchase_grn_new",
        "PageDisplayName": "GRN",
        "PagePermission": "enable",
        "Create": true,
        "Edit": true,
        "Delete": true,
        "Full": true,
        "isMobView": true,
        "PageControls": [
          {"Id": 960001, "key": "vendorName", "label": "Vendor Name", "placeholder": "", "priority": 1, "type": "dropdown", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960002, "key": "branchId", "label": "Branch", "placeholder": "", "priority": 2, "type": "dropdown", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960003, "key": "invoiceNo", "label": "Voucher No", "placeholder": "", "priority": 3, "type": "input", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960004, "key": "lotNo", "label": "Lot No", "placeholder": "", "priority": 4, "type": "input", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960005, "key": "purchaseDate", "label": "Date", "placeholder": "", "priority": 5, "type": "date", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960006, "key": "orderNo", "label": "P Order Number", "placeholder": "", "priority": 6, "type": "input", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960007, "key": "rateCutNo", "label": "Rate Cut No.", "placeholder": "", "priority": 7, "type": "input", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960008, "key": "fineGold", "label": "Fine Gold", "placeholder": "", "priority": 8, "type": "number", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960009, "key": "fineSilver", "label": "Fine Silver", "placeholder": "", "priority": 9, "type": "number", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960010, "key": "advanceAmount", "label": "Advance Amount", "placeholder": "", "priority": 10, "type": "number", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960011, "key": "balanceAmount", "label": "Balance Amount", "placeholder": "", "priority": 11, "type": "number", "visibility": "ReadWrite", "place": "top"},
          {"Id": 960101, "key": "sku", "label": "Enter Sku", "placeholder": "", "priority": 1, "type": "dropdown", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960102, "key": "category", "label": "Category", "placeholder": "", "priority": 2, "type": "dropdown", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960103, "key": "product", "label": "Product", "placeholder": "", "priority": 3, "type": "dropdown", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960104, "key": "design", "label": "Design", "placeholder": "", "priority": 4, "type": "dropdown", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960105, "key": "purity", "label": "Purity", "placeholder": "", "priority": 5, "type": "dropdown", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960106, "key": "totalWt", "label": "Total Wt", "placeholder": "", "priority": 6, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960107, "key": "packingWt", "label": "Packing Wt", "placeholder": "", "priority": 7, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960108, "key": "grossWt", "label": "Gross Wt", "placeholder": "", "priority": 8, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960109, "key": "stoneWt", "label": "Stone Wt", "placeholder": "", "priority": 9, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960110, "key": "diamondWt", "label": "Diamond Wt (ct)", "placeholder": "", "priority": 10, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960111, "key": "netWt", "label": "Net Wt", "placeholder": "", "priority": 11, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960112, "key": "qty", "label": "Qty", "placeholder": "", "priority": 12, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960113, "key": "pieces", "label": "Pieces", "placeholder": "", "priority": 13, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960114, "key": "ratePerGram", "label": "Rate/Gm", "placeholder": "", "priority": 14, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960115, "key": "finePercent", "label": "Fine %", "placeholder": "", "priority": 15, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960116, "key": "wastagePercent", "label": "Wastage %", "placeholder": "", "priority": 16, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960117, "key": "makingPerGram", "label": "Making/Gm", "placeholder": "", "priority": 17, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960118, "key": "fixedWastage", "label": "Fixed Wastage", "placeholder": "", "priority": 18, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960119, "key": "fixedMaking", "label": "Fix Amount", "placeholder": "", "priority": 19, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960120, "key": "stonePcs", "label": "Stone Pcs", "placeholder": "", "priority": 20, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960121, "key": "stoneAmount", "label": "Stone Amt", "placeholder": "", "priority": 21, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960122, "key": "hallmarkAmount", "label": "Hallmark", "placeholder": "", "priority": 22, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960123, "key": "clipQty", "label": "Clip Qty", "placeholder": "", "priority": 23, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960124, "key": "clipWt", "label": "Clip Wt", "placeholder": "", "priority": 24, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960125, "key": "tagWt", "label": "Tag Wt", "placeholder": "", "priority": 25, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960126, "key": "findingWt", "label": "Finding Wt", "placeholder": "", "priority": 26, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960127, "key": "lanyardWt", "label": "Lanyard Wt", "placeholder": "", "priority": 27, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960128, "key": "pouchWt", "label": "Pouch Wt", "placeholder": "", "priority": 28, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960129, "key": "metalAmount", "label": "Metal Amount", "placeholder": "", "priority": 29, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960130, "key": "totalMakingAmount", "label": "T. Making Amount", "placeholder": "", "priority": 30, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960131, "key": "itemAmount", "label": "T. Item Amount", "placeholder": "", "priority": 31, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960132, "key": "fineWt", "label": "Fine Wt", "placeholder": "", "priority": 32, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960133, "key": "wastageWt", "label": "Wastage Wt", "placeholder": "", "priority": 33, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960134, "key": "fineWastageWt", "label": "Fine + Wastage", "placeholder": "", "priority": 34, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960135, "key": "testing", "label": "Testing", "placeholder": "", "priority": 35, "type": "input", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960136, "key": "images", "label": "Images", "placeholder": "", "priority": 36, "type": "input", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960137, "key": "addStone", "label": "Add Stone", "placeholder": "", "priority": 37, "type": "input", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960138, "key": "addDiamond", "label": "Add Diamond", "placeholder": "", "priority": 38, "type": "input", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960139, "key": "diamondAmount", "label": "Diamond Amt", "placeholder": "", "priority": 39, "type": "number", "visibility": "ReadWrite", "place": "middle"},
          {"Id": 960201, "key": "pieces", "label": "Pieces", "placeholder": "", "priority": 1, "type": "number", "visibility": "ReadOnly", "place": "summary"},
          {"Id": 960202, "key": "grossWt", "label": "Gross Wt", "placeholder": "", "priority": 2, "type": "number", "visibility": "ReadOnly", "place": "summary"},
          {"Id": 960203, "key": "stoneWt", "label": "Stone Wt", "placeholder": "", "priority": 3, "type": "number", "visibility": "ReadOnly", "place": "summary"},
          {"Id": 960204, "key": "diamondWt", "label": "Diamond Wt", "placeholder": "", "priority": 4, "type": "number", "visibility": "ReadOnly", "place": "summary"},
          {"Id": 960205, "key": "netWt", "label": "Net Wt", "placeholder": "", "priority": 5, "type": "number", "visibility": "ReadOnly", "place": "summary"},
          {"Id": 960206, "key": "fineWastageWt", "label": "Fine + Wastage", "placeholder": "", "priority": 6, "type": "number", "visibility": "ReadOnly", "place": "summary"},
          {"Id": 960207, "key": "amount", "label": "Amount", "placeholder": "", "priority": 7, "type": "number", "visibility": "ReadOnly", "place": "summary"}
        ]
      }
    ]
  }
]
''';

List<QuotationField> grnStaticFields() {
  final body = jsonDecode(grnStaticPermissionJson);
  final fields = <QuotationField>[];
  if (body is! List) return fields;
  for (final entry in body) {
    if (entry is! Map) continue;
    final modules = entry['Modules'];
    if (modules is! List) continue;
    for (final module in modules) {
      if (module is! Map) continue;
      final controls = module['PageControls'];
      if (controls is! List) continue;
      for (final raw in controls) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        final visibility = '${row['visibility'] ?? ''}'.toLowerCase();
        if (visibility == 'hidden' || visibility == 'none') continue;
        final key = '${row['key'] ?? ''}'.trim();
        if (key.isEmpty) continue;
        final priority = row['priority'];
        fields.add(
          QuotationField(
            key: key,
            label: '${row['label'] ?? key}',
            placeholder: '${row['placeholder'] ?? ''}',
            place: '${row['place'] ?? 'middle'}'.toLowerCase(),
            priority: priority is int ? priority : int.tryParse('$priority') ?? 0,
            type: '${row['type'] ?? 'text'}',
            readOnly: visibility == 'readonly' || visibility == 'read',
          ),
        );
      }
    }
  }
  fields.sort((a, b) => a.priority.compareTo(b.priority));
  return fields;
}

List<QuotationField> grnFields(String place) {
  return grnStaticFields().where((field) => field.place == place).toList();
}

/// Every column on the web GRN entries list. The web starts with a short
/// set and lets the user turn the rest on. The app shows the full set.
const grnListColumns = <(String, String)>[
  ('InvoiceNo', 'Voucher No'),
  ('PurchaseOrderNo', 'Purchase Order No'),
  ('VendorName', 'Vendor Name'),
  ('FirmName', 'Firm Name'),
  ('PurchaseType', 'Purchase Type'),
  ('PurchaseStatus', 'Purchase Status'),
  ('PurchaseDate', 'Purchase Date'),
  ('PurchaseEntryDate', 'Purchase bill Date'),
  ('TotalGrossWt', 'GrossWt'),
  ('TotalNetWt', 'NetWt'),
  ('TotalFineWithWstageWt', 'F+W Wt'),
  ('TotalNetAmount', 'Bill Amt'),
  ('TotalGSTAmount', 'Tax Amt'),
  ('TotalPurchaseAmount', 'Net Amount'),
  ('TotalPaidAmt', 'Paid Amount'),
  ('BalanceAmount', 'Balance Amount'),
  ('PaidMetal', 'Paid Metal'),
  ('BalanceMetal', 'Balance Metal'),
  ('BalanceGold', 'Balance Gold'),
  ('BalanceSilver', 'Balance Silver'),
  ('BalanceOtherMetal', 'Balance Other Metal'),
  ('TotalFineSilver', 'Total Fine Silver'),
  ('TotalFineGold', 'Total Fine Gold'),
  ('TotalFineOtherMetal', 'Total Fine Other Metal'),
  ('DebitGold', 'Debit Gold'),
  ('DebitSilver', 'Debit Silver'),
  ('DebitOtherMetal', 'Debit Other Metal'),
  ('DebitAmount', 'Debit Amount'),
  ('InwardNo', 'Inward No'),
  ('TotalWtReceive', 'Total Wt Receive'),
  ('TotalDiamondNetWt', 'Total Diamond Net Wt'),
  ('LotNumber', 'Lot Number'),
  ('TotalHallmarkAmount', 'Total Hallmark Amount'),
  ('TotalTagWeight', 'Total Tag Weight'),
  ('TotalFindingWeight', 'Total Finding Weight'),
  ('TotalLanyardWeight', 'Total Lanyard Weight'),
  ('UnlabelledSilverWeight', 'Unlabelled Silver Weight'),
  ('UnlabelledGoldWeight', 'Unlabelled Gold Weight'),
  ('UnlabelledOtherMetalWeight', 'Unlabelled Other Metal Weight'),
  ('GSTApplied', 'GST Applied'),
  ('TotalStoneWeight', 'Total Stone Weight'),
  ('TotalStoneAmount', 'Total Stone Amount'),
  ('TotalStonePieces', 'Total Stone Pieces'),
  ('TotalDiamondWeight', 'Total Diamond Weight'),
  ('TotalDiamondPieces', 'Total Diamond Pieces'),
  ('TotalDiamondAmount', 'Total Diamond Amount'),
  ('AssignedGoldWeight', 'Assigned Gold Weight'),
  ('AssignedSilverWeight', 'Assigned Silver Weight'),
  ('AssignedOtherMetalWeight', 'Assigned Other Metal Weight'),
  ('AssignedDiamondWeight', 'Assigned Diamond Weight'),
  ('CourierCharge', 'Courier Charge'),
  ('TCS', 'TCS'),
  ('AdditionTaxApplied', 'Addition Tax Applied'),
  ('PurchaseTransactionAmtType', 'Transaction Amount Type'),
  ('TotalWt', 'Total Wt'),
  ('StockKeepingUnitName', 'Stock Keeping Unit Name'),
  ('CategoryName', 'Category Name'),
  ('MetalType', 'Metal Type'),
  ('Quantity', 'Quantity'),
  ('Discount', 'Discount'),
  ('Remark', 'Remark'),
  ('VoucherNo', 'Voucher No'),
  ('GRNNo', 'GRN No'),
  ('Description', 'Description'),
  ('IsApproved', 'Is Approved'),
];

/// Columns shown on the web GRN list before a user saves their own set.
const grnDefaultVisibleKeys = <String>[
  'InvoiceNo',
  'PurchaseOrderNo',
  'VendorName',
  'TotalGrossWt',
  'TotalNetWt',
  'TotalFineWithWstageWt',
  'TotalNetAmount',
  'TotalGSTAmount',
  'TotalPurchaseAmount',
  'TotalPaidAmt',
  'BalanceAmount',
  'PaidMetal',
  'BalanceMetal',
];

List<(String, String)> grnVisibleColumns(List<({String key, String label})> saved) {
  final labels = {for (final column in grnListColumns) column.$1: column.$2};
  final chosen = saved.where((column) {
    return column.key != 'serialNumber' && column.key != 'action';
  }).toList();
  if (chosen.isEmpty) {
    return [for (final key in grnDefaultVisibleKeys) (key, labels[key] ?? key)];
  }
  return [
    for (final column in chosen)
      (column.key, column.label.isEmpty ? (labels[column.key] ?? column.key) : column.label),
  ];
}
