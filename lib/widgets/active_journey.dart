import 'dart:async';

import '../services/hyper_island.dart';
import '../l10n/app_localizations.dart';

import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;

import '../api/api_client.dart';
import '../services/storage_service.dart';
import '../models/models.dart';
import '../screens/route_results_screen.dart';
import '../screens/route_details_screen.dart';
import '../l10n/l10n_ext.dart';
import 'cards.dart';
import 'trip_alert.dart';

final currentJourney = ValueNotifier<Map<String, dynamic>?>(null);
Future<void> setJourney(Map<String, dynamic>? value) async {
  if (value == null) {
    await Storage.remove('active_journey');
  } else {
    await Storage.setJson('active_journey', value);
  }
  currentJourney.value = value;
  await HyperIsland.send();
}

typedef JourneyStep = ({
  RouteLeg leg,
  int begin,
  int end,
  int ready,
  bool live,
  bool cancelled,
});

List<JourneyStep> journeySteps(PlannedRoute route, Map updates) {
  int clock = 0, ready = 0;
  final steps = <JourneyStep>[];
  for (final leg in route.legs) {
    if (!leg.departure.contains(':') || !leg.arrival.contains(':')) continue;
    int scheduled = clockMinutes(leg.departure);
    while (scheduled < clock) {
      scheduled += 1440;
    }
    clock = clockMinutes(leg.arrival);
    while (clock < scheduled) {
      clock += 1440;
    }
    final update = updates[leg.tripId];
    int delay(dynamic id) {
      final rows = update?['predictions'] as List? ?? [];
      final prediction = rows.where((p) => '${p['id']}' == '$id').firstOrNull;
      return ((int.tryParse(
                    '${prediction?['delay'] ?? update?['delay_seconds']}',
                  ) ??
                  0) /
              60)
          .round();
    }

    final walking = leg.type == 'walking';
    final begin = walking
        ? (scheduled < ready ? ready : scheduled)
        : scheduled + delay(leg.raw['origin_id']);
    final end = walking
        ? begin + clock - scheduled
        : clock + delay(leg.raw['destination_id']);
    steps.add((
      leg: leg,
      begin: begin,
      end: end,
      ready: ready,
      live: update != null,
      cancelled: update?['status'] == 'cancelled',
    ));
    ready = end;
  }
  return steps;
}

Map<String, Object>? islandState(
  List<JourneyStep> steps,
  int minute,
  AppLocalizations l,
  int sequence,
) {
  if (steps.isEmpty || minute < steps.first.begin - 60) return null;
  final step = steps.where((s) => s.end > minute).firstOrNull;
  if (step == null) return null;
  final walking = step.leg.type == 'walking';
  final board = !walking && minute < step.begin;
  final target = board ? step.begin : step.end;
  final action = step.cancelled
      ? l.rideCancelled
      : walking
      ? l.rideWalk
      : board
      ? l.rideBoard
      : l.rideExit;
  final name = board || step.cancelled ? step.leg.fromName : step.leg.toName;
  final line = walking ? l.walk : step.leg.line;
  final time =
      '${((target ~/ 60) % 24).toString().padLeft(2, "0")}:${(target % 60).toString().padLeft(2, "0")}';
  final compact = step.cancelled ? l.rideCancelled : '$line · $time';
  final title = walking ? action : '$line · $action';
  final body = step.cancelled
      ? name
      : '$name · $time · ${step.live ? l.realtimeLabel : l.ridePlan}';
  return {
    'title': title,
    'mode': walking
        ? 'walking'
        : (['navigation', 'ferry', 'waterbus', 'boat', 'vaporetto'].contains(
                    (step.leg.raw['service'] ??
                            step.leg.raw['mode'] ??
                            step.leg.type)
                        .toString()
                        .toLowerCase(),
                  ) ||
                  '${step.leg.raw['route_type']}' == '4'
              ? 'navigation'
              : 'bus'),
    if (!walking) ...{
      'line': line,
      'tripId': step.leg.tripId,
      'stopId': '${step.leg.raw[board ? "origin_id" : "destination_id"] ?? ""}',
      'bg': step.leg.color.toARGB32(),
      'fg': step.leg.textColor.toARGB32(),
    },
    'criticalText': step.cancelled ? '×' : time,
    'body': body,
    'payload': HyperIsland.payload(title, body, compact, sequence),
    'timeout': ((target - minute) * 60000 - (sequence % 60000)).clamp(
      1000,
      86400000,
    ),
  };
}

