import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Original service-switch artwork from app/views/common/mapVehicles.php.
class TransitIcon extends StatelessWidget {
  const TransitIcon({
    super.key,
    this.boat = false,
    required this.color,
    this.size = 24,
  });
  final bool boat;
  final Color color;
  final double size;
  static const boatSvg =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12V6h14v6M9 6V3h6v3M2 14l10-4 10 4-3 5M2 14l3 5M2 21q2-2 5 0t5 0 5 0"/></svg>';

  @override
  Widget build(BuildContext context) {
    final tint = ColorFilter.mode(color, BlendMode.srcIn);
    return boat
        ? SvgPicture.string(
            boatSvg,
            width: size,
            height: size,
            colorFilter: tint,
          )
        : SvgPicture.asset(
            'assets/svg/transit-bus.svg',
            width: size,
            height: size,
            colorFilter: tint,
          );
  }
}
