import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../services/stops_service.dart';
import '../theme/app_theme.dart';

class StopSymbol extends StatelessWidget {
  const StopSymbol({super.key, required this.water});
  final bool water;
  @override
  Widget build(BuildContext context) {
    final tint = ColorFilter.mode(
      water
          ? context.blue
          : context.isDark
          ? const Color(0xff8cebc0)
          : const Color(0xff00633f),
      BlendMode.srcIn,
    );
    return Center(
      child: water
          ? SvgPicture.string(
              '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12V6h14v6M9 6V3h6v3M2 14l10-4 10 4-3 5M2 14l3 5M2 21q2-2 5 0t5 0 5 0"/></svg>',
              width: 24,
              height: 24,
              colorFilter: tint,
            )
          : SvgPicture.asset(
              'assets/svg/transit-bus.svg',
              width: 24,
              height: 24,
              colorFilter: tint,
            ),
    );
  }
}

class StopTags extends StatelessWidget {
  const StopTags({super.key, required this.lines});
  final List<LineAlias> lines;
  static Color tone(LineAlias line) {
    final name = line.alias.toUpperCase();
    if (name.startsWith('N')) return const Color(0xff424486);
    final tag = line.tags.firstOrNull;
    if (const ['US', 'UN', 'EN', 'ES'].contains(tag) ||
        ((tag == null || tag.isEmpty) && name.endsWith('E'))) {
      return const Color(0xff0874b5);
    }
    return const Color(0xffcc2738);
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final line in lines.take(4))
        Container(
          constraints: const BoxConstraints(minWidth: 23),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: tone(line),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            line.alias,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              height: 1.25,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      if (lines.length > 4)
        Text(
          '+${lines.length - 4}',
          style: TextStyle(
            color: context.muted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
    ],
  );
}
