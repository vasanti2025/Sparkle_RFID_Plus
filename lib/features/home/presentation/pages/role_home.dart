import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_haptics.dart';
import '../../../find/presentation/pages/find_jewellery_page.dart';
import '../../../grn/presentation/pages/grn_page.dart';
import '../../../inventory/presentation/pages/inventory_page.dart';
import '../../../invoice/presentation/pages/invoice_customer_page.dart';
import '../../../invoice/presentation/pages/sparkle_invoice_form_page.dart';
import '../../../invoice/presentation/pages/sparkle_invoice_list_page.dart';
import '../../../orders/presentation/orders_entry.dart';
import '../../../products/presentation/pages/products_page.dart';
import '../../../quotation/presentation/quotation_entry.dart';
import '../../../reports/presentation/pages/stock_report_page.dart';
import '../../../samples/presentation/pages/sample_page.dart';
import '../../../tools/presentation/workspace_flow.dart';
import '../../../transfers/presentation/pages/transfer_page.dart';

const _knownRoles = {
  'superadmin',
  'admin',
  'manager',
  'branchhead',
  'teamlead',
  'salesman',
  'salesperson',
  'cashier',
  'accountant',
  'presales',
  'presale',
};

bool get hasRoleHome {
  final role = AppSession.roleName.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  if (_knownRoles.contains(role)) return true;
  return AppSession.roleId == 1 && role.isEmpty;
}

class RoleHome extends StatefulWidget {
  const RoleHome({super.key});

  @override
  State<RoleHome> createState() => _RoleHomeState();
}

