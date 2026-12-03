class InvoiceCustomer {
  const InvoiceCustomer({
    required this.name,
    required this.mobile,
    this.email = '',
  });

  final String name;
  final String mobile;
  final String email;
}

class SavedInvoice {
  const SavedInvoice({
    required this.number,
    required this.customer,
    required this.mobile,
    required this.branch,
    required this.dateLabel,
    required this.total,
    required this.paid,
    required this.balance,
    required this.fine,
    required this.items,
    required this.adjustInBill,
    required this.credit,
  });

  final String number;
  final String customer;
  final String mobile;
  final String branch;
  final String dateLabel;
  final double total;
  final double paid;
  final double balance;
  final double fine;
  final int items;
  final bool adjustInBill;
  final bool credit;
}

class InvoiceMemory {
  InvoiceMemory._();

  static final List<SavedInvoice> saved = [];

  static void add(SavedInvoice invoice) => saved.insert(0, invoice);
}

double readNum(String text) => double.tryParse(text.trim()) ?? 0;

String money(double value) => value.toStringAsFixed(2);

String grams(double value) => value.toStringAsFixed(3);

String formatInvoiceDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return '$day/$month/${date.year}';
}

String nextInvoiceNo(DateTime date) {
  final serial = InvoiceMemory.saved.length + 1;
  return '$serial/${date.day}/${date.month}-${date.year}';
}
