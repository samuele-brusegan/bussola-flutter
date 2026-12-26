import 'dart:async';
import 'dart:convert';

import 'permission_prompt.dart';

import 'package:workmanager/workmanager.dart';

import '../api/api_client.dart';
import 'browser_push.dart' if (dart.library.js_interop) 'browser_push_web.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart'
    show GlobalKey, ScaffoldMessengerState, SnackBar, Text;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'passages_service.dart';
import 'actv_realtime.dart';

import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as zones;

import 'storage_service.dart';

const _job = 'it.brusegan.bussola.passages';

@pragma('vm:entry-point')
void passageDispatcher() {
  Workmanager().executeTask((task, input) async {
    await ApiClient.init();
    await NotificationsService._initialize(worker: true);
    await NotificationsService.checkDelays();
    await Storage.setString(
      'background_checked',
      DateTime.now().toIso8601String(),
    );
    return true;
  });
}

/// Delay notifications for monitored stops — port of `notifications.js`.
/// Checks realtime passages every 60s while the app runs and posts a local
/// notification when a delay ≥ threshold is observed, or when a bus that
/// was imminent disappears ("bus passato").
class NotificationsService {
  NotificationsService._();

  static const checkInterval = Duration(seconds: 60);
  static const _imminentThresholdMin = 1;
  static const _notifyCooldownMs = 1800000;

  static Timer? _timer;
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _pluginReady = false;

  /// Last notified timestamps ("stopId_line_dest" → ms epoch).
  static final Map<String, int> _lastNotified = {};

  /// Imminent state per stop ("line|dest" → minutes).
  static final Map<String, Map<String, int>> _imminentState = {};

