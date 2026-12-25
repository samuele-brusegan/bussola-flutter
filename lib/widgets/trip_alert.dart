import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

import '../l10n/l10n_ext.dart';
import '../services/notifications_service.dart';

int arrivalMargin(String arrival, TimeOfDay limit) {
  return (limit.hour * 60 + limit.minute - clockMinutes(arrival) + 720) % 1440 -
      720;
}

int clockMinutes(String value) {
  final parts = value.split(':');
  return int.parse(parts.first) * 60 + int.parse(parts[1]);
}

// Weekdays refer to departure, even when the reminder falls the day before.
List<tz.TZDateTime> reminderTimes(
  DateTime day,
  String departure,
  int lead,
  Set<int> weekdays,
  tz.TZDateTime now,
) {
  final minute = clockMinutes(departure);
  final first = tz.TZDateTime(
    now.location,
    day.year,
    day.month,
    day.day,
    minute ~/ 60,
    minute % 60,
  );
  tz.TZDateTime alert(int offset) => tz.TZDateTime(
    now.location,
    first.year,
    first.month,
    first.day + offset,
    first.hour,
    first.minute,
  ).subtract(Duration(minutes: lead));
  if (weekdays.isEmpty) return [if (alert(0).isAfter(now)) alert(0)];
  return [
    for (final weekday in weekdays)
      (() {
        var offset = (weekday - first.weekday) % 7;
        while (!alert(offset).isAfter(now)) {
          offset += 7;
        }
        return alert(offset);
      })(),
  ];
}

class TripAlert extends StatefulWidget {
  final DateTime day;
  final String departure, arrival, route, lines;
  const TripAlert({
    super.key,
    required this.day,
    required this.departure,
    required this.arrival,
    required this.route,
    required this.lines,
  });
  @override
  State<TripAlert> createState() => _TripAlertState();
}

class _TripAlertState extends State<TripAlert> {
  int lead = 15;
  bool weekly = false, busy = false;
  final days = {1, 2, 3, 4, 5};
  Future<void> save() async {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    setState(() => busy = true);
    var message = l.alertError;
    try {
      await NotificationsService.init();
      final times = reminderTimes(
        widget.day,
        widget.departure,
        lead,
        weekly ? days : {},
        tz.TZDateTime.now(tz.getLocation('Europe/Rome')),
      );
      final label = weekly
          ? ([
              for (int i = 1; i <= 7; i++)
                if (days.contains(i))
                  DateFormat.E(locale).format(DateTime(2024, 1, i)),
            ].join(' · '))
          : DateFormat.yMd(locale).format(widget.day);
      final summary =
          '${widget.route}\n$label · −$lead min · ${widget.departure} → ${widget.arrival} ${widget.lines}';
      await NotificationsService.scheduleTrip(
        times,
        weekly,
        '${widget.departure} · ${widget.route}',
        '${widget.lines} → ${widget.arrival} · ${l.checkTrip}',
        summary,
      );
      message = kIsWeb
          ? (NotificationsService.background.value
                ? l.pushActive
                : l.browserAlerts)
          : l.alertSaved;
    } catch (_) {}
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    return ExpansionTile(
      leading: const Icon(Icons.notifications_outlined),
      title: Text(l.remindMe),
      children: [
        SwitchListTile(
          title: Text(weekly ? l.weeklyTrip : l.onceTrip),
          value: weekly,
          onChanged: (v) => setState(() => weekly = v),
        ),
        if (weekly)
          Wrap(
            spacing: 5,
            children: [
              for (int i = 1; i <= 7; i++)
                FilterChip(
                  label: Text(
                    DateFormat.E(locale).format(DateTime(2024, 1, i)),
                  ),
                  selected: days.contains(i),
                  onSelected: (v) => setState(() {
                    if (v) {
                      days.add(i);
                    } else {
                      days.remove(i);
                    }
                  }),
                ),
            ],
          ),
        ListTile(
          title: Text(l.leadTime),
          trailing: DropdownButton<int>(
            value: lead,
            items: [
              for (final n in [5, 10, 15, 20, 30, 45, 60])
                DropdownMenuItem(value: n, child: Text('$n min')),
            ],
            onChanged: (v) => setState(() => lead = v!),
          ),
        ),
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          TextButton.icon(
            icon: const Icon(Icons.alarm),
            label: Text(l.preciseAlerts),
            onPressed: () async {
              final ok = await NotificationsService.allowExact();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(ok ? l.preciseReady : l.reminderNote)),
                );
              }
            },
          ),
        Text(
          kIsWeb ? l.browserConsent : l.reminderNote,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        FilledButton(
          onPressed: busy || weekly && days.isEmpty ? null : save,
          child: Text(l.remindMe),
        ),
        TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const RemindersScreen()),
          ),
          child: Text(l.travelAlerts),
        ),
      ],
    );
  }
}

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});
  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  Future<Set<String>> load() async => {
    for (final p in await NotificationsService.reminders()) p.payload!,
  };
  late var reminders = load();
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.travelAlerts)),
      body: FutureBuilder(
        future: reminders,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text(l.alertError));
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (snapshot.data!.isEmpty) Text(l.noReminders),
              for (final key in snapshot.data!)
                ListTile(
                  title: Text(key.substring(5)),
                  trailing: IconButton(
                    tooltip: l.removeReminder,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      try {
                        await NotificationsService.removeReminder(key);
                        if (mounted) setState(() => reminders = load());
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(l.alertError)));
                        }
                      }
                    },
                  ),
                ),
              const Divider(),
              Text(
                kIsWeb
                    ? (NotificationsService.background.value
                          ? l.pushActive
                          : l.browserAlerts)
                    : l.reminderNote,
              ),
              const SizedBox(height: 16),
              Text(l.stopAlertsNote),
            ],
          );
        },
      ),
    );
  }
}
