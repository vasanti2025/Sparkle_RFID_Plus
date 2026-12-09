import 'package:flutter/material.dart';

import '../di/injection.dart';
import '../theme/app_colors.dart';
import 'reader_power.dart';

/// Power value at the right of a module. Choosing a number saves it for that module.
class ModulePowerButton extends StatefulWidget {
  const ModulePowerButton({super.key, required this.powerKey, this.respectPos = true});

  final String powerKey;
  final bool respectPos;

  @override
  State<ModulePowerButton> createState() => _ModulePowerButtonState();
}

class _ModulePowerButtonState extends State<ModulePowerButton> {
  late int _power = ReaderPower.defaults[widget.powerKey] ?? 5;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final value = await ReaderPower.read(widget.powerKey);
    if (mounted) setState(() => _power = value);
  }

  Future<void> _set(int value) async {
    setState(() => _power = value);
    await ReaderPower.write(widget.powerKey, value);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.respectPos && Injection.settings.enablePos) return const SizedBox.shrink();
    return PopupMenuButton<int>(
      tooltip: 'Power',
      initialValue: _power,
      padding: EdgeInsets.zero,
      offset: const Offset(0, 40),
      constraints: const BoxConstraints(minWidth: 72, maxHeight: 280),
      onSelected: (value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _set(value);
        });
      },
      itemBuilder: (context) => [
        for (var value = 1; value <= 30; value++)
          PopupMenuItem<int>(
            value: value,
            height: 40,
            child: Text(
              '$value',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: value == _power ? FontWeight.w700 : FontWeight.w500,
                color: AppColors.charcoal,
              ),
            ),
          ),
      ],
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.charcoal,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '$_power',
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.white,
          ),
        ),
      ),
    );
  }
}
