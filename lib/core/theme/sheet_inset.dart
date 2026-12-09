import 'package:flutter/widgets.dart';

/// Keeps the last row of a bottom sheet above the system navigation buttons.
/// The keyboard inset is left to the sheet itself.
class SheetInset extends StatelessWidget {
  const SheetInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Keep this Padding in place when the keyboard opens. Swapping it out
    // recreates the sheet and the field loses focus, so the keyboard closes.
    final nav = media.viewInsets.bottom > 0 ? 0.0 : media.viewPadding.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: nav),
      child: child,
    );
  }
}
