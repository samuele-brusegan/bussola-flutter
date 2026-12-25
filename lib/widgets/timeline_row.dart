import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The rail follows the actual row height, including wrapped names and waits.
class TimelineRow extends StatelessWidget {
  const TimelineRow({
    super.key,
    required this.child,
    this.node = false,
    this.passed = false,
    this.highlight = false,
    this.first = false,
    this.last = false,
    this.paddingBottom = 18,
  });
  final Widget child;
  final bool passed, highlight, node, first, last;
  final double paddingBottom;

  @override
  Widget build(BuildContext context) {
    final rail = passed ? context.border : AppColors.lightGreen;
    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(left: 36, bottom: paddingBottom),
          child: child,
        ),
        Positioned(
          left: 2,
          top: 0,
          bottom: 0,
          width: 20,
          child: Column(
            children: [
              if (node) ...[
                SizedBox(
                  width: 4,
                  height: 1,
                  child: first
                      ? null
                      : ColoredBox(
                          color: passed || highlight ? context.border : rail,
                        ),
                ),
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: highlight ? context.blue : rail,
                      width: 3,
                    ),
                  ),
                ),
              ],
              if (!last)
                Expanded(
                  child: SizedBox(width: 4, child: ColoredBox(color: rail)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
