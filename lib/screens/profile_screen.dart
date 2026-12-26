import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/hyper_island.dart';
import '../services/app_updates.dart';
import '../services/line_colors.dart';
import 'trip_details_screen.dart';

import '../theme/app_theme.dart';
import '../l10n/l10n_ext.dart';
import '../main.dart';
import '../api/api_client.dart';
import '../services/notifications_service.dart';
import '../services/stops_service.dart';
import '../services/storage_service.dart';
import '../widgets/app_header.dart';
import '../widgets/cards.dart';
import '../widgets/trip_alert.dart';
import 'stop_picker_sheet.dart';
import 'credits_screen.dart';
import 'delay_stats_screen.dart';
import 'feedback_screen.dart';
import 'privacy_screen.dart';
import 'lines_map_screen.dart';
import 'line_schedule_screen.dart';
import 'stop_detail_screen.dart';

String windowLabel(Map w, String locale) =>
    "${(w['days'] as List).map((d) => DateFormat.E(locale).format(DateTime(2024, 1, d))).join(' ')} · ${w['from']}–${w['to']}";

class _Windows extends StatefulWidget {
  final List items;
  final bool it;
  const _Windows(this.items, this.it);
  @override
  State<_Windows> createState() => _WindowsState();
}

class _WindowsState extends State<_Windows> {
  late final items = widget.items;
  @override
  Widget build(BuildContext context) {
    final it = widget.it, l = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(it ? 'Fasce orarie' : 'Time slots'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              it
                  ? 'Le fasce sostituiscono gli orari generali per questa fermata. Conta l’orario di passaggio.'
                  : 'Slots override the default schedule for this stop. Based on passage time.',
            ),
            for (final w in items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      Wrap(
                        children: [
                          for (int d = 1; d <= 7; d++)
                            FilterChip(
                              label: Text(
                                DateFormat.E(it ? 'it' : 'en')
                                    .format(DateTime(2024, 1, d)),
                              ),
                              selected: w['days'].contains(d),
                              onSelected: (v) => setState(() {
                                final days = w['days'] as List;
                                if (v) {
                                  days.add(d);
                                  days.sort();
                                } else if (days.length > 1) {
                                  days.remove(d);
                                }
                              }),
                            ),
                        ],
                      ),
                      Wrap(
                        children: [
                          for (final k in ['from', 'to'])
                            TextButton(
                              onPressed: () async {
                                final a = w[k].split(':');
                                final t = await showTimePicker(
                                  context: context,
                                  initialTime: TimeOfDay(
                                    hour: int.parse(a[0]),
                                    minute: int.parse(a[1]),
                                  ),
                                  initialEntryMode: TimePickerEntryMode.input,
                                );
                                if (t != null && mounted) {
                                  setState(
                                    () => w[k] =
                                        '${t.hour.toString().padLeft(2, "0")}:${t.minute.toString().padLeft(2, "0")}',
                                  );
                                }
                              },
                              child: Text(
                                '${k == "from" ? (it ? "Dalle" : "From") : (it ? "Alle" : "To")} ${w[k]}',
                              ),
                            ),
                          IconButton(
                            tooltip: l.removeReminder,
                            onPressed: () => setState(() => items.remove(w)),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                      if (w['from'] == w['to']) Text(l.alertDay),
                    ],
                  ),
                ),
              ),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(it ? 'Aggiungi fascia' : 'Add slot'),
              onPressed: () => setState(
                () => items.add({
                  'from': '07:30',
                  'to': '08:00',
                  'days': [1, 2, 3, 4, 5],
                }),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, items),
          child: Text(l.saveSettings),
        ),
      ],
    );
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileState();
}

class _ProfileState extends State<ProfileScreen> {
  Map<String, dynamic> prefs = {};
  List<Map<String, dynamic>> stops = [], favorites = [];
  bool enabled = false;
  int threshold = 5;
  int alight = 1;
  String optimize = 'time', service = 'both';
  @override
  void initState() {
    super.initState();
    lifecycle;
    readVersion();
    refreshStatus();
    load();
  }

  String version = '';
  Map status = {};
  bool islandEnabled = true;
  late final lifecycle = AppLifecycleListener(onResume: refreshStatus);
  Future<void> refreshStatus() async {
    if (!HyperIsland.android) return;
    try {
      final info = await HyperIsland.channel.invokeMapMethod<String, dynamic>(
        'status',
      );
      final active = await HyperIsland.enabled();
      if (mounted) {
        setState(() {
          status = info ?? {};
          islandEnabled = active;
        });
      }
    } catch (_) {}
  }

