import 'package:flutter/material.dart';

/// Small battery indicator (icon coloured by level + percentage) shown next to a
/// person who is sharing their location, so the watcher can see how much charge
/// they have left.
class BatteryChip extends StatelessWidget {
  const BatteryChip(this.pct, {super.key});

  final int pct;

  @override
  Widget build(BuildContext context) {
    final color = pct <= 15
        ? const Color(0xFFEF4444)
        : pct <= 35
            ? const Color(0xFFE8A012)
            : const Color(0xFF00C853);
    final icon = pct <= 15
        ? Icons.battery_alert_rounded
        : pct <= 40
            ? Icons.battery_3_bar_rounded
            : pct <= 70
                ? Icons.battery_5_bar_rounded
                : Icons.battery_full_rounded;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 2),
        Text('$pct%',
            style: TextStyle(
                fontSize: 12, color: color, fontWeight: FontWeight.w700)),
      ],
    );
  }
}
