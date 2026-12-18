import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/locale/feature_strings.dart';
import '../../../../core/network/api_host.dart';
import '../../../../core/network/configure_api_sheet.dart';
import '../../../../core/rfid/module_power_button.dart';
import '../../../../core/rfid/reader_power.dart';
import '../../../../core/rfid/rfid_service.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/result.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/pages/face_capture_page.dart';
import '../../../auth/presentation/pages/login_page.dart';
import '../../../invoice/presentation/pages/sparkle_invoice_list_page.dart';
import '../../../location/background_location_consent.dart';
import '../../../location/location_sync_service.dart';
import '../../../location/presentation/location_list_page.dart';
import '../settings_backup.dart';
import '../settings_controller.dart';
import '../../../../core/theme/app_haptics.dart';
import 'privacy_policy_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final SettingsController _settings;
  _Account _account = const _Account();
  String? _wifiIp;

  @override
  void initState() {
    super.initState();
    _settings = Injection.settings;
    _settings.addListener(_sync);
    _boot();
  }

  Future<void> _boot() async {
    await _settings.load();
    final prefs = await SharedPreferences.getInstance();
    if (_settings.locationEnabled && prefs.getBool(LocationSyncService.consentKey) != true) {
      await _settings.setLocationEnabled(false);
    }
    final account = await _readAccount();
    final wifi = await _wifiAddress();
    if (!mounted) return;
    setState(() {
      _account = account;
      _wifiIp = wifi;
    });
  }

  void _sync() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _settings.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wifiDetail = _settings.localWifiMode
        ? (_wifiIp == null ? tx('localWifiNeedNetwork', AppStrings.localWifiNeedNetwork) : 'http://$_wifiIp:8080/rfid-data')
        : tx('usingInternet', 'Using the internet connection');
    return Directionality(
      textDirection: featureDirection,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Text(AppStrings.settings, style: _text(size: AppTypography.heading, weight: FontWeight.w700)),
          const SizedBox(height: 16),
          Material(
            color: AppColors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: AppColors.cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _switchRow(
                  title: AppStrings.enablePos,
                  detail: AppStrings.enablePosHint,
                  value: _settings.enablePos,
                  onChanged: _settings.setEnablePos,
                ),
                _powerRow(tx('product', 'Product'), ReaderPower.product),
                _powerRow(tx('inventory', 'Inventory'), ReaderPower.inventory),
                _powerRow(tx('search', 'Search'), ReaderPower.search),
                _powerRow(tx('quotation', 'Quotation'), ReaderPower.quotation),
                _powerRow(tx('order', 'Order'), ReaderPower.order),
                _powerRow(tx('stockTransfer', AppStrings.stockTransfer), ReaderPower.transfer),
                _switchRow(
                  title: tx('radar', AppStrings.radar),
                  detail: _settings.radarEnabled ? tx('enabled', 'Enabled') : AppStrings.radarHint,
                  value: _settings.radarEnabled,
                  onChanged: _setRadar,
                ),
                _row(
                  tx('language', 'Language'),
                  _languageLabel(_settings.language),
                  _chooseLanguage,
                ),
                _line(
                  title: tx('location', 'Location'),
                  detail: _settings.locationEnabled
                      ? tx('locationEvery15', 'Saving every 15 minutes')
                      : tx('disabled', 'Disabled'),
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LocationListPage()));
                  },
                  trailing: Switch(
                    value: _settings.locationEnabled,
                    activeThumbColor: AppColors.white,
                    activeTrackColor: AppColors.goldText,
                    onChanged: _setLocation,
                  ),
                ),
                _row(tx('account', AppStrings.account), tx('usernamePassword', 'Username and password'), _showAccount),
                _row(
                  tx('userPermission', 'User permission'),
                  tx('managePermission', 'Permissions come from the server'),
                  _showPermissions,
                ),
                _row(tx('email', 'Email'), _account.email.isEmpty ? '—' : _account.email, () {}),
                _row(tx('backup', 'Backup'), tx('dataBackup', 'Save, share, or restore local stock'), _showBackup),
                _row(tx('autoSync', 'Auto sync'), _autoSyncLabel(), _showAutoSync),
                _switchRow(
                  title: tx('notifications', 'Notifications'),
                  detail: _settings.notifications ? tx('enabled', 'Enabled') : tx('disabled', 'Disabled'),
                  value: _settings.notifications,
                  onChanged: _settings.setNotifications,
                ),
                _row(tx('branches', 'Branches'), tx('branchManagement', 'Branch list'), _showBranches),
                _row(tx('customApi', 'Custom API'), ApiHost.base, () => showConfigureApiSheet(context)),
                _row(
                  tx('sheetUrl', 'Sheet URL'),
                  _settings.sheetUrl.isEmpty ? tx('setSheetUrl', 'Set the Google Sheet URL') : _settings.sheetUrl,
                  _editSheet,
                ),
                _row(
                  tx('stockTransferUrl', 'Stock transfer URL'),
                  _settings.stockTransferUrl.isEmpty ? tx('usesAppServer', 'Uses the app server') : _settings.stockTransferUrl,
                  _editTransferUrl,
                ),
                _row(
                  tx('privacyPolicy', 'Privacy policy'),
                  tx('viewPrivacyPolicy', 'View privacy policy'),
                  () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyPage())),
                ),
                _row(
                  tx('faceData', AppStrings.faceData),
                  tx('addFaceLoginData', AppStrings.addFaceLoginData),
                  () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const FaceCapturePage(register: true)),
                  ),
                ),
                _switchRow(
                  title: AppStrings.localWifiMode,
                  detail: wifiDetail,
                  value: _settings.localWifiMode,
                  onChanged: _setWifi,
                ),
                _switchRow(
                  title: tx('reusableTags', 'Reusable tags'),
                  detail: _settings.reusableTags
                      ? tx('reusableOn', 'Single reusable tag is on')
                      : tx('reusableOff', 'Web reusable tags only'),
                  value: _settings.reusableTags,
                  onChanged: _settings.setReusableTags,
                ),
                _row(
                  tx('invoice', 'Invoice'),
                  tx('invoiceHint', 'Create and edit invoices'),
                  () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SparkleInvoiceListPage())),
                ),
                _row(tx('clearData', 'Clear data'), tx('clearLocalData', 'Sign out and clear settings'), _confirmClear, last: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _autoSyncLabel() {
    if (!_settings.autoSync) return tx('disabled', 'Disabled');
    final minutes = _settings.autoSyncMinutes;
    if (minutes >= 1440) return tx('hour24', '24 hours');
    if (minutes >= 60) return tx('hour1', '1 hour');
    return '$minutes ${tx('minutes', 'minutes')}';
  }

  String _languageLabel(String code) {
    return tx(
      code == 'hi' ? 'hindi' : code == 'ar' ? 'arabic' : 'english',
      code == 'hi' ? 'हिन्दी' : code == 'ar' ? 'العربية' : 'English',
    );
  }

  Widget _powerRow(String title, String key) {
    return _line(
      title: title,
      detail: tx('rfidPower', 'RFID power'),
      trailing: ModulePowerButton(powerKey: key, respectPos: false),
    );
  }

  Widget _row(String title, String detail, VoidCallback onTap, {bool last = false}) {
    return _line(title: title, detail: detail, onTap: onTap, last: last, trailing: const Icon(Icons.chevron_right, color: AppColors.muted));
  }

  Widget _switchRow({
    required String title,
    required String detail,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return _line(
      title: title,
      detail: detail,
      trailing: Switch(
        value: value,
        activeThumbColor: AppColors.white,
        activeTrackColor: AppColors.goldText,
        onChanged: onChanged,
      ),
    );
  }

  Widget _line({
    required String title,
    required String detail,
    Widget? trailing,
    VoidCallback? onTap,
    bool last = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: BoxDecoration(
          border: last ? null : const Border(bottom: BorderSide(color: AppColors.fieldBorder)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _text(size: AppTypography.body, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _text(size: AppTypography.label, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing],
          ],
        ),
      ),
    );
  }

  Future<void> _setLocation(bool value) async {
    if (!value) {
      await _settings.setLocationEnabled(false);
      await LocationSyncService.applySettings(false);
      return;
    }
    final allowed = await BackgroundLocationConsent.request(context);
    if (!mounted) return;
    if (!allowed) {
      await _settings.setLocationEnabled(false);
      await LocationSyncService.applySettings(false);
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      if (prefs.getBool(LocationSyncService.consentKey) == true) {
        _toast(tx('backgroundLocationDenied', 'Background location was not allowed. GPS will not be uploaded every 15 minutes.'));
      }
      return;
    }
    await _settings.setLocationEnabled(true);
    await LocationSyncService.applySettings(true);
    unawaited(LocationSyncService.syncNow());
    if (!mounted) return;
    _toast(tx('locationSyncOn', 'Location sync enabled — saving every 15 minutes'));
  }

  Future<void> _setRadar(bool value) async {
    if (!value) {
      await _settings.setRadarEnabled(false);
      return;
    }
    final supported = await RfidService.instance.radarSupported();
    if (!mounted) return;
    if (!supported) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(AppStrings.radarNotSupported)));
      return;
    }
    await _settings.setRadarEnabled(true);
  }

  Future<void> _setWifi(bool value) async {
    final messenger = ScaffoldMessenger.of(context);
    if (value) {
      final ip = await _wifiAddress();
      if (!mounted) return;
      if (ip == null) {
        messenger.showSnackBar(const SnackBar(content: Text(AppStrings.localWifiNeedNetwork)));
        return;
      }
      setState(() => _wifiIp = ip);
    }
    await _settings.setLocalWifiMode(value);
    if (!mounted || value) return;
    messenger.showSnackBar(const SnackBar(content: Text(AppStrings.onlineModeOn)));
  }

  Future<void> _chooseLanguage() async {
    var selected = _settings.language;
    final next = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => AlertDialog(
          backgroundColor: AppColors.white,
          title: Text(tx('selectLanguage', 'Select language'), style: _dialogTitle()),
          content: RadioGroup<String>(
            groupValue: selected,
            onChanged: (value) => setSheet(() => selected = value ?? selected),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final code in const ['en', 'hi', 'ar'])
                  RadioListTile<String>(
                    value: code,
                    activeColor: AppColors.goldText,
                    title: Text(_languageLabel(code)),
                  ),
              ],
            ),
          ),
          actions: _dialogActions(context, onSave: () => Navigator.pop(context, selected)),
        ),
      ),
    );
    if (next == null) return;
    await _settings.setLanguage(next);
  }

  Future<void> _editSheet() async {
    final saved = await _editText(
      title: tx('sheetUrl', 'Sheet URL'),
      hint: tx('setSheetUrl', 'Set the Google Sheet URL'),
      initial: _settings.sheetUrl,
    );
    if (saved == null) return;
    await _settings.setSheetUrl(saved);
  }

  Future<void> _editTransferUrl() async {
    final saved = await _editText(
      title: tx('stockTransferUrl', 'Stock transfer URL'),
      hint: tx('usesAppServer', 'Uses the app server'),
      initial: _settings.stockTransferUrl,
    );
    if (saved == null) return;
    await _settings.setStockTransferUrl(saved);
  }

  Future<String?> _editText({
    required String title,
    required String hint,
    required String initial,
    bool obscure = false,
    String? saveLabel,
  }) {
    return showDialog<String>(
      context: context,
      builder: (context) => _PromptDialog(
        title: title,
        hint: hint,
        initial: initial,
        obscure: obscure,
        saveLabel: saveLabel,
      ),
    );
  }

  Future<void> _showAccount() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.white,
        title: Text(tx('account', AppStrings.account), style: _dialogTitle()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${tx('username', 'Username')}: ${_account.username.isEmpty ? '—' : _account.username}'),
            const SizedBox(height: 8),
            Text('${tx('password', 'Password')}: ${_account.hasPassword ? '••••••••' : '—'}'),
            const SizedBox(height: 8),
            Text('${tx('client', 'Client')}: ${_account.client.isEmpty ? AppSession.clientCode : _account.client}'),
          ],
        ),
        actions: [
          TextButton(onPressed: AppHaptics.press(() => Navigator.pop(context)), child: Text(tx('ok', 'OK'))),
        ],
      ),
    );
  }

  Future<void> _showPermissions() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.white,
        title: Text(tx('userPermission', 'User permission'), style: _dialogTitle()),
        content: Text(tx('permissionsFromServer', 'Screen permissions are loaded from the server for this sign-in.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tx('ok', 'OK'))),
        ],
      ),
    );
  }

  Future<void> _showBranches() async {
    final names = <String>[];
    if (AppSession.clientCode.isNotEmpty) {
      final result = await Injection.quotations.loadBranches(AppSession.clientCode);
      if (result case Success(:final data)) {
        names.addAll([for (final branch in data) if (branch.name.trim().isNotEmpty) branch.name.trim()]);
      }
    }
    if (names.isEmpty && AppSession.branchName.isNotEmpty) names.add(AppSession.branchName);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.white,
        title: Text(tx('branches', 'Branches'), style: _dialogTitle()),
        content: Text(names.isEmpty ? tx('noBranches', 'No branches were found.') : names.join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tx('ok', 'OK'))),
        ],
      ),
    );
  }

  Future<void> _showBackup() async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.white,
        title: Text(tx('backup', 'Backup'), style: _dialogTitle()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tx('backupChoose', 'Save the local stock files, share them, or restore a product file.')),
            const SizedBox(height: 16),
            _backupButton(tx('saveToDevice', 'Save'), () => Navigator.pop(context, 'save')),
            const SizedBox(height: 8),
            _backupButton(tx('send', 'Share'), () => Navigator.pop(context, 'share')),
            const SizedBox(height: 8),
            _backupButton(tx('restore', 'Restore'), () => Navigator.pop(context, 'restore')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tx('cancel', 'Cancel'))),
        ],
      ),
    );
    if (!mounted || action == null) return;
    try {
      if (action == 'save') {
        final path = await saveSettingsBackup();
        if (!mounted) return;
        _toast(path.isEmpty ? tx('backupEmpty', 'No local stock file to save.') : '${tx('savedTo', 'Saved to')} $path');
      } else if (action == 'share') {
        final email = await _editText(
          title: tx('email', 'Email'),
          hint: tx('email', 'Email'),
          initial: _settings.backupEmail,
        );
        if (email == null || !mounted) return;
        await _settings.setBackupEmail(email);
        final ok = await shareSettingsBackup(email.trim());
        if (!mounted) return;
        if (!ok) _toast(tx('backupEmpty', 'No local stock file to save.'));
      } else if (action == 'restore') {
        final ok = await restoreSettingsBackup();
        if (!mounted || !ok) return;
        _toast(tx('restoreComplete', 'Restore saved. Reopen the app to use it.'));
      }
    } catch (_) {
      if (!mounted) return;
      _toast(tx('backupFailed', 'Backup could not be completed.'));
    }
  }

  Widget _backupButton(String label, VoidCallback onTap) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.charcoal,
        side: const BorderSide(color: AppColors.cardBorder),
        minimumSize: const Size.fromHeight(44),
      ),
      child: Text(label),
    );
  }

  Future<void> _showAutoSync() async {
    var enabled = _settings.autoSync;
    var minutes = _settings.autoSyncMinutes;
    const choices = [15, 30, 60, 1440];
    if (!choices.contains(minutes)) minutes = 30;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => AlertDialog(
          backgroundColor: AppColors.white,
          title: Text(tx('autoSync', 'Auto sync'), style: _dialogTitle()),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tx('autoSync', 'Auto sync')),
                value: enabled,
                activeThumbColor: AppColors.white,
                activeTrackColor: AppColors.goldText,
                onChanged: (value) => setSheet(() => enabled = value),
              ),
              if (enabled)
                DropdownButton<int>(
                  value: minutes,
                  isExpanded: true,
                  items: [
                    for (final choice in choices)
                      DropdownMenuItem(
                        value: choice,
                        child: Text(choice == 60 ? tx('hour1', '1 hour') : choice == 1440 ? tx('hour24', '24 hours') : '$choice ${tx('minutes', 'minutes')}'),
                      ),
                  ],
                  onChanged: (value) => setSheet(() => minutes = value ?? minutes),
                ),
            ],
          ),
          actions: _dialogActions(context, onSave: () => Navigator.pop(context, true)),
        ),
      ),
    );
    if (saved != true) return;
    await _settings.setAutoSync(enabled: enabled, minutes: minutes);
  }

  Future<void> _confirmClear() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.white,
        title: Text(tx('clearData', 'Clear data'), style: _dialogTitle()),
        content: Text(tx('clearDataMessage', 'This signs you out and clears settings on this device. The product list stays.')),
        actions: _dialogActions(
          context,
          saveLabel: tx('continueLabel', 'Continue'),
          onSave: () => Navigator.pop(context, true),
        ),
      ),
    );
    if (go != true || !mounted) return;
    final typed = await _editText(
      title: tx('verifyPassword', 'Verify password'),
      hint: tx('password', 'Password'),
      initial: '',
      obscure: true,
      saveLabel: tx('clearData', 'Clear data'),
    );
    if (typed == null || typed.isEmpty || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('auth_session_password') ?? prefs.getString('remembered_password') ?? '';
    if (saved.isEmpty || typed != saved) {
      _toast(tx('incorrectPassword', 'Incorrect password'));
      return;
    }
    await LocationSyncService.applySettings(false);
    await Injection.signOut();
    Injection.productSync.abandon();
    AppSession.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginPage()),
      (_) => false,
    );
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  TextStyle _dialogTitle() {
    return const TextStyle(color: AppColors.charcoal, fontWeight: FontWeight.w700);
  }

  List<Widget> _dialogActions(BuildContext dialogContext, {required VoidCallback onSave, String? saveLabel}) {
    return [
      TextButton(onPressed: AppHaptics.press(() => Navigator.pop(dialogContext)), child: Text(tx('cancel', 'Cancel'))),
      TextButton(
        onPressed: AppHaptics.press(onSave),
        child: Text(saveLabel ?? tx('save', 'Save'), style: const TextStyle(color: AppColors.goldText)),
      ),
    ];
  }
}

