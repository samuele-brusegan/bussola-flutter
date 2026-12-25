import 'package:flutter/material.dart';

import '../models/models.dart';
import '../models/line_palette.dart';
import 'transit_icon.dart';

class VehicleBadge extends StatelessWidget {
  const VehicleBadge({super.key, required this.vehicle, this.selected = false});
  final Vehicle vehicle;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final ink = lineInk(vehicle.color);
    final boat = vehicle.service == 'navigation';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: vehicle.color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Center(
          child: vehicle.shortName.isEmpty || selected
              ? TransitIcon(boat: boat, color: ink, size: selected ? 18 : 15)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        vehicle.shortName,
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                      if (boat) TransitIcon(boat: true, color: ink, size: 12),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
