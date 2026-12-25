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
  static const busSvg =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="5" y="3" width="14" height="16" rx="3"/><path d="M5 11h14M9 3v8M7 19v2m10-2v2M8 15h1m6 0h1"/></svg>';
  static const boatSvg =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 13V7h14v6M9 7V4h6v3M3 14l9-3 9 3-3 5H6zM2 21q2-2 4 0t4 0 4 0 4 0 4 0"/></svg>';
  @override
  Widget build(BuildContext context) => SvgPicture.string(
    boat ? boatSvg : busSvg,
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
  );
}
