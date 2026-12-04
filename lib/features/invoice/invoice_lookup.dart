import '../../core/di/injection.dart';
import '../../core/session/app_session.dart';
import '../../core/utils/result.dart';
import '../quotation/domain/entities/customer_record.dart';

typedef InvoiceBranch = ({int id, String name});

Future<List<InvoiceBranch>> loadInvoiceBranches() async {
  if (Injection.ready && AppSession.clientCode.isNotEmpty) {
    final result = await Injection.quotations.loadBranches(
      AppSession.clientCode,
    );
    if (result case Success(:final data) when data.isNotEmpty) {
      return data;
    }
  }
  final name = AppSession.branchName.trim();
  return [(id: AppSession.branchId, name: name.isEmpty ? 'B1-Noida' : name)];
}

int preferredBranchId(List<InvoiceBranch> branches) {
  if (AppSession.branchId != 0) {
    for (final branch in branches) {
      if (branch.id == AppSession.branchId) return branch.id;
    }
  }
  final name = AppSession.branchName.trim().toLowerCase();
  if (name.isNotEmpty) {
    for (final branch in branches) {
      if (branch.name.trim().toLowerCase() == name) return branch.id;
    }
  }
  return branches.first.id;
}

Future<CustomerIndex> loadInvoiceCustomers() async {
  if (!Injection.ready || AppSession.clientCode.isEmpty) {
    return CustomerIndex(const []);
  }
  final result = await Injection.quotations.loadCustomers(
    AppSession.clientCode,
  );
  return switch (result) {
    Success(:final data) => data,
    Error() => CustomerIndex(const []),
  };
}
