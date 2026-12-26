import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';

final permissionNavigator = GlobalKey<NavigatorState>();

enum PermissionPurpose { location, notifications, exact }

Future<bool> explainPermission(PermissionPurpose purpose) async {
  final context = permissionNavigator.currentState?.overlay?.context;
  if (context == null) return false;
  final l = context.l10n;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(switch (purpose) {
            PermissionPurpose.location => Icons.my_location,
            PermissionPurpose.notifications => Icons.notifications_outlined,
            PermissionPurpose.exact => Icons.alarm,
          }),
          content: Text(switch (purpose) {
            PermissionPurpose.location => l.locationWhy,
            PermissionPurpose.notifications => l.alertsWhy,
            PermissionPurpose.exact => l.exactWhy,
          }),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l.proceed),
            ),
          ],
        ),
      ) ??
      false;
}
