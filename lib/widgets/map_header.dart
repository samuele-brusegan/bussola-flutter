import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../theme/app_theme.dart';
import '../screens/line_schedule_screen.dart';
import '../screens/live_map_screen.dart';
import '../screens/lines_map_screen.dart';

class MapHeader extends StatelessWidget {
  const MapHeader({super.key, required this.lines, this.onSwitch});
  final bool lines;
  final VoidCallback? onSwitch;
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    void change() {
      if (onSwitch != null) {
        onSwitch!();
        return;
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              lines ? const LiveMapScreen() : const LinesMapScreen(),
        ),
      );
    }

    Widget tab(String text, bool selected) => Semantics(
      selected: selected,
      child: TextButton(
        onPressed: selected ? () {} : change,
        child: Text(
          text,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            decoration: selected ? TextDecoration.underline : null,
            decorationColor: Colors.white,
            decorationThickness: 2,
          ),
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: context.isDark
              ? const [Color(0xff00563b), Color(0xff006e49)]
              : const [Color(0xff006644), Color(0xff008354)],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            if (onSwitch == null)
              const BackButton(color: Colors.white)
            else
              const SizedBox(width: 8),
            tab(l.mapVehicles, !lines),
            tab(l.linesChip, lines),
            const Spacer(),
            IconButton(
              color: Colors.white,
              tooltip: l.actSchedules,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LineScheduleScreen()),
              ),
              icon: const Icon(Icons.schedule),
            ),
          ],
        ),
      ),
    );
  }
}