class _RoleHomeState extends State<RoleHome> {
  static const _periods = ['Today', '15 days', '30 days'];
  Map<String, dynamic>? _layout;
  String _period = 'Today';
  String _branch = '';
  String _contextLine = '';
  List<String> _branches = const [];
  var _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final layout = await _layoutForRole();
    final branches = await _branchNames();
    if (!mounted) return;
    setState(() {
      _layout = layout;
      _branches = branches;
      _loading = false;
    });
  }

  Future<Map<String, dynamic>?> _layoutForRole() async {
    final catalog = await _catalog();
    final wanted = _roleKey(AppSession.roleName);
    for (final role in catalog) {
      if (_roleKey('${role['role']}') == wanted) return role;
    }
    if (AppSession.roleId == 1) {
      for (final role in catalog) {
        if (_roleKey('${role['role']}') == 'superadmin') return role;
      }
    }
    return catalog.isEmpty ? null : null;
  }

  Future<List<Map<String, dynamic>>> _catalog() async {
    final remote = await _remoteCatalog();
    if (remote.isNotEmpty) return remote;
    final raw = await rootBundle.loadString('assets/home/role_home.json');
    return _rolesOf(jsonDecode(raw));
  }

  Future<List<Map<String, dynamic>>> _remoteCatalog() async {
    if (AppSession.clientCode.isEmpty || AppSession.userId.isEmpty) return const [];
    try {
      final body = await ApiClient().post(AppConstants.userPermissions, {
        'ClientCode': AppSession.clientCode,
        'UserId': int.tryParse(AppSession.userId) ?? AppSession.userId,
        'isMobView': true,
        'PageName': 'mob_home',
      });
      return _rolesOf(body);
    } catch (_) {
      return const [];
    }
  }

  List<Map<String, dynamic>> _rolesOf(dynamic body) {
    if (body is Map && body['Roles'] is List) {
      return [for (final row in body['Roles'] as List) if (row is Map) Map<String, dynamic>.from(row)];
    }
    if (body is Map) {
      for (final value in body.values) {
        final found = _rolesOf(value);
        if (found.isNotEmpty) return found;
      }
    }
    if (body is List) {
      for (final value in body) {
        final found = _rolesOf(value);
        if (found.isNotEmpty) return found;
      }
    }
    if (body is String && body.trim().startsWith('{')) {
      try {
        return _rolesOf(jsonDecode(body));
      } catch (_) {}
    }
    return const [];
  }

  Future<List<String>> _branchNames() async {
    if (AppSession.clientCode.isEmpty) return const [];
    try {
      final body = await ApiClient().post(AppConstants.getAllBranchMaster, {'ClientCode': AppSession.clientCode});
      final names = <String>{};
      void walk(dynamic node) {
        if (node is List) {
          for (final item in node) {
            walk(item);
          }
          return;
        }
        if (node is Map) {
          final name = '${node['BranchName'] ?? ''}'.trim();
          if (name.isNotEmpty) names.add(name);
          for (final value in node.values) {
            if (value is List || value is Map) walk(value);
          }
        }
      }

      walk(body);
      final sorted = names.toList()..sort();
      return sorted;
    } catch (_) {
      return const [];
    }
  }

  String _roleKey(String value) => value.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    final layout = _layout;
    if (layout == null) return const SizedBox.shrink();
    final role = '${layout['role'] ?? AppSession.roleName}';
    final person = AppSession.employeeName.trim().isEmpty ? 'Signed in' : AppSession.employeeName.trim();
    final mode = '${layout['branchMode'] ?? 'single'}';
    final hint = '${layout['branchHint'] ?? 'Branch'}';
    final branchChoices = mode == 'all'
        ? ['All branches', ..._branches]
        : mode == 'assigned'
            ? [hint, ..._branches]
            : [AppSession.branchName.trim().isEmpty ? hint : AppSession.branchName.trim()];
    final selected = _branch.isEmpty ? branchChoices.first : _branch;
    _contextLine = '$role · $person · $selected · $_period';
    final metrics = _maps(layout['metrics']);
    final queue = _maps(layout['queue']);
    final work = _maps(layout['work']);
    final tools = _maps(layout['tools']);
    final chips = _maps(layout['chips']);
    final banner = layout['banner'] is Map ? Map<String, dynamic>.from(layout['banner'] as Map) : null;
    final link = layout['link'] is Map ? Map<String, dynamic>.from(layout['link'] as Map) : null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        Row(
          children: [
            Expanded(child: Text('$role · $person', style: _style(15, FontWeight.w700))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: const Color(0xFFE7F6EC), borderRadius: BorderRadius.circular(20)),
              child: Text('DEMO DATA', style: _style(10, FontWeight.w800, const Color(0xFF1B7A3A))),
            ),
          ],
        ),
        Text('${layout['scope'] ?? ''}', style: _style(12, FontWeight.w500, AppColors.muted)),
        if ('${layout['note'] ?? ''}'.isNotEmpty) Text('${layout['note']}', style: _style(12, FontWeight.w500, AppColors.muted)),
        if ('${layout['context'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.fieldBorder)),
            child: Text('${layout['context']}', style: _style(13, FontWeight.w600)),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _menu('Branch', selected, branchChoices, mode == 'single' ? null : (value) => setState(() => _branch = value))),
            const SizedBox(width: 10),
            Expanded(child: _menu('Reporting period', _period, _periods, (value) => setState(() => _period = value))),
          ],
        ),
        const SizedBox(height: 8),
        Text('Illustrative demo snapshots · No live ERP connection', style: _style(11, FontWeight.w500, AppColors.muted)),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Text('${layout['title'] ?? ''}', style: _style(16, FontWeight.w800))),
            Text('Customise', style: _style(13, FontWeight.w700, AppColors.goldText)),
          ],
        ),
        _metrics(metrics),
        if (banner != null) ...[const SizedBox(height: 12), _banner(banner)],
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(child: Text('Needs attention', style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w800))),
            Text('Your work queue', style: _style(12, FontWeight.w500, AppColors.muted)),
          ],
        ),
        const SizedBox(height: 8),
        for (final item in queue) _queue(item),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(child: Text('Your daily work', style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w800))),
            Text('RFID & POS', style: _style(12, FontWeight.w500, AppColors.muted)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < work.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: _work(work[i])),
            ],
          ],
        ),
        if (link != null) ...[const SizedBox(height: 10), _link(link)],
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(child: Text('Create & move', style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w800))),
            Text('Your daily work', style: _style(12, FontWeight.w500, AppColors.muted)),
          ],
        ),
        const SizedBox(height: 8),
        _tools(tools),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < chips.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _chip(chips[i])),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Text('Storage is unavailable. Changes last for this session only.', style: _style(12, FontWeight.w500, AppColors.muted)),
      ],
    );
  }

  List<Map<String, dynamic>> _maps(Object? raw) {
    if (raw is! List) return const [];
    return [for (final row in raw) if (row is Map) Map<String, dynamic>.from(row)];
  }

  Widget _menu(String label, String value, List<String> options, ValueChanged<String>? onPick) {
    final current = options.contains(value) ? value : options.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _style(12, FontWeight.w600, AppColors.muted)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.fieldBorder)),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: current,
              items: [for (final option in options) DropdownMenuItem(value: option, child: Text(option, overflow: TextOverflow.ellipsis))],
              onChanged: onPick == null ? null : (next) { if (next != null) onPick(next); },
            ),
          ),
        ),
      ],
    );
  }

  Widget _metrics(List<Map<String, dynamic>> tiles) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.45,
      children: [
        for (final tile in tiles)
          Material(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: tile['report'] is Map ? AppHaptics.press(() => _tap(tile, '', '${tile['label']}')) : null,
            child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE6E2DA))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [Icon(_icon('${tile['icon']}'), size: 18, color: AppColors.goldText), const Spacer(), const Icon(Icons.north_east, size: 16, color: AppColors.muted)]),
                const Spacer(),
                Text('${tile['value']}', style: _style(18, FontWeight.w800)),
                Text('${tile['label']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: _style(13, FontWeight.w600)),
                Text('${tile['note'] ?? ''}', style: _style(11, FontWeight.w500, AppColors.muted)),
              ],
            ),
          ),
          ),
          ),
      ],
    );
  }

  Widget _banner(Map<String, dynamic> banner) {
    return Material(
      color: const Color(0xFFF3E6C8),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: AppHaptics.press(() => _tap(banner, '${banner['route']}', '${banner['text']}')),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(_icon('${banner['icon']}'), color: AppColors.goldText),
              const SizedBox(width: 8),
              Expanded(child: Text('${banner['text']}', style: _style(14, FontWeight.w700))),
              const Icon(Icons.chevron_right, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _queue(Map<String, dynamic> item) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: AppHaptics.press(() => _tap(item, '${item['route']}', '${item['title']}')),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${item['title']}', style: _style(14, FontWeight.w700)),
                      Text('${item['subtitle'] ?? ''}', style: _style(12, FontWeight.w500, AppColors.muted)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _work(Map<String, dynamic> item) {
    final dark = '${item['tone']}' == 'dark';
    final color = dark ? AppColors.white : AppColors.charcoal;
    return Material(
      color: dark ? AppColors.charcoal : AppColors.findSurface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: AppHaptics.press(() => _open('${item['route']}', '${item['title']}')),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_icon('${item['icon']}'), color: AppColors.goldText),
              const SizedBox(height: 16),
              Text('${item['title']}', style: _style(16, FontWeight.w800, color)),
              const SizedBox(height: 4),
              Text('${item['subtitle'] ?? ''}', style: _style(12, FontWeight.w500, color.withValues(alpha: 0.72))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _link(Map<String, dynamic> item) {
    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFE6E2DA))),
      child: InkWell(
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onTap: AppHaptics.press(() => _open('${item['route']}', '${item['title']}')),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(_icon('${item['icon']}'), color: AppColors.goldText),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${item['title']}', style: _style(15, FontWeight.w700)),
                    Text('${item['subtitle'] ?? ''}', style: _style(12, FontWeight.w500, AppColors.muted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tools(List<Map<String, dynamic>> tools) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.05,
      children: [
        for (final tool in tools)
          Material(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: AppHaptics.press(() => _open('${tool['route']}', '${tool['label']}')),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(_icon('${tool['icon']}'), color: AppColors.goldText),
                  const SizedBox(height: 8),
                  Text('${tool['label']}', textAlign: TextAlign.center, style: _style(12, FontWeight.w700)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _chip(Map<String, dynamic> chip) {
    return Material(
      color: AppColors.chipSurface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: AppHaptics.press(() => _open('${chip['route']}', '${chip['label']}')),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Text('${chip['label']}', textAlign: TextAlign.center, style: _style(12, FontWeight.w700)),
        ),
      ),
    );
  }

  void _tap(Map<String, dynamic> item, String route, String label) {
    final report = item['report'];
    if (report is Map) {
      _showReport(Map<String, dynamic>.from(report));
      return;
    }
    _open(route, label);
  }

  void _showReport(Map<String, dynamic> report) {
    final rows = _maps(report['rows']);
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
          backgroundColor: AppColors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('${report['title']}', style: _style(22, FontWeight.w800))),
                    _close(dialogContext),
                  ],
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1, color: Color(0xFFE6E2DA))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xFFF3E6C8), borderRadius: BorderRadius.circular(8)),
                  child: Text('DEMO REPORT', style: _style(10, FontWeight.w800, const Color(0xFF8A6A2F))),
                ),
                const SizedBox(height: 10),
                Text(_contextLine, style: _style(13, FontWeight.w500, AppColors.muted)),
                const SizedBox(height: 8),
                Text('${report['value']}', style: _style(40, FontWeight.w800)),
                const SizedBox(height: 6),
                Text('${report['detail'] ?? ''}', style: _style(13, FontWeight.w500, AppColors.muted)),
                const Padding(padding: EdgeInsets.only(top: 14), child: Divider(height: 1, color: Color(0xFFE6E2DA))),
                for (final row in rows)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE6E2DA)))),
                    child: Row(
                      children: [
                        Expanded(child: Text('${row['label']}', style: _style(15, FontWeight.w500))),
                        Text('${row['value']}', style: _style(16, FontWeight.w700)),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFF6F1E8), borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    'This is a current snapshot, independent of the period filter. These are illustrative demo snapshots, not live transactions.',
                    style: _style(13, FontWeight.w500, AppColors.muted),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: AppHaptics.press(() => _export(report, rows)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.charcoal,
                        side: const BorderSide(color: Color(0xFFD9D3C7)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      ),
                      child: Text('Export CSV', style: _style(14, FontWeight.w700)),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: AppHaptics.press(() => Navigator.of(dialogContext).pop()),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.charcoal,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                      ),
                      child: Text('Done', style: _style(14, FontWeight.w700, AppColors.white)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _close(BuildContext dialogContext) {
    return Material(
      color: AppColors.white,
      shape: const CircleBorder(side: BorderSide(color: Color(0xFFC4A15A), width: 1.4)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: AppHaptics.press(() => Navigator.of(dialogContext).pop()),
        child: const SizedBox(width: 36, height: 36, child: Icon(Icons.close, size: 18)),
      ),
    );
  }

  Future<void> _export(Map<String, dynamic> report, List<Map<String, dynamic>> rows) async {
    final lines = <String>['${report['title']}', _contextLine, '${report['value']}', '${report['detail'] ?? ''}', ''];
    for (final row in rows) {
      lines.add('${row['label']},${row['value']}');
    }
    await Share.share(lines.join('\n'), subject: '${report['title']}');
  }

  void _open(String route, String label) {
    final page = switch (route) {
      'orders' => ordersScreen(),
      'quotations' => quotationScreen(),
      'grn' => const GrnPage(),
      'transfers' => const TransferPage(),
      'reports' => const StockReportPage(),
      'products' => const ProductsPage(),
      'inventory' => const InventoryPage(),
      'invoice' => const SparkleInvoiceFormPage(),
      'invoiceList' => const SparkleInvoiceListPage(),
      'customers' => const InvoiceCustomerPage(),
      'sampleIn' => const SamplePage(incoming: true),
      'sampleOut' => const SamplePage(incoming: false),
      'find' => null,
      _ => null,
    };
    if (route == 'find') {
      showFindJewellery(context);
      return;
    }
    if (page == null) {
      showModulePreview(context, label);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  IconData _icon(String name) {
    return switch (name) {
      'payments' => Icons.payments_outlined,
      'wallet' => Icons.account_balance_wallet_outlined,
      'inventory' => Icons.inventory_2_outlined,
      'receipt' => Icons.receipt_long_outlined,
      'invoice' => Icons.receipt_outlined,
      'bag' => Icons.shopping_bag_outlined,
      'check' => Icons.fact_check_outlined,
      'chart' => Icons.show_chart,
      'pending' => Icons.pending_actions_outlined,
      'scan' => Icons.crop_free,
      'search' => Icons.search,
      'diamond' => Icons.diamond_outlined,
      'file' => Icons.description_outlined,
      'calc' => Icons.calculate_outlined,
      'swap' => Icons.swap_horiz,
      'person' => Icons.person_outline,
      'task' => Icons.assignment_outlined,
      'clock' => Icons.schedule,
      'calendar' => Icons.calendar_month_outlined,
      'refund' => Icons.undo,
      'close' => Icons.lock_outline,
      'ledger' => Icons.menu_book_outlined,
      'bank' => Icons.account_balance_outlined,
      _ => Icons.circle_outlined,
    };
  }
}

TextStyle _style(double size, FontWeight weight, [Color color = AppColors.charcoal]) {
  return TextStyle(fontFamily: 'Inter', fontFamilyFallback: const <String>[], fontSize: size, fontWeight: weight, color: color, height: 1.2, decoration: TextDecoration.none);
}
