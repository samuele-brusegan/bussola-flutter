import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import 'app_header.dart';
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

    Widget tab(String text, bool selected, IconData icon) => Flexible(
      child: Semantics(
        selected: selected,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            backgroundColor: selected ? Colors.white : Colors.white12,
            foregroundColor: selected ? const Color(0xff006644) : Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: selected ? () {} : change,
          icon: Icon(icon, size: 18),
          label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
    return AppHeader(
      compact: true,
      title: '',
      actions: [
        Expanded(
          flex: 20,
          child: Row(
            children: [
              if (onSwitch == null) const BackButton(color: Colors.white),
              tab(l.mapVehicles, !lines, Icons.near_me_outlined),
              const SizedBox(width: 6),
              tab(l.linesChip, lines, Icons.route_outlined),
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
      ],
    );
  }
}