class ActiveJourney extends StatefulWidget {
  final Map<String, dynamic> data;
  const ActiveJourney({super.key, required this.data});
  @override
  State<ActiveJourney> createState() => _ActiveJourneyState();
}

class _ActiveJourneyState extends State<ActiveJourney> {
  late final route = PlannedRoute.fromJson(widget.data['route']);
  late final date = DateTime.parse(widget.data['date']);
  late final destination = Map<String, dynamic>.from(
    widget.data['destination'],
  );
  late final Timer timer;
  Map updates = {};
  int get minute {
    final now = tz.TZDateTime.now(tz.getLocation('Europe/Rome'));
    return DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    ).difference(DateTime.utc(date.year, date.month, date.day)).inMinutes;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refresh();
    });
    timer = Timer.periodic(const Duration(seconds: 45), (_) => refresh());
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  void publish(Map data) {
    if (!mounted || !identical(currentJourney.value, widget.data)) return;
    unawaited(
      HyperIsland.send(
        islandState(
          journeySteps(route, data),
          minute,
          context.l10n,
          DateTime.now().millisecondsSinceEpoch,
        ),
      ),
    );
  }

  Future<void> refresh() async {
    final ids = route.legs
        .map((l) => l.tripId)
        .where((id) => id.isNotEmpty)
        .join(',');
    final steps = journeySteps(route, {});
    if (steps.isEmpty ||
        minute < steps.first.begin - 60 ||
        minute > steps.last.end + 120) {
      if (mounted) setState(() => updates = {});
      publish({});
      return;
    }
    Map result = {};
    if (updates.isEmpty) publish({});
    if (ids.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
    try {
      final data = await ApiClient.get('/api/journey-updates', {
        'tripIds': ids,
      });
      if (data is Map) result = data;
    } catch (_) {}
    if (mounted) setState(() => updates = result);
    publish(result);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, now = minute;
    final steps = journeySteps(route, updates);
    final i = steps.indexWhere((s) => s.end > now);
    final step = i < 0 ? null : steps[i];
    final boarding =
        step != null && now < step.begin && step.leg.type != 'walking';
    final waiting =
        boarding && steps.take(i).any((s) => s.leg.type != 'walking');
    final change = waiting
        ? step
        : steps
              .skip(i < 0 ? steps.length : i + 1)
              .where((s) => s.leg.type != 'walking')
              .firstOrNull;
    final margin = change == null
        ? null
        : change.begin - (waiting ? now : change.ready);
    final risk =
        step?.cancelled == true ||
        change?.cancelled == true ||
        margin != null && margin <= 2;
    final name = step == null
        ? ''
        : boarding || step.cancelled
        ? step.leg.fromName
        : step.leg.toName;
    final id = step
        ?.leg
        .raw[boarding || step.cancelled ? 'origin_id' : 'destination_id'];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(l.activeRide),
          SectionTitle(
            step == null
                ? '${l.rideDone} ${destination['name']}'
                : step.cancelled
                ? l.rideCancelled
                : step.leg.type == 'walking'
                ? '${l.rideWalk} $name'
                : '${step.leg.line} · ${boarding ? l.rideBoard : l.rideExit} $name',
          ),
          if (step != null && !step.cancelled)
            Text(
              '${(boarding ? step.begin : step.end) - now} min · ${step.live ? l.realtimeLabel : l.ridePlan}',
            ),
          if (change != null)
            Text(
              '${change.leg.line} · ${risk ? l.rideRisk : l.spareTime} · $margin min',
              style: TextStyle(
                color: risk ? Theme.of(context).colorScheme.error : null,
              ),
            ),
          if (risk && id != null)
            FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RouteResultsScreen(
                    origin: {'id': '$id', 'type': 'stop', 'name': name},
                    destination: destination,
                    date: DateTime.now(),
                    time: TimeOfDay.now(),
                    optimize: 'time',
                  ),
                ),
              ),
              child: Text('${l.rideAgain} $name'),
            ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RouteDetailsScreen(
                      route: route,
                      day: date,
                      origin: widget.data['origin'],
                      destination: destination,
                    ),
                  ),
                ),
                child: Text(l.details),
              ),
              TextButton(
                onPressed: () => setJourney(null),
                child: Text(l.endRide),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
