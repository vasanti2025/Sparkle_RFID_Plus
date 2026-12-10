import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/app_haptics.dart';

/// Same palette as quotation, customer, and settings.
abstract final class InvoiceColors {
  static const page = AppColors.homeSurface;
  static const line = AppColors.fieldBorder;
  static const card = AppColors.cardBorder;
  static const title = AppColors.goldText;
  static const ink = AppColors.charcoal;
  static const muted = AppColors.muted;
  static const hint = Color(0xFF9A958C);
  static const primary = AppColors.charcoal;
  static const paid = AppColors.charcoal;
  static const danger = AppColors.error;
  static const soft = AppColors.chipSurface;
}

InputDecoration invoiceDecoration({
  String? hint,
  Widget? prefix,
  Widget? suffix,
  bool filledGray = false,
  bool required = false,
}) {
  const radius = 12.0;
  final idle = required ? InvoiceColors.title : const Color(0xFFB7A98F);
  final selected = required ? const Color(0xFF6E5318) : InvoiceColors.ink;
  OutlineInputBorder outline(Color color, double width) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: required
        ? const Color(0xFFFFF6E4)
        : filledGray
        ? InvoiceColors.soft
        : Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    hintStyle: const TextStyle(
      color: InvoiceColors.hint,
      fontSize: 15,
      fontWeight: FontWeight.w400,
    ),
    prefixIcon: prefix == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(left: 12, right: 8),
            child: prefix,
          ),
    prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
    suffixIcon: suffix,
    suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
    border: outline(idle, required ? 1.6 : 1.2),
    enabledBorder: outline(idle, required ? 1.6 : 1.2),
    focusedBorder: outline(selected, 2.2),
    errorBorder: outline(InvoiceColors.danger, 1.6),
    focusedErrorBorder: outline(InvoiceColors.danger, 2.2),
    errorStyle: const TextStyle(fontSize: 11, color: InvoiceColors.danger),
  );
}

Widget invoiceLabel(String text, {bool required = false}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text.rich(
      TextSpan(
        text: text,
        style: TextStyle(
          fontSize: AppTypography.label,
          fontWeight: FontWeight.w600,
          color: required ? InvoiceColors.title : InvoiceColors.muted,
        ),
        children: [
          if (required)
            const TextSpan(
              text: ' *',
              style: TextStyle(
                color: InvoiceColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

class InvoiceBox extends StatelessWidget {
  const InvoiceBox({
    super.key,
    required this.label,
    this.controller,
    this.value,
    this.hint,
    this.required = false,
    this.readOnly = false,
    this.keyboardType,
    this.inputFormatters,
    this.onTap,
    this.onChanged,
    this.onSubmitted,
    this.validator,
    this.prefix,
    this.suffix,
    this.textCapitalization = TextCapitalization.none,
  });

  final String label;
  final TextEditingController? controller;
  final String? value;
  final String? hint;
  final bool required;
  final bool readOnly;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? Function(String?)? validator;
  final Widget? prefix;
  final Widget? suffix;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    final locked = value != null || readOnly;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          invoiceLabel(label, required: required),
          if (value != null)
            GestureDetector(
              onTap: AppHaptics.press(onTap),
              behavior: HitTestBehavior.opaque,
              child: InputDecorator(
                decoration: invoiceDecoration(filledGray: true, suffix: suffix, required: required),
                child: Text(
                  value!,
                  style: const TextStyle(
                    fontSize: 15,
                    color: InvoiceColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            TextFormField(
              controller: controller,
              readOnly: readOnly,
              keyboardType: keyboardType,
              inputFormatters: inputFormatters,
              textCapitalization: textCapitalization,
              onTap: onTap,
              onChanged: onChanged,
              onFieldSubmitted: onSubmitted,
              validator: validator,
              style: const TextStyle(fontSize: 15, color: InvoiceColors.ink),
              decoration: invoiceDecoration(
                hint: hint,
                prefix: prefix,
                suffix: suffix,
                filledGray: locked,
                required: required,
              ),
            ),
        ],
      ),
    );
  }
}

class InvoiceSelect<T> extends StatelessWidget {
  const InvoiceSelect({
    super.key,
    required this.label,
    required this.options,
    required this.onChanged,
    this.value,
    this.required = false,
    this.hint,
  });

  final String label;
  final T? value;
  final List<({T value, String label})> options;
  final ValueChanged<T?>? onChanged;
  final bool required;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final selected = options.any((option) => option.value == value)
        ? value
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          invoiceLabel(label, required: required),
          DropdownButtonFormField<T>(
            key: ValueKey('$label-$selected-${options.length}'),
            initialValue: selected,
            isExpanded: true,
            hint: Text(
              hint ?? label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: InvoiceColors.hint, fontSize: 15),
            ),
            items: [
              for (final option in options)
                DropdownMenuItem(
                  value: option.value,
                  child: Text(
                    option.label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, color: InvoiceColors.ink),
                  ),
                ),
            ],
            onChanged: onChanged,
            decoration: invoiceDecoration(required: required),
          ),
        ],
      ),
    );
  }
}

class InvoiceSection extends StatelessWidget {
  const InvoiceSection({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: InvoiceColors.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 16, color: InvoiceColors.title),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: InvoiceColors.title,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: InvoiceColors.hint,
                        fontSize: 11,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

Widget invoiceGrid(
  BuildContext context,
  List<Widget> children, {
  int? columns,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final count =
      columns ??
      (width >= 980
          ? 3
          : width >= 640
          ? 2
          : 1);
  if (count <= 1) {
    return Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          children[i],
          if (i != children.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
  final rows = <Widget>[];
  for (var i = 0; i < children.length; i += count) {
    final slice = children.skip(i).take(count).toList();
    rows.add(
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var column = 0; column < count; column++) ...[
            if (column > 0) const SizedBox(width: 10),
            Expanded(
              child: column < slice.length
                  ? slice[column]
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
    if (i + count < children.length) rows.add(const SizedBox(height: 10));
  }
  return Column(children: rows);
}

ButtonStyle invoicePrimaryButton() {
  return FilledButton.styleFrom(
    backgroundColor: InvoiceColors.primary,
    foregroundColor: Colors.white,
    disabledBackgroundColor: const Color(0xFF8A8680),
    minimumSize: const Size(0, 52),
    padding: const EdgeInsets.symmetric(horizontal: 16),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
  );
}

ButtonStyle invoiceOutlineButton() {
  return OutlinedButton.styleFrom(
    foregroundColor: InvoiceColors.ink,
    minimumSize: const Size(0, 52),
    padding: const EdgeInsets.symmetric(horizontal: 16),
    side: const BorderSide(color: InvoiceColors.card),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
  );
}

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
