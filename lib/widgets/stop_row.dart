import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../services/stops_service.dart';
import '../theme/app_theme.dart';
import 'stop_tags.dart';

class StopRow extends StatelessWidget {
  const StopRow({
    super.key,
    required this.group,
    required this.onTap,
    required this.first,
    required this.last,
    this.trailing,
  });
  final StopGroup group;
  final VoidCallback onTap;
  final bool first, last;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final g = group;
    final narrow = MediaQuery.sizeOf(context).width <= 365;
    const corner = Radius.circular(17);
    return Material(
      color: context.surface == Colors.black
          ? Colors.black
          : context.isDark
          ? const Color(0xff192622)
          : context.surface,
      shape: RoundedRectangleBorder(
        side: context.surface == Colors.black
            ? const BorderSide(color: Color(0xff454545))
            : BorderSide.none,
        borderRadius: BorderRadius.vertical(
          top: first ? corner : Radius.zero,
          bottom: last ? corner : Radius.zero,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (!first) const Divider(height: 1, indent: 65, endIndent: 14),
          InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 74),
              padding: EdgeInsets.symmetric(
                horizontal: narrow ? 10 : 14,
                vertical: 14,
              ),
              child: Row(
                children: [
                  Container(
                    width: narrow ? 34 : 38,
                    height: 38,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: g.service == 'navigation'
                          ? context.blue.withValues(alpha: .12)
                          : context.isDark
                          ? const Color(0xff193f31)
                          : const Color(0xffddf5e9),
                    ),
                    child: StopSymbol(water: g.isNavigation),
                  ),
                  SizedBox(width: narrow ? 8 : 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.name,
                          style: TextStyle(
                            color: context.ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            height: 1.25,
                            letterSpacing: -.24,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (g.lines.isEmpty || g.service == 'navigation')
                          Text(
                            "${g.service == 'navigation' ? context.l10n.vaporetti : 'Bus'} · ${g.ids.join(' · ')}",
                            style: TextStyle(
                              fontSize: 13,
                              color: context.muted,
                            ),
                          )
                        else
                          StopTags(lines: g.lines),
                      ],
                    ),
                  ),
                  ?trailing,
                  Icon(Icons.chevron_right, color: context.muted, size: 22),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