  Future<void> readVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() => version = '${info.version} (${info.buildNumber})');
      }
    } catch (_) {}
  }

  final fields = {
    for (final key in ['lines', 'direction']) key: TextEditingController(),
  };
  @override
  void dispose() {
    lifecycle.dispose();
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    final data = await NotificationsService.preferences();
    stops = await NotificationsService.monitoredStops();
    enabled = await NotificationsService.isEnabled();
    threshold = await NotificationsService.getThreshold();
    favorites = await FavoritesService.load();
    alight = int.tryParse(await Storage.getString('alight_lead') ?? '') ?? 1;
    optimize = await Storage.getString(Storage.routeOptimize) ?? 'time';
    service = await Storage.getString('live_map_service') ?? 'both';
    if (mounted) {
      setState(() {
        if (prefs.isEmpty) {
          for (final e in fields.entries) {
            e.value.text = data[e.key];
          }
        } else {
          for (final e in fields.entries) {
            data[e.key] = e.value.text;
          }
        }
        prefs = data;
      });
    }
  }

  Future<void> save(String key, dynamic value) async {
    setState(() => prefs[key] = value);
    await Storage.setJson('alert_preferences', prefs);
    await NotificationsService.sync();
  }

  Future<void> toggle() async {
    final was = enabled;
    final active = await NotificationsService.toggle();
    if (!mounted) return;
    if (!was && !active) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.notifDenied)));
    }
    setState(() => enabled = active);
  }

  Future<void> add() async {
    final point = await showStationSelector(context, type: 'origin');
    if (!mounted || point == null) return;
    if (point.type != 'stop' || point.id == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.busOnly)));
      return;
    }
    final existing = stops.where((s) => s['id'] == point.id).firstOrNull;
    await edit(
      existing ??
          {'id': point.id, 'name': point.name, 'service': point.service},
    );
  }

  Future<void> edit(Map<String, dynamic> stop) async {
    final l = context.l10n;
    final selected = <String, Map<String, dynamic>>{};
    String key(Map route) => "${route['line']} → ${route['dest']}";
    for (final r in stop['routes'] ?? []) {
      selected[key(r)] = Map<String, dynamic>.from(r);
    }
    final options = {...selected};
    final future = ApiClient.get('/api/alert-routes', {
      'stop': '${stop['id']}',
    });
    var filter = '';
    final windows = List.of(stop['windows'] as List? ?? []);
    final it = Localizations.localeOf(context).languageCode == 'it';
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: FractionallySizedBox(
            heightFactor: .82,
            child: StatefulBuilder(
              builder: (context, redraw) => Column(
                children: [
                  SectionTitle('${stop['name']}'),
                  TextButton.icon(
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      it
                          ? 'Fasce orarie (${windows.length})'
                          : 'Time slots (${windows.length})',
                    ),
                    onPressed: () async {
                      final result = await showDialog<List>(
                        context: context,
                        builder: (_) => _Windows([
                          for (final w in windows)
                            {...w as Map, 'days': List<int>.from(w['days'])},
                        ], it),
                      );
                      if (result != null && context.mounted) {
                        redraw(() {
                          windows
                            ..clear()
                            ..addAll(result);
                        });
                      }
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: l.linesLabel,
                      ),
                      onChanged: (v) => redraw(() => filter = v.toLowerCase()),
                    ),
                  ),
                  CheckboxListTile(
                    value: selected.isEmpty,
                    title: Text(l.lmAllLines),
                    onChanged: (_) => redraw(selected.clear),
                  ),
                  Expanded(
                    child: FutureBuilder(
                      future: future,
                      builder: (_, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.data is List) {
                          for (final r in snapshot.data) {
                            if (r is Map) {
                              options[key(r)] = Map<String, dynamic>.from(r);
                            }
                          }
                        }
                        if (options.isEmpty) {
                          return Center(child: Text(l.noLinesAvailable));
                        }
                        return ListView(
                          children: [
                            for (final e in options.entries)
                              if (e.key.toLowerCase().contains(filter))
                                CheckboxListTile(
                                  value: selected.containsKey(e.key),
                                  title: Text(e.key),
                                  onChanged: (v) => redraw(() {
                                    if (v == true) {
                                      selected[e.key] = e.value;
                                    } else {
                                      selected.remove(e.key);
                                    }
                                  }),
                                ),
                          ],
                        );
                      },
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(l.cancel),
                      ),
                      FilledButton(
                        onPressed: selected.length > 50
                            ? null
                            : () => Navigator.pop(ctx, true),
                        child: Text(l.saveSettings),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || confirmed != true) return;
    final activate = stops.isEmpty && !enabled;

    await NotificationsService.saveStops([
      ...stops.where((s) => s['id'] != stop['id']),
      {...stop, 'windows': windows, 'routes': selected.values.toList()},
    ]);
    if (activate && mounted) await toggle();
    await load();
  }

  Future<void> hour(String key) async {
    final parts = prefs[key].split(':');
    final value = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
    );
    if (value != null && mounted) {
      await save(
        key,
        '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}',
      );
    }
  }

  Widget choice<T>(
    String label,
    T selected,
    Map<T, String> values,
    ValueChanged<T> change,
  ) => LayoutBuilder(
    builder: (_, c) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      trailing: SizedBox(
        width: c.maxWidth * .48,
        child: DropdownButton<T>(
          isExpanded: true,
          value: values.containsKey(selected) ? selected : null,
          items: [
            for (final e in values.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) {
            if (v != null) change(v);
          },
        ),
      ),
    ),
  );
  Widget link(String title, Widget page) {
    final l = context.l10n;
    final (icon, description) = switch (page) {
      DelayStatsScreen() => (Icons.show_chart, l.delayStatsSubtitle),
      FeedbackScreen() => (Icons.chat_bubble_outline, l.feedbackSubtitle),
      PrivacyScreen() => (Icons.privacy_tip_outlined, l.privacySubtitle),
      CreditsScreen() => (Icons.info_outline, l.creditsSubtitle),
      LinesMapScreen() => (Icons.route_outlined, l.pickMapLine),
      LineScheduleScreen() => (Icons.schedule, l.browse),
      _ => (Icons.alarm, l.reminderNote),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: context.green),
      title: Text(title),
      subtitle: Text(description),

      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => page),
      ).then((_) => load()),
    );
  }

  Widget panel(String name, List<Widget> children) {
    final l = context.l10n;
    final primary = name == l.regularAlerts;
    final (icon, description) = {
      'HyperIsland': (
        Icons.sensors,
        Localizations.localeOf(context).languageCode == 'it'
            ? 'Notifiche di viaggio su Xiaomi'
            : 'Xiaomi trip notifications',
      ),
      l.regularAlerts: (Icons.notifications_active_outlined, l.setupAlerts),
      l.duringTrip: (Icons.directions_bus_outlined, l.alightInfo),
      l.travelPrefs: (Icons.route_outlined, l.travelHelp),
      l.favStops: (Icons.star_outline, l.favHelp),
      l.appearance: (Icons.palette_outlined, l.appearanceHelp),
      l.helpData: (Icons.help_outline, l.dataHelp),
    }[name]!;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          key: PageStorageKey(name),
          tilePadding: EdgeInsets.zero,
          initiallyExpanded: primary,
          shape: const Border(),
          collapsedShape: const Border(),
          leading: CircleAvatar(
            backgroundColor: context.green.withValues(alpha: .13),
            foregroundColor: context.green,
            child: Icon(icon),
          ),
          title: Text(
            name,
            style: TextStyle(
              fontSize: primary ? 19 : 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          subtitle: Text(description),
          childrenPadding: const EdgeInsets.only(bottom: 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = BussolaApp.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    if (prefs.isEmpty) return const Center(child: CircularProgressIndicator());
    final days = List<int>.from(prefs['days']);
    final allDay = prefs['from'] == prefs['to'];
    final period = allDay ? l.alertDay : "${prefs['from']} – ${prefs['to']}";
    final summary =
        "${(days.toList()..sort()).map((d) => DateFormat.E(locale).format(DateTime(2024, 1, d))).join(' · ')}\n$period";
    final left = Column(
      children: [
        if (status['supported'] == true)
          panel('HyperIsland', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                locale == 'it'
                    ? 'Mostra viaggi e corse'
                    : 'Show journeys and trips',
              ),
              value: islandEnabled,
              onChanged: (value) async {
                await Storage.setString('island_enabled', value ? 'on' : 'off');
                if (!value) {
                  await HyperIsland.send();
                  for (final w in TripWatch.active.values.toList()) {
                    await w.stop();
                  }
                } else {
                  await HyperIsland.prepare();
                }
                await refreshStatus();
              },
            ),
            Text(
              status['allowed'] != true
                  ? (locale == 'it'
                        ? 'Notifiche non autorizzate'
                        : 'Notifications not allowed')
                  : status['channel'] != true
                  ? (locale == 'it' ? 'Canale disattivato' : 'Channel disabled')
                  : status['live'] == true
                  ? (locale == 'it'
                        ? 'Notifiche e aggiornamenti in tempo reale autorizzati'
                        : 'Notifications and live updates allowed')
                  : (locale == 'it'
                        ? 'Notifiche autorizzate · aggiornamenti in tempo reale non disponibili'
                        : 'Notifications allowed · live updates unavailable'),
            ),
            if (status['allowed'] != true)
              FilledButton(
                onPressed: () async {
                  await NotificationsService.requestNotificationPermission();
                  await refreshStatus();
                },
                child: Text(
                  locale == 'it' ? 'Consenti notifiche' : 'Allow notifications',
                ),
              ),
            if (islandEnabled &&
                status['allowed'] == true &&
                status['channel'] == true)
              OutlinedButton(
                onPressed: () async {
                  final title = locale == 'it'
                      ? '21 · Prossima: Maerne Mulino'
                      : '21 · Next: Maerne Mulino';
                  const body = 'Maerne Centro · 5 min · Demo';
                  final badge = await LineColors.badge('bus', '21');
                  await HyperIsland.send({
                    'id': 475103,
                    'line': '21',
                    'bg': badge.$1.toARGB32(),
                    'fg': badge.$2.toARGB32(),
                    'title': title,
                    'body': body,
                    'payload': HyperIsland.payload(
                      title,
                      body,
                      '21 · 5 min',
                      DateTime.now().millisecondsSinceEpoch,
                    ),
                    'criticalText': '21·5m',
                    'timeout': 30000,
                  });
                  if (context.mounted) {
                    await HyperIsland.channel.invokeMethod<bool>('previewHome');
                  }
                },
                child: Text(
                  locale == 'it'
                      ? 'Prova HyperIsland sulla Home'
                      : 'Test HyperIsland on home screen',
                ),
              ),
            TextButton(
              onPressed: () =>
                  HyperIsland.channel.invokeMethod<void>('settings'),
              child: Text(
                locale == 'it' ? 'Impostazioni Android' : 'Android settings',
              ),
            ),
          ]),
        panel(l.regularAlerts, [
          FilledButton.icon(
            onPressed: add,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: Text(l.addWatch),
          ),
          if (stops.isNotEmpty || enabled)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.watchStops),
              subtitle: Text(summary),
              value: enabled,
              onChanged: (_) => toggle(),
            ),
          if (enabled && stops.isNotEmpty)
            ValueListenableBuilder(
              valueListenable: NotificationsService.background,
              builder: (_, active, child) => Text(
                active
                    ? (kIsWeb ? l.pushActive : l.periodicActive)
                    : l.localAlerts,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (final s in stops)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_location_alt_outlined),
              title: Text(
                [
                  '${s['name']}',
                  for (final w in s['windows'] ?? []) windowLabel(w, locale),
                ].join('\n'),
              ),
              onTap: () => edit(s),
              subtitle: Text(
                (s['routes'] as List? ?? []).isEmpty
                    ? l.lmAllLines
                    : (s['routes'] as List)
                          .map((r) => "${r['line']} → ${r['dest']}")
                          .join('\n'),
              ),
              trailing: IconButton(
                tooltip: l.removeReminder,
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await NotificationsService.removeMonitoredStop('${s['id']}');
                  await load();
                },
              ),
            ),

          ExpansionTile(
            key: const ValueKey('alert-settings'),
            maintainState: true,
            tilePadding: EdgeInsets.zero,
            title: Text(l.whenAlerts),
            subtitle: Text(summary),
            children: [
              Text(
                l.stopAlertsNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),

              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: Text(l.weekly),
                    onPressed: () => save('days', [1, 2, 3, 4, 5]),
                  ),
                  ActionChip(
                    label: Text(l.everyDay),
                    onPressed: () => save('days', [1, 2, 3, 4, 5, 6, 7]),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (int day = 1; day <= 7; day++)
                    FilterChip(
                      showCheckmark: false,
                      label: Text(
                        DateFormat.E(locale).format(DateTime(2024, 1, day)),
                      ),
                      selected: days.contains(day),
                      onSelected: (on) {
                        if (on) {
                          days.add(day);
                        } else if (days.length > 1) {
                          days.remove(day);
                        }
                        save('days', days);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  for (final (name, start, end) in [
                    (l.alertMorning, '06:00', '09:00'),
                    (l.alertEvening, '13:00', '18:00'),
                    (l.alertDay, '00:00', '00:00'),
                  ])
                    ChoiceChip(
                      label: Text(name),
                      selected: start == end
                          ? allDay
                          : prefs['from'] == start && prefs['to'] == end,
                      onSelected: (_) {
                        prefs['from'] = start;
                        save('to', end);
                      },
                    ),
                ],
              ),
              Wrap(
                children: [
                  for (final key in ['from', 'to'])
                    TextButton(
                      onPressed: () => hour(key),
                      child: Text(
                        "${key == 'from' ? l.fromHour : l.toHour} ${prefs[key]}",
                      ),
                    ),
                ],
              ),
              choice<int>(l.beforeArrival, prefs['arrival'], {
                0: '—',
                5: '5 min',
                10: '10 min',
                15: '15 min',
              }, (v) => save('arrival', v)),
              choice<int>(
                l.minimumDelay,
                threshold,
                {
                  for (final n in [3, 5, 10, 15]) n: '$n min',
                },
                (v) {
                  setState(() => threshold = v);
                  NotificationsService.setThreshold(v);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.afterBus),
                value: prefs['passed'],
                onChanged: (v) => save('passed', v),
              ),
              Text(
                l.alertFilterHelp,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              for (final key in ['lines', 'direction'])
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextField(
                    key: ValueKey(key),
                    controller: fields[key],
                    decoration: InputDecoration(
                      labelText: key == 'lines' ? l.filterLines : l.destination,
                    ),
                    onChanged: (v) => prefs[key] = v,
                  ),
                ),
              TextButton(
                onPressed: () => save('lines', prefs['lines']),
                child: Text(l.saveSettings),
              ),
            ],
          ),
          link(l.travelAlerts, const RemindersScreen()),
        ]),
        panel(l.duringTrip, [
          choice<int>(l.alightAlert, alight, {1: l.oneBefore, 2: l.twoBefore}, (
            v,
          ) {
            setState(() => alight = v);
            Storage.setString('alight_lead', '$v');
          }),
        ]),
        panel(l.travelPrefs, [
          choice(
            l.optimizeFor,
            optimize,
            {
              'time': l.optTime,
              'transfers': l.optTransfers,
              'walking': l.optWalking,
            },
            (v) {
              setState(() => optimize = v);
              Storage.setString(Storage.routeOptimize, v);
            },
          ),
          choice(
            l.mapTitle,
            service,
            {
              'both': l.allServices,
              'automobilistico': 'Bus',
              'navigation': l.vaporetti,
            },
            (v) {
              setState(() => service = v);
              Storage.setString('live_map_service', v);
            },
          ),
          link(l.moreLinesMap, const LinesMapScreen()),
          link(l.moreLineSchedules, const LineScheduleScreen()),
        ]),
      ],
    );
    final right = Column(
      children: [
        panel(l.favStops, [
          for (final f in favorites)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${f['name']}'),
              onTap: () async {
                final groups = await StopsService.catalog();
                final g = groups
                    .where((g) => g.ids.contains('${f['id']}'))
                    .firstOrNull;
                if (context.mounted && g != null) {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StopDetailScreen(group: g),
                    ),
                  );
                  await load();
                }
              },
            ),
        ]),
        panel(l.appearance, [
          choice<String>(
            l.themeSetting,
            app.oled ? 'oled' : app.themeMode.name,
            {
              'system': l.languageSystem,
              'light': l.lightMode,
              'dark': l.darkMode,
              'oled': 'OLED',
            },
            (value) => app.setThemeMode(
              value == 'oled' ? ThemeMode.dark : ThemeMode.values.byName(value),
              useOled: value == 'oled',
            ),
          ),
          choice(l.moreLanguage, locale, {
            'it': 'Italiano',
            'en': 'English',
          }, app.setLocale),
        ]),
        panel(l.helpData, [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.school_outlined, color: context.green),
            title: Text(l.startTour),
            subtitle: Text(l.tourIntroBody),
            onTap: () async {
              await Storage.setString(Storage.homeTutorialSeen, 'replay');
              if (context.mounted) MainShell.of(context).select(0);
            },
          ),
          link(l.moreDelayStats, const DelayStatsScreen()),
          link(l.moreFeedback, const FeedbackScreen()),
          link(l.morePrivacy, const PrivacyScreen()),
          link(l.moreCredits, const CreditsScreen()),
          if (version.isNotEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.info_outline, color: context.green),
              title: Text(locale == 'it' ? 'Versione' : 'Version'),
              subtitle: Text(version),
              trailing: HyperIsland.android
                  ? IconButton(
                      tooltip: locale == 'it'
                          ? 'Controlla aggiornamenti'
                          : 'Check for updates',
                      icon: const Icon(Icons.system_update),
                      onPressed: () =>
                          AppUpdates.check(context, explicit: true),
                    )
                  : null,
            ),
        ]),
      ],
    );
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          AppHeader(title: l.profileTab, subtitle: l.onDevice),
          Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 1040),
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (_, c) => c.maxWidth < 760
                    ? Column(children: [left, right])
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: left),
                          const SizedBox(width: 16),
                          Expanded(child: right),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
