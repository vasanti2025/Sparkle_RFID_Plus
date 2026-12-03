import 'package:flutter/widgets.dart';

/// Keeps the last row of a bottom sheet above the system navigation buttons.
/// The keyboard inset is left to the sheet itself.
class SheetInset extends StatelessWidget {
  const SheetInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.viewInsets.bottom > 0) return child;
    final nav = media.viewPadding.bottom;
    if (nav == 0) return child;
    return Padding(
      padding: EdgeInsets.only(bottom: nav),
      child: child,
    );
  }
}
