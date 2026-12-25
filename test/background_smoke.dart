// Emulator-only target. Launch with POST_NOTIFICATIONS already granted.
import 'package:flutter/material.dart';
import 'package:workmanager/workmanager.dart';
import 'package:bussola/services/notifications_service.dart';
import 'package:timezone/timezone.dart' as tz;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Text('Bussolà test'))));
  await NotificationsService.init();
  if (!await NotificationsService.isEnabled()) {
    await NotificationsService.toggle();
  }
  await NotificationsService.addMonitoredStop('4824-4825', 'Test');
  await NotificationsService.scheduleTrip(
    [
      tz.TZDateTime.now(tz.getLocation('Europe/Rome'))
          .add(const Duration(seconds: 50)),
    ],
    false,
    'BussolaSmoke',
    'Offline departure',
    'Smoke',
  );
  await Workmanager().registerOneOffTask(
    'smoke',
    'it.brusegan.bussola.passages',
    initialDelay: const Duration(seconds: 35),
  );
  debugPrint('BussolaSmoke ready');
}
