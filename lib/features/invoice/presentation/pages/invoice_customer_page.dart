import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/location/country_state_service.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/utils/result.dart';
import '../../../quotation/domain/entities/customer_record.dart';
import '../../invoice_lookup.dart';
import '../../invoice_models.dart';
import '../invoice_fields.dart';
import '../../../../core/theme/app_haptics.dart';

class InvoiceCustomerPage extends StatefulWidget {
  const InvoiceCustomerPage({super.key});

  @override
  State<InvoiceCustomerPage> createState() => _InvoiceCustomerPageState();
}

class _InvoiceCustomerPageState extends State<InvoiceCustomerPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _company = TextEditingController();
  final _email = TextEditingController();
  final _aadhar = TextEditingController();
  final _pan = TextEditingController();
  final _gst = TextEditingController();
  final _street = TextEditingController();
  final _area = TextEditingController();
  final _town = TextEditingController();
  final _city = TextEditingController();
  final _pincode = TextEditingController();
  final _stateInput = TextEditingController();

  static final _emailPattern = RegExp(
    r'^[a-zA-Z0-9_+&*-]+(?:\.[a-zA-Z0-9_+&*-]+)*@(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}$',
  );
  static final _panPattern = RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$');
  static final _gstPattern = RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9][A-Z][0-9]$',
  );

  List<InvoiceBranch> _branches = const [(id: 1, name: 'B1-Noida')];
  int? _branchId = 1;
  CustomerIndex _customers = CustomerIndex(const []);
  List<CustomerRecord> _matches = const [];
  List<String> _countries = const ['India'];
  List<String> _states = const [];
  String? _country = 'India';
  String? _state;
  var _statesFromList = false;
  var _loadingStates = false;
  var _saving = false;
  String? _stateError;

  @override
  void initState() {
    super.initState();
    _loadBranches();
    _loadCustomers();
    _loadCountries();
  }

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    _company.dispose();
    _email.dispose();
    _aadhar.dispose();
    _pan.dispose();
    _gst.dispose();
    _street.dispose();
    _area.dispose();
    _town.dispose();
    _city.dispose();
    _pincode.dispose();
    _stateInput.dispose();
    super.dispose();
  }

  Future<void> _loadBranches() async {
    final branches = await loadInvoiceBranches();
    if (!mounted) return;
    setState(() {
      _branches = branches;
      _branchId = preferredBranchId(branches);
    });
  }

  Future<void> _loadCustomers() async {
    final customers = await loadInvoiceCustomers();
    if (!mounted) return;
    setState(() => _customers = customers);
  }

  Future<void> _loadCountries() async {
    try {
      final countries = await CountryStateService.fetchCountries();
      if (!mounted) return;
      final next = countries.isEmpty ? const ['India'] : countries;
      final preferred = next.contains('India') ? 'India' : next.first;
      setState(() {
        _countries = next;
        _country = preferred;
      });
      await _loadStates(preferred);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _countries = const ['India'];
        _country = 'India';
      });
    }
  }

  Future<void> _loadStates(String country) async {
    setState(() {
      _loadingStates = true;
      _states = const [];
      _state = null;
      _stateError = null;
    });
    try {
      final states = await CountryStateService.fetchStates(country);
      if (!mounted) return;
      setState(() {
        _states = states;
        _statesFromList = states.isNotEmpty;
        _loadingStates = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _states = const [];
        _statesFromList = false;
        _loadingStates = false;
      });
    }
  }

  void _reset() {
    _formKey.currentState?.reset();
    _name.clear();
    _mobile.clear();
    _company.clear();
    _email.clear();
    _aadhar.clear();
    _pan.clear();
    _gst.clear();
    _street.clear();
    _area.clear();
    _town.clear();
    _city.clear();
    _pincode.clear();
    _stateInput.clear();
    setState(() {
      _matches = const [];
      _state = null;
      _stateError = null;
      _branchId = preferredBranchId(_branches);
      _country = _countries.contains('India') ? 'India' : _countries.first;
    });
    final country = _country;
    if (country != null) _loadStates(country);
  }

  String? _validateName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Customer name is required';
    if (name.length < 2 || RegExp(r'\d').hasMatch(name)) {
      return 'Enter a valid customer name';
    }
    return null;
  }

  String? _validateMobile(String? value) {
    final mobile = value?.trim() ?? '';
    if (mobile.isEmpty) return null;
    if (!RegExp(r'^\d+$').hasMatch(mobile)) {
      return 'Enter a valid mobile number';
    }
    if (_country == 'India' && mobile.length != 10) {
      return 'Enter a 10-digit mobile number';
    }
    if (_country != 'India' && (mobile.length < 6 || mobile.length > 15)) {
      return 'Enter a valid mobile number';
    }
    return null;
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return null;
    if (!email.contains('@') || !_emailPattern.hasMatch(email)) {
      return 'Enter a valid email';
    }
    return null;
  }

  String? _validateAadhar(String? value) {
    final aadhar = value?.trim() ?? '';
    if (aadhar.isEmpty) return null;
    if (!RegExp(r'^\d{12}$').hasMatch(aadhar)) {
      return 'Enter a 12-digit Aadhar number';
    }
    return null;
  }

  String? _validatePan(String? value) {
    final pan = value?.trim().toUpperCase() ?? '';
    if (pan.isEmpty) return null;
    if (!_panPattern.hasMatch(pan)) return 'Enter a valid PAN number';
    return null;
  }

  String? _validateGst(String? value) {
    final gst = value?.trim().toUpperCase() ?? '';
    if (gst.isEmpty) return null;
    if (!_gstPattern.hasMatch(gst)) return 'Enter a valid GST number';
    return null;
  }

  String? _validateStreet(String? value) {
    final street = value?.trim() ?? '';
    if (street.isEmpty) return 'Street is required';
    if (street.length < 3) return 'Enter a valid street';
    return null;
  }

  String? _validatePincode(String? value) {
    final pin = value?.trim() ?? '';
    if (pin.isEmpty) return null;
    if (_country == 'India' && !RegExp(r'^\d{6}$').hasMatch(pin)) {
      return 'Enter a 6-digit pincode';
    }
    return null;
  }

  String get _stateValue =>
      _statesFromList ? (_state?.trim() ?? '') : _stateInput.text.trim();

  Future<void> _submit() async {
    if (_saving) return;
    final formOk = _formKey.currentState?.validate() ?? false;
    final stateError = _stateValue.isEmpty ? 'Select a state' : null;
    setState(() => _stateError = stateError);
    if (!formOk || stateError != null || _country == null) return;

    final draft = InvoiceCustomer(
      name: _name.text.trim(),
      mobile: _mobile.text.trim(),
      email: _email.text.trim(),
    );
    if (!Injection.ready || AppSession.clientCode.isEmpty) {
      Navigator.pop(context, draft);
      return;
    }

    setState(() => _saving = true);
    final street = [
      _street.text.trim(),
      _area.text.trim(),
      _town.text.trim(),
      _pincode.text.trim(),
    ].where((part) => part.isNotEmpty).join(', ');
    final result = await Injection.quotations.addCustomer(
      clientCode: AppSession.clientCode,
      name: draft.name,
      mobile: draft.mobile,
      email: draft.email,
      pan: _pan.text.trim().toUpperCase(),
      gst: _gst.text.trim().toUpperCase(),
      street: street,
      city: _city.text.trim(),
      state: _stateValue,
      country: _country!.trim(),
      branchId: _branchId ?? 0,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case Success():
        Navigator.pop(context, draft);
      case Error(:final failure):
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final india = _country == 'India';
    return Scaffold(
      backgroundColor: InvoiceColors.page,
      appBar: AppBar(
        backgroundColor: InvoiceColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.white,
        title: const Text(
          'Add Customer',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: InvoiceColors.line),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          children: [
            InvoiceSection(
              icon: Icons.storefront_outlined,
              title: 'Branch',
              subtitle: 'Customer is saved under this branch',
              child: InvoiceSelect<int>(
                label: 'Branch',
                required: true,
                value: _branchId,
                options: [
                  for (final branch in _branches)
                    (value: branch.id, label: branch.name),
                ],
                onChanged: (value) => setState(() => _branchId = value),
              ),
            ),
            const SizedBox(height: 12),
            InvoiceSection(
              icon: Icons.person_outline,
              title: 'Customer Profile',
              subtitle: 'Name, contact and tax identity',
              child: Column(
                children: [
                  InvoiceBox(
                    label: 'Name',
                    required: true,
                    controller: _name,
                    hint: 'Search or enter customer name',
                    textCapitalization: TextCapitalization.words,
                    validator: _validateName,
                    onChanged: (value) {
                      setState(
                        () => _matches = value.trim().isEmpty
                            ? const []
                            : _customers.search(value, limit: 6),
                      );
                    },
                  ),
                  if (_matches.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _matchList(),
                  ],
                  const SizedBox(height: 10),
                  invoiceGrid(context, [
                    InvoiceBox(
                      label: 'Mobile',
                      controller: _mobile,
                      hint: 'Enter mobile number',
                      keyboardType: TextInputType.phone,
                      validator: _validateMobile,
                      prefix: india
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '+91',
                                  style: TextStyle(
                                    color: InvoiceColors.ink,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                Icon(
                                  Icons.arrow_drop_down,
                                  size: 18,
                                  color: InvoiceColors.muted,
                                ),
                                SizedBox(width: 8),
                                SizedBox(
                                  width: 1,
                                  height: 16,
                                  child: ColoredBox(color: InvoiceColors.line),
                                ),
                              ],
                            )
                          : null,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(india ? 10 : 15),
                      ],
                    ),
                    InvoiceBox(
                      label: 'Company Name',
                      controller: _company,
                      hint: 'Enter company name',
                      textCapitalization: TextCapitalization.words,
                    ),
                    InvoiceBox(
                      label: 'Email',
                      controller: _email,
                      hint: 'Enter email',
                      keyboardType: TextInputType.emailAddress,
                      validator: _validateEmail,
                    ),
                    InvoiceBox(
                      label: 'Aadhar Number',
                      controller: _aadhar,
                      hint: 'Enter Aadhar number',
                      keyboardType: TextInputType.number,
                      validator: _validateAadhar,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(12),
                      ],
                    ),
                    InvoiceBox(
                      label: 'PAN Number',
                      controller: _pan,
                      hint: 'Enter PAN number',
                      textCapitalization: TextCapitalization.characters,
                      validator: _validatePan,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[a-zA-Z0-9]'),
                        ),
                        LengthLimitingTextInputFormatter(10),
                        UpperCaseTextFormatter(),
                      ],
                    ),
                    InvoiceBox(
                      label: 'Tax Number',
                      controller: _gst,
                      hint: 'Enter GST number',
                      textCapitalization: TextCapitalization.characters,
                      validator: _validateGst,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[a-zA-Z0-9]'),
                        ),
                        LengthLimitingTextInputFormatter(15),
                        UpperCaseTextFormatter(),
                      ],
                    ),
                  ]),
                ],
              ),
            ),
            const SizedBox(height: 12),
            InvoiceSection(
              icon: Icons.location_on_outlined,
              title: 'Address Details',
              subtitle: 'Street, city, state and country',
              child: invoiceGrid(context, [
                InvoiceBox(
                  label: 'Street',
                  required: true,
                  controller: _street,
                  hint: 'Enter street address',
                  textCapitalization: TextCapitalization.sentences,
                  validator: _validateStreet,
                ),
                InvoiceBox(
                  label: 'Area',
                  controller: _area,
                  hint: 'Enter area',
                  textCapitalization: TextCapitalization.words,
                ),
                InvoiceBox(
                  label: 'Town',
                  controller: _town,
                  hint: 'Enter town',
                  textCapitalization: TextCapitalization.words,
                ),
                InvoiceBox(
                  label: 'City',
                  controller: _city,
                  hint: 'Enter city',
                  textCapitalization: TextCapitalization.words,
                ),
                InvoiceSelect<String>(
                  label: 'Country',
                  required: true,
                  value: _country,
                  hint: 'Country',
                  options: [
                    for (final country in _countries)
                      (value: country, label: country),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _country = value);
                    _loadStates(value);
                  },
                ),
                _stateField(),
                InvoiceBox(
                  label: 'Pincode',
                  controller: _pincode,
                  hint: 'Enter pincode',
                  keyboardType: TextInputType.number,
                  validator: _validatePincode,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(india ? 6 : 10),
                  ],
                ),
              ]),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _actions(),
    );
  }

  Widget _matchList() {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: const BorderSide(color: InvoiceColors.line),
      ),
      child: Column(
        children: [
          for (final customer in _matches)
            ListTile(
              dense: true,
              title: Text(
                customer.name,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                customer.mobile.isEmpty ? customer.email : customer.mobile,
              ),
              onTap: AppHaptics.press(() {
                _name.text = customer.name;
                if (customer.mobile.isNotEmpty) _mobile.text = customer.mobile;
                if (customer.email.isNotEmpty) _email.text = customer.email;
                setState(() => _matches = const []);
              }),
            ),
        ],
      ),
    );
  }

  Widget _stateField() {
    if (!_statesFromList) {
      return InvoiceBox(
        label: 'State',
        required: true,
        controller: _stateInput,
        hint: _loadingStates ? 'Loading states' : 'Enter state',
        textCapitalization: TextCapitalization.words,
        validator: (value) =>
            (value?.trim().isEmpty ?? true) ? 'Select a state' : null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InvoiceSelect<String>(
          label: 'State',
          required: true,
          value: _state,
          hint: _loadingStates ? 'Loading states' : 'State',
          options: [for (final state in _states) (value: state, label: state)],
          onChanged: _loadingStates
              ? null
              : (value) => setState(() {
                  _state = value;
                  _stateError = null;
                }),
        ),
        if (_stateError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _stateError!,
              style: const TextStyle(color: InvoiceColors.danger, fontSize: 11),
            ),
          ),
      ],
    );
  }

  Widget _actions() {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: AppHaptics.press(_saving ? null : _submit),
                  style: invoicePrimaryButton(),
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Submit'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: AppHaptics.press(_saving ? null : _reset),
                  style: invoiceOutlineButton(),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Reset'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: AppHaptics.press(_saving ? null : () => Navigator.pop(context)),
                  style: invoiceOutlineButton(),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
