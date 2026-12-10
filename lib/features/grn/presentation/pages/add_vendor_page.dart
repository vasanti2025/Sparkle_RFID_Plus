import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/locale/feature_strings.dart';
import '../../../../core/locale/oq_text.dart';
import '../../../../core/location/country_state_service.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/grn_api.dart';
import '../../../../core/theme/app_haptics.dart';

/// Vendor form for GRN only. Same layout as customer add, plus the vendor
/// fields used on the web.
class AddVendorPage extends StatefulWidget {
  const AddVendorPage({super.key, this.branchId = 0, this.branchName = ''});

  final int branchId;
  final String branchName;

  @override
  State<AddVendorPage> createState() => _AddVendorPageState();
}

class _AddVendorPageState extends State<AddVendorPage> {
  final _formKey = GlobalKey<FormState>();
  final _api = GrnApi();
  final _name = TextEditingController();
  final _firm = TextEditingController();
  final _mobile = TextEditingController();
  final _email = TextEditingController();
  final _pan = TextEditingController();
  final _gst = TextEditingController();
  final _aadhar = TextEditingController();
  final _street = TextEditingController();
  final _city = TextEditingController();
  final _pincode = TextEditingController();

  static final _emailPattern = RegExp(
    r'^[a-zA-Z0-9_+&*-]+(?:\.[a-zA-Z0-9_+&*-]+)*@(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}$',
  );
  static final _panPattern = RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$');
  static final _gstPattern = RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9][A-Z][0-9]$',
  );

  static const _types = ['Trader', 'Gold Smith', 'Other Vendor'];

  List<String> _countries = const [];
  List<String> _states = const [];
  String? _country;
  String? _state;
  String _type = _types.first;
  var _loadingCountries = true;
  var _loadingStates = false;
  var _saving = false;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    _loadCountries();
  }

  @override
  void dispose() {
    _name.dispose();
    _firm.dispose();
    _mobile.dispose();
    _email.dispose();
    _pan.dispose();
    _gst.dispose();
    _aadhar.dispose();
    _street.dispose();
    _city.dispose();
    _pincode.dispose();
    super.dispose();
  }

  Future<void> _loadCountries() async {
    try {
      final countries = await CountryStateService.fetchCountries();
      if (!mounted) return;
      final preferred = countries.contains('India') ? 'India' : (countries.isEmpty ? null : countries.first);
      setState(() {
        _countries = countries;
        _country = preferred;
        _loadingCountries = false;
        _locationError = countries.isEmpty ? 'Countries could not be loaded' : null;
      });
      if (preferred != null) await _loadStates(preferred);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingCountries = false;
        _locationError = 'Countries could not be loaded';
      });
    }
  }

  Future<void> _loadStates(String country) async {
    setState(() {
      _loadingStates = true;
      _states = const [];
      _state = null;
    });
    try {
      final states = await CountryStateService.fetchStates(country);
      if (!mounted) return;
      setState(() {
        _states = states;
        _loadingStates = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingStates = false);
    }
  }

  String? _required(String? value, String message) {
    if ((value ?? '').trim().isEmpty) return tr(message);
    return null;
  }

  String? _validateMobile(String? value) {
    final mobile = value?.trim() ?? '';
    if (mobile.isEmpty) return tr('Mobile number is required');
    if (!RegExp(r'^\d+$').hasMatch(mobile)) return tr('Enter a valid mobile number');
    if (_country == 'India' && mobile.length != 10) return tr('Enter a valid mobile number');
    return null;
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return null;
    if (!_emailPattern.hasMatch(email)) return tr('Enter a valid email');
    return null;
  }

  String? _validatePan(String? value) {
    final pan = (value ?? '').trim().toUpperCase();
    if (pan.isEmpty) return null;
    if (!_panPattern.hasMatch(pan)) return tr('Enter a valid PAN');
    return null;
  }

  String? _validateGst(String? value) {
    final gst = (value ?? '').trim().toUpperCase();
    if (gst.isEmpty) return null;
    if (!_gstPattern.hasMatch(gst)) return tr('Enter a valid GST number');
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final valid = _formKey.currentState?.validate() ?? false;
    if (_country == null || _country!.isEmpty) {
      setState(() => _locationError = tr('Select a country'));
      return;
    }
    if (!valid) return;
    final clientCode = AppSession.clientCode;
    if (clientCode.isEmpty) {
      _message(tr('Sign in again to add a customer'));
      return;
    }
    setState(() => _saving = true);
    try {
      final vendor = await _api.addVendor(
        clientCode: clientCode,
        name: _name.text.trim(),
        firm: _firm.text.trim(),
        type: _type,
        mobile: _mobile.text.trim(),
        email: _email.text.trim(),
        pan: _pan.text.trim().toUpperCase(),
        gst: _gst.text.trim().toUpperCase(),
        aadhar: _aadhar.text.trim(),
        street: _street.text.trim(),
        city: _city.text.trim(),
        state: _state?.trim() ?? '',
        country: _country!.trim(),
        pincode: _pincode.text.trim(),
        branchId: widget.branchId > 0 ? widget.branchId : AppSession.branchId,
        branchName: widget.branchName.trim().isNotEmpty ? widget.branchName.trim() : AppSession.branchName,
      );
      if (!mounted) return;
      Navigator.pop(context, vendor);
    } on ServerException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _message(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _message(tr('Vendor could not be saved'));
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return OrderQuotationScope(
      child: Scaffold(
        backgroundColor: AppColors.homeSurface,
        appBar: AppBar(
          backgroundColor: AppColors.charcoal,
          foregroundColor: Colors.white,
          title: Text(tx('addVendor', AppStrings.addVendor)),
          actions: const [LanguageButton(light: true)],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _field(controller: _name, hint: tr('Vendor Name'), validator: (value) => _required(value, 'Vendor name is required'), textCapitalization: TextCapitalization.words),
              _field(controller: _firm, hint: tr('Firm Name'), textCapitalization: TextCapitalization.words),
              _typeBox(),
              _field(
                controller: _mobile,
                hint: tr('Mobile Number'),
                validator: _validateMobile,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(_country == 'India' ? 10 : 15),
                ],
              ),
              _field(controller: _email, hint: tr('Email'), validator: _validateEmail, keyboardType: TextInputType.emailAddress),
              _field(controller: _pan, hint: tr('PAN'), validator: _validatePan, textCapitalization: TextCapitalization.characters),
              _field(controller: _gst, hint: tr('GST'), validator: _validateGst, textCapitalization: TextCapitalization.characters),
              _field(
                controller: _aadhar,
                hint: tr('Aadhar'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
              ),
              _field(controller: _street, hint: tr('Street'), textCapitalization: TextCapitalization.sentences),
              _field(controller: _city, hint: tr('City'), validator: (value) => _required(value, 'City is required'), textCapitalization: TextCapitalization.words),
              _countryBox(),
              _stateBox(),
              _field(
                controller: _pincode,
                hint: tr('Pincode'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              ),
              if (_locationError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_locationError!, style: const TextStyle(color: Color(0xFF964A32))),
                ),
              FilledButton(
                onPressed: AppHaptics.press(_saving ? null : _save),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.charcoal,
                  foregroundColor: AppColors.goldText,
                  minimumSize: const Size.fromHeight(48),
                ),
                child: Text(_saving ? tr('Saving') : tr('Save')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typeBox() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey(_type),
        initialValue: _type,
        isExpanded: true,
        items: [for (final type in _types) DropdownMenuItem(value: type, child: Text(tr(type)))],
        onChanged: (value) {
          if (value == null) return;
          setState(() => _type = value);
        },
        decoration: _decoration(tr('Vendor Type')),
      ),
    );
  }

  Widget _countryBox() {
    final selected = _countries.contains(_country) ? _country : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey('country-$selected-${_countries.length}'),
        initialValue: selected,
        isExpanded: true,
        hint: Text(_loadingCountries ? tr('Loading') : tr('Country')),
        items: [for (final country in _countries) DropdownMenuItem(value: country, child: Text(country))],
        onChanged: _loadingCountries
            ? null
            : (value) {
                if (value == null) return;
                setState(() {
                  _country = value;
                  _locationError = null;
                });
                _loadStates(value);
              },
        decoration: _decoration(tr('Country')),
      ),
    );
  }

  Widget _stateBox() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey('state-${_state ?? ''}-${_states.length}'),
        initialValue: _states.contains(_state) ? _state : null,
        isExpanded: true,
        hint: Text(_loadingStates ? tr('Loading') : tr('Select state')),
        items: [for (final state in _states) DropdownMenuItem(value: state, child: Text(state))],
        onChanged: _loadingStates ? null : (value) => setState(() => _state = value),
        decoration: _decoration(tr('Select state')),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        validator: validator,
        keyboardType: keyboardType,
        textCapitalization: textCapitalization,
        inputFormatters: inputFormatters,
        style: const TextStyle(color: AppColors.charcoal, fontSize: 15),
        decoration: _decoration(hint),
      ),
    );
  }

  InputDecoration _decoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF9A958C)),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.fieldBorder)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.fieldBorder)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.goldText)),
    );
  }
}
