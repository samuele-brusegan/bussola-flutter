import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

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
    load();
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
    if (mounted) setState(() => prefs = data);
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
    if (!enabled) await toggle();
    if (!enabled || !mounted) return;
    await NotificationsService.saveStops([
      ...stops.where((s) => s['id'] != stop['id']),
      {...stop, 'routes': selected.values.toList()},
    ]);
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
  Widget link(String title, Widget page) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => page),
    ).then((_) => load()),
  );
  Widget panel(String name, List<Widget> children) => AppCard(
    margin: const EdgeInsets.only(bottom: 16),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [SectionTitle(name), ...children],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = BussolaApp.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    if (prefs.isEmpty) return const Center(child: CircularProgressIndicator());
    final days = List<int>.from(prefs['days']);
    final left = Column(
      children: [
        panel(l.regularAlerts, [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.watchStops),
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
              title: Text('${s['name']}'),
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
          OutlinedButton(onPressed: add, child: Text(l.addWatch)),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(l.whenAlerts),
            children: [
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
              Wrap(
                spacing: 4,
                children: [
                  for (int day = 1; day <= 7; day++)
                    FilterChip(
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
              for (final key in ['lines', 'direction'])
                TextFormField(
                  initialValue: prefs[key],
                  decoration: InputDecoration(
                    labelText: key == 'lines' ? l.filterLines : l.destination,
                  ),
                  onChanged: (v) => prefs[key] = v,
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
          Text(l.alightInfo, style: Theme.of(context).textTheme.bodySmall),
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
          choice(l.themeSetting, app.themeMode, {
            ThemeMode.system: l.languageSystem,
            ThemeMode.light: l.lightMode,
            ThemeMode.dark: l.darkMode,
          }, app.setThemeMode),
          choice(l.moreLanguage, locale, {
            'it': 'Italiano',
            'en': 'English',
          }, app.setLocale),
        ]),
        panel(l.helpData, [
          link(l.moreDelayStats, const DelayStatsScreen()),
          link(l.moreFeedback, const FeedbackScreen()),
          link(l.morePrivacy, const PrivacyScreen()),
          link(l.moreCredits, const CreditsScreen()),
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