class _PromptDialog extends StatefulWidget {
  const _PromptDialog({
    required this.title,
    required this.hint,
    required this.initial,
    this.obscure = false,
    this.saveLabel,
  });

  final String title;
  final String hint;
  final String initial;
  final bool obscure;
  final String? saveLabel;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final TextEditingController _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.white,
      title: Text(
        widget.title,
        style: const TextStyle(color: AppColors.charcoal, fontWeight: FontWeight.w700),
      ),
      content: TextField(
        controller: _field,
        obscureText: widget.obscure,
        style: const TextStyle(color: AppColors.charcoal),
        decoration: InputDecoration(hintText: widget.hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tx('cancel', 'Cancel'))),
        TextButton(
          onPressed: () => Navigator.pop(context, _field.text),
          child: Text(
            widget.saveLabel ?? tx('save', 'Save'),
            style: const TextStyle(color: AppColors.goldText),
          ),
        ),
      ],
    );
  }
}

class _Account {
  const _Account({this.username = '', this.email = '', this.client = '', this.branch = '', this.hasPassword = false});

  final String username;
  final String email;
  final String client;
  final String branch;
  final bool hasPassword;
}

Future<_Account> _readAccount() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('auth_session_blob');
    final hasPassword = (prefs.getString('auth_session_password') ?? prefs.getString('remembered_password') ?? '').isNotEmpty;
    if (raw == null || raw.isEmpty) {
      return _Account(client: AppSession.clientCode, branch: AppSession.branchName, hasPassword: hasPassword);
    }
    final user = UserModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    return _Account(
      username: user.username,
      email: _emailOf(user.sessionJson),
      client: user.clientCode,
      branch: user.branchName,
      hasPassword: hasPassword,
    );
  } catch (_) {
    return _Account(client: AppSession.clientCode, branch: AppSession.branchName);
  }
}

String _emailOf(String sessionJson) {
  if (sessionJson.isEmpty) return '';
  try {
    final decoded = jsonDecode(sessionJson);
    final employee = decoded is Map ? decoded['Employee'] : null;
    if (employee is! Map) return '';
    for (final key in const ['Email', 'EmpEmail', 'EmailId', 'email']) {
      final text = '${employee[key] ?? ''}'.trim();
      if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
    }
  } catch (_) {}
  return '';
}

Future<String?> _wifiAddress() async {
  try {
    final interfaces = await NetworkInterface.list();
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (address.type != InternetAddressType.IPv4 || address.isLoopback) continue;
        final ip = address.address.trim();
        if (ip.isEmpty || ip == '0.0.0.0') continue;
        return ip;
      }
    }
  } catch (_) {}
  return null;
}

TextStyle _text({
  required double size,
  FontWeight weight = FontWeight.w400,
  Color color = AppColors.charcoal,
}) {
  return TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: const <String>[],
    fontSize: size,
    fontWeight: weight,
    color: color,
  );
}