  static final opened = ValueNotifier<String?>(null);
  static final messenger = GlobalKey<ScaffoldMessengerState>();
  static const _browserKey = 'browser_trip_alerts';
  static final _browser = <Map<String, dynamic>>[];
  static void _showBanner(String title, String body) {
    messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text('$title\n$body'),
        duration: const Duration(seconds: 15),
      ),
    );
  }

  static void _tick() {
    if (messenger.currentState == null) return;
    final zone = tz.getLocation('Europe/Rome');
    final now = tz.TZDateTime.now(zone);
    var changed = false;
    for (final item in _browser.toList()) {
      var at = tz.TZDateTime.fromMillisecondsSinceEpoch(zone, item['at']);
      if (at.isAfter(now)) continue;
      changed = true;
      if (!background.value && now.difference(at).inMinutes < 5) {
        _showBanner(item['title'], item['body']);
      }
      if (item['weekly'] == true) {
        do {
          at = tz.TZDateTime(
            zone,
            at.year,
            at.month,
            at.day + 7,
            at.hour,
            at.minute,
          );
        } while (!at.isAfter(now));
        item['at'] = at.millisecondsSinceEpoch;
      } else {
        _browser.remove(item);
      }
    }
    if (changed) unawaited(Storage.setJson(_browserKey, _browser));
  }

  static final Future<void> _ready = _initialize();
  static Future<void> init() => _ready;
  static final background = ValueNotifier(false);
  static Timer? _retry;
  static Future<void> _queue = Future.value();
  static Future<Map<String, dynamic>> preferences() async => {
    'from': '00:00',
    'to': '00:00',
    'days': [1, 2, 3, 4, 5, 6, 7],
    'passed': true,
    'arrival': 0,
    'lines': '',
    'direction': '',
    ...Map<String, dynamic>.from(
      await Storage.getJson('alert_preferences', {}),
    ),
  };
  static bool hasWindows(Map stop) =>
      (stop['windows'] as List?)?.isNotEmpty == true;
  static bool matchesPassage(
    Map stop,
    Map<String, dynamic> prefs,
    DateTime now,
    String time,
  ) {
    if (!hasWindows(stop)) return windowOpen(prefs, now);
    final minutes = passageMinutes(time);
    var eta = now.add(Duration(minutes: minutes ?? 0));
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(time);
    if (match != null) {
      var delta =
          int.parse(match[1]!) * 60 +
          int.parse(match[2]!) -
          now.hour * 60 -
          now.minute;
      if (delta < -720) delta += 1440;
      eta = now.add(Duration(minutes: delta));
    }
    return (stop['windows'] as List).any(
      (w) => windowOpen(Map<String, dynamic>.from(w), eta),
    );
  }

  static bool windowOpen(Map<String, dynamic> prefs, DateTime time) {
    final start = prefs['from'] as String, end = prefs['to'] as String;
    final clock =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final overnight = start.compareTo(end) > 0;
    final before = clock.compareTo(end) < 0;
    final after = clock.compareTo(start) >= 0;
    final day = overnight && before ? (time.weekday + 5) % 7 + 1 : time.weekday;
    return prefs['days'].contains(day) &&
        (start == end || (overnight ? before || after : before && after));
  }

  static Future<void> sync() => _queue = _queue.then((_) async {
    try {
      final enabled = await isEnabled();
      final stops = enabled ? await monitoredStops() : <Map<String, dynamic>>[];
      if (kIsWeb) {
        _retry?.cancel();
        background.value = await syncPush(
          jsonEncode({
            'stops': stops,
            'ride': _browser
                .where((a) => a['ride'] != null)
                .lastOrNull?['ride'],
            'alarms': [
              for (final a in _browser)
                if (a['ride'] == null)
                  {'at': (a['at'] as int) ~/ 1000, 'weekly': a['weekly']},
            ],
            'preferences': await preferences(),
            'threshold': await getThreshold(),
            'lang': await _lang(),
          }),
        ).timeout(const Duration(seconds: 12));
        if (background.value || !enabled) {
          stopMonitoring();
        } else {
          startMonitoring();
        }
      } else if ([
        TargetPlatform.android,
        TargetPlatform.iOS,
      ].contains(defaultTargetPlatform)) {
        if (stops.isEmpty) {
          await Workmanager().cancelByUniqueName(_job);
          background.value = false;
        } else {
          await Workmanager().registerPeriodicTask(
            _job,
            _job,
            frequency: const Duration(minutes: 15),
            existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
            constraints: Constraints(networkType: NetworkType.connected),
          );
          background.value = true;
        }
      }
    } catch (e) {
      background.value = false;
      debugPrint('Background alert sync: $e');
      if (kIsWeb) {
        _retry = Timer(const Duration(minutes: 2), sync);
      }
      if (kIsWeb && await isEnabled()) {
        startMonitoring();
      }
    }
  });
  static Future<void> _initialize({bool worker = false}) async {
    zones.initializeTimeZones();
    if (kIsWeb) {
      final items = await Storage.getJson(_browserKey, []);
      if (items is List) {
        _browser.addAll(items.whereType<Map<String, dynamic>>());
      }
      Timer.periodic(const Duration(seconds: 10), (_) => _tick());
      unawaited(sync());
      return;
    }
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        linux: LinuxInitializationSettings(defaultActionName: 'Open'),
      );
      _pluginReady =
          await _plugin.initialize(
            settings: settings,
            onDidReceiveNotificationResponse: (event) =>
                opened.value = event.payload,
          ) ??
          false;
      if (!worker && _pluginReady) {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp == true) {
          opened.value = launch?.notificationResponse?.payload;
        }
      }
    } catch (_) {
      _pluginReady = false;
    }
    if (worker) return;
    if ([
      TargetPlatform.android,
      TargetPlatform.iOS,
    ].contains(defaultTargetPlatform)) {
      try {
        await Workmanager().initialize(passageDispatcher);
      } catch (e) {
        debugPrint('Workmanager: $e');
      }
    }
    if (await isEnabled()) startMonitoring();
    await sync();
  }

  static Future<bool> requestNotificationPermission() async {
    await init();
    if (kIsWeb) return true;
    if (!_pluginReady) return false;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        if (await android.areNotificationsEnabled() == true) return true;
        if (!await explainPermission(PermissionPurpose.notifications)) {
          return false;
        }
        return await android.requestNotificationsPermission() ?? false;
      }
      if ((defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS) &&
          !await explainPermission(PermissionPurpose.notifications)) {
        return false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        return await ios.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
      final mac = _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >();
      if (mac != null) {
        return await mac.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
      return true; // Linux/Windows: no runtime permission
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isEnabled() async =>
      Storage.getBool(Storage.notificationsEnabled);

  static Future<int> getThreshold() async {
    final v = await Storage.getString(Storage.notificationDelayThreshold);
    return v == null ? 5 : int.tryParse(v) ?? 5;
  }

  static Future<void> setThreshold(int minutes) async {
    await Storage.setString(Storage.notificationDelayThreshold, '$minutes');
    await sync();
  }

  static Future<List<Map<String, dynamic>>> monitoredStops() async {
    final data = await Storage.getJson(Storage.monitoredStops, <dynamic>[]);
    if (data is! List) return [];
    return [
      for (final s in data)
        if (s is Map) Map<String, dynamic>.from(s),
    ];
  }

  static Future<void> addMonitoredStop(
    String id,
    String name, {
    String service = 'automobilistico',
  }) async {
    final stops = await monitoredStops();
    if (stops.any((s) => s['id'] == id)) return;
    stops.add({'id': id, 'name': name, 'service': service});
    await saveStops(stops);
  }

  static Future<void> saveStops(List<Map<String, dynamic>> stops) async {
    await Storage.setJson(Storage.monitoredStops, stops);
    await sync();
  }

  static Future<void> removeMonitoredStop(String id) async {
    final stops = (await monitoredStops()).where((s) => s['id'] != id).toList();
    await saveStops(stops);
  }

  static Future<bool> isStopMonitored(String id) async =>
      (await monitoredStops()).any((s) => s['id'] == id);

  /// Toggles global notifications; returns true if now enabled.
  static Future<bool> toggle() async {
    if (await isEnabled()) {
      await Storage.setBool(Storage.notificationsEnabled, false);
      stopMonitoring();
      await sync();
      return false;
    }
    if (kIsWeb) {
      try {
        if (!await explainPermission(PermissionPurpose.notifications)) {
          return false;
        }
        await requestPush();
      } catch (_) {}
    } else if (!await requestNotificationPermission()) {
      return false;
    }
    await Storage.setBool(Storage.notificationsEnabled, true);
    if (!kIsWeb) startMonitoring();
    await sync();
    return true;
  }

  static void startMonitoring() {
    if (_timer != null) return;
    checkDelays();
    _timer = Timer.periodic(checkInterval, (_) => checkDelays());
  }

  static void stopMonitoring() {
    _timer?.cancel();
    _timer = null;
  }

  static Future<String> _lang() async =>
      (await SharedPreferences.getInstance()).getString('app_locale') ?? 'it';

  static Future<void> _notify(
    String title,
    String body,
    String tag,
    String stopId,
  ) async {
    if (kIsWeb) {
      _showBanner(title, body);
      return;
    }
    if (!_pluginReady) return;
    try {
      await _plugin.show(
        id: tag.hashCode,
        payload: 'stop/$stopId',
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'delays',
            _channelName,
            channelDescription: _channelDesc,
            importance: Importance.defaultImportance,
          ),
          iOS: DarwinNotificationDetails(),
          macOS: DarwinNotificationDetails(),
          linux: LinuxNotificationDetails(),
        ),
      );
    } catch (_) {}
  }

  static Future<List<PendingNotificationRequest>> reminders() async {
    await init();
    if (kIsWeb) {
      return [
        for (final (i, item) in _browser.indexed)
          PendingNotificationRequest(
            i,
            item['title'],
            item['body'],
            item['payload'],
          ),
      ];
    }
    if (!_pluginReady) throw UnsupportedError('notifications');
    return (await _plugin.pendingNotificationRequests())
        .where((p) => p.payload?.startsWith('trip/') == true)
        .toList();
  }

  static Future<void> clearAlerts() async {
    await init();
    await Storage.setBool(Storage.notificationsEnabled, false);
    stopMonitoring();
    _lastNotified.clear();
    _imminentState.clear();
    _browser.clear();
    if (kIsWeb) {
      await _queue;
      _retry?.cancel();
      try {
        await clearPush().timeout(const Duration(seconds: 12));
      } catch (e) {
        debugPrint('Unsubscribe: $e');
      }
    } else {
      await sync();
      if (_pluginReady) {
        await _plugin.cancelAll();
      }
    }
    background.value = false;
  }

  static Future<void> removeReminder(String payload) async {
    if (kIsWeb) {
      _browser.removeWhere((e) => e['payload'] == payload);
      await Storage.setJson(_browserKey, _browser);
      await sync();
      return;
    }
    for (final p in await reminders()) {
      if (p.payload == payload) await _plugin.cancel(id: p.id);
    }
  }

  static Future<bool> allowExact() async {
    await init();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return (await android?.canScheduleExactNotifications() ?? false) ||
        (android != null &&
            await explainPermission(PermissionPurpose.exact) &&
            (await android.requestExactAlarmsPermission() ?? false));
  }

  static Future<void> scheduleTrip(
    List<tz.TZDateTime> times,
    bool weekly,
    String title,
    String body,
    String summary, {
    Map<String, dynamic>? ride,
  }) async {
    if (times.isEmpty || !await requestNotificationPermission()) {
      throw StateError('permission');
    }
    final pending = await reminders();
    final payload = 'trip/$summary';
    if (pending.any((p) => p.payload == payload)) return;
    if (kIsWeb) {
      try {
        if (await explainPermission(PermissionPurpose.notifications)) {
          await requestPush();
        }
      } catch (_) {}
      if (ride != null) _browser.removeWhere((i) => i['ride'] != null);
      for (final at in times) {
        _browser.add({
          'at': at.millisecondsSinceEpoch,
          'title': title,
          'body': body,
          'payload': payload,
          'weekly': weekly,
          'ride': ?ride,
        });
      }
      await Storage.setJson(_browserKey, _browser);
      await sync();
      return;
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final exact = await android?.canScheduleExactNotifications() ?? false;
    final used = pending.map((p) => p.id).toSet();
    final added = <int>[];
    try {
      for (final time in times) {
        var id = 0x50000000;
        while (used.contains(id)) {
          id++;
        }
        used.add(id);
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          payload: payload,
          scheduledDate: time,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'journeys',
              'Bussolà',
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(),
            macOS: DarwinNotificationDetails(),
          ),
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: weekly
              ? DateTimeComponents.dayOfWeekAndTime
              : null,
        );
        added.add(id);
      }
    } catch (_) {
      for (final id in added) {
        await _plugin.cancel(id: id);
      }
      rethrow;
    }
  }

  static const String _channelName = 'Ritardi ACTV';
  static const String _channelDesc = 'Avvisi ritardi sulle fermate monitorate';

  /// `time` → minutes ("departure"→0, "5'"→5).
  static int? passageMinutes(String? timeStr) {
    if (timeStr == 'departure') return 0;
    final m = RegExp(r"^\s*(\d+)\s*'\s*$").firstMatch(timeStr ?? '');
    return m == null ? null : int.parse(m.group(1)!);
  }

  /// Detects buses that were imminent and just departed.
  /// Returns (departed, newState) — pure function for testability.
  static (List<({String line, String dest})>, Map<String, int>)
  detectDepartures(
    Map<String, int>? prevState,
    List<Map<String, dynamic>> passages,
  ) {
    final current = <String, int>{};
    for (final p in passages) {
      if (p['real'] != true) continue;
      final min = passageMinutes('${p['time'] ?? ''}');
      if (min == null) continue;
      final line = '${p['line'] ?? ''}'.split('_').first;
      final dest = '${p['destination'] ?? ''}'.trim();
      final key = '$line|$dest';
      if (!current.containsKey(key) || min < current[key]!) {
        current[key] = min;
      }
    }
    final departed = <({String line, String dest})>[];
    for (final e in (prevState ?? {}).entries) {
      if (e.value > _imminentThresholdMin) continue;
      final now = current[e.key];
      if (now == null) {
        final parts = e.key.split('|');
        departed.add((
          line: parts.first,
          dest: parts.length > 1 ? parts[1] : '',
        ));
      }
    }
    return (departed, current);
  }

  static bool _checking = false;
  static Future<void> checkDelays() async {
    if (_checking) return;
    _checking = true;
    try {
      await _check();
    } finally {
      _checking = false;
    }
  }

  static Future<void> _check() async {
    await (await SharedPreferences.getInstance()).reload();
    if (!await isEnabled()) return;
    final stops = await monitoredStops();
    if (stops.isEmpty) return;
    final threshold = await getThreshold();
    final prefs = await preferences();
    final now = tz.TZDateTime.now(tz.getLocation('Europe/Rome'));
    if (!windowOpen(prefs, now) && !stops.any(hasWindows)) {
      _imminentState.clear();
      return;
    }
    _lastNotified.addAll(
      Map<String, int>.from(await Storage.getJson('delay_cooldown', {})),
    );
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    _lastNotified.removeWhere((_, time) => nowMs - time > _notifyCooldownMs);
    Map? water;
    if (stops.any((s) => s['service'] == 'navigation')) {
      try {
        water = await ApiClient.get('/api/navigation/alerts') as Map;
      } catch (_) {}
    }
    for (final stop in stops) {
      final stopId = '${stop['id']}';
      if (!hasWindows(stop) && !windowOpen(prefs, now)) {
        _imminentState.remove(stopId);
        continue;
      }
      final routes = stop['routes'] as List?;
      final boat = stop['service'] == 'navigation';
      if (boat && water?['available'] != true) continue;
      final List<Map<String, dynamic>>? feed = boat
          ? [
              for (final id in stopId.split('-'))
                for (final p in water!['passages'][id] ?? [])
                  Map<String, dynamic>.from(p),
            ]
          : await ActvRealtime.passages(stopId);
      final passages = feed?.where((p) {
        if (!matchesPassage(stop, prefs, now, "${p['time']}")) return false;
        final line = '${p['line']}'.split('_').first.toLowerCase();
        final dest = '${p['destination']}'.trim().toLowerCase();
        if (routes != null && routes.isNotEmpty) {
          return routes.any(
            (r) =>
                '${r['line']}'.toLowerCase() == line &&
                '${r['dest']}'.trim().toLowerCase() == dest,
          );
        }
        final lines = '${prefs['lines']}'
            .toLowerCase()
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty);
        return (lines.isEmpty || lines.contains(line)) &&
            dest.contains('${prefs['direction']}'.toLowerCase());
      }).toList();
      if (passages == null || passages.isEmpty) {
        _imminentState.remove(stopId);
        continue;
      }
      final scheduled = boat
          ? <Passage>[]
          : await PassagesService.fetchScheduled(stopId);
      await (await SharedPreferences.getInstance()).reload();
      if (!await isStopMonitored(stopId) || !await isEnabled()) continue;
      final merged = PassagesService.mergePassages(
        passages.map(Passage.fromJson).toList(),
        scheduled,
        stopId,
      );
      for (final passage in merged) {
        final p = passage.raw;
        final eta = passageMinutes(passage.time);
        final lead = prefs['arrival'] as int;
        final arrivalKey =
            'arrival_$stopId/${passage.line}/${passage.destination}/${passage.tripId ?? ''}';
        if (lead > 0 &&
            passage.real &&
            eta != null &&
            eta > 0 &&
            eta <= lead &&
            !_lastNotified.containsKey(arrivalKey)) {
          await _notify(
            '${passage.line} → ${passage.destination}',
            "${stop['name']} · $eta min",
            arrivalKey,
            stopId,
          );
          _lastNotified[arrivalKey] = nowMs;
        }
        final delayMin = boat
            ? int.tryParse('${p['delay']}')
            : passage.delayMinutes;
        if (delayMin == null || delayMin < threshold) continue;
        final key =
            '${stopId}_${p['line']}_${p['destination']}_${passage.tripId ?? passage.scheduledTime}';
        final last = _lastNotified[key];
        if (last != null && nowMs - last <= _notifyCooldownMs) continue;
        final lineName = '${p['line'] ?? ''}'.split('_').first;
        final en = await _lang() == 'en';
        await _notify(
          en ? 'Line $lineName delay' : 'Ritardo Linea $lineName',
          en
              ? '$lineName to ${p['destination']} - $delayMin min late (stop ${stop['name']})'
              : '$lineName verso ${p['destination']} - ritardo $delayMin min (fermata ${stop['name']})',
          key,
          stopId,
        );
        _lastNotified[key] = nowMs;
      }

      final hadState = _imminentState.containsKey(stopId);
      final (departed, state) = detectDepartures(
        _imminentState[stopId],
        passages,
      );
      _imminentState[stopId] = state;
      await Storage.setJson('delay_cooldown', _lastNotified);
      if (hadState && prefs['passed'] == true) {
        for (final d in departed) {
          final en = await _lang() == 'en';
          await _notify(
            en ? 'No longer listed' : 'Passaggio non più visibile',
            en
                ? 'Bus ${d.line} to ${d.dest} is no longer listed at ${stop['name']}'
                : 'Il bus ${d.line} verso ${d.dest} non compare più a ${stop['name']}',
            'passed_${stopId}_${d.line}_${d.dest}',
            stopId,
          );
        }
      }
    }
  }
}
