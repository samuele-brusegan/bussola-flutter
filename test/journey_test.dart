import 'dart:convert';

import 'package:bussola/screens/route_details_screen.dart';

import 'package:bussola/l10n/app_localizations_it.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bussola/widgets/active_journey.dart';
import 'package:bussola/models/models.dart';
import 'package:bussola/services/notifications_service.dart';

void main() {
  test('Route map follows only the selected part of a trip', () {
    final leg = RouteLeg.fromJson({
      'type': 'bus',
      'origin_id': '2',
      'destination_id': '3',
    });
    final stops = [
      for (int id = 1; id <= 4; id++)
        {'stop_id': id, 'stop_lat': '45.00', 'stop_lon': '12.0$id'},
    ];
    final data = {
      'stops': stops,
      'shape': [
        stops.first,
        stops[1],
        {'lat': '45.001', 'lng': '12.025'},
        stops[2],
        stops.last,
      ],
    };
    final line = tripSegment(leg, data);
    expect(line.first.longitude, 12.02);
    expect(line.last.longitude, 12.03);
    expect(line.any((p) => p.latitude == 45.001), isTrue);
    expect(tripSegment(leg, {'stops': stops}).length, 2);
  });
  test('HyperIsland switches from boarding to alighting and expires', () {
    final route = PlannedRoute.fromJson({
      'legs': [
        {
          'trip_id': 'X',
          'line': '5E',
          'from_name': 'Maerne FS',
          'to_name': 'Mestre Centro',
          'departure_time': '23:55',
          'arrival_time': '00:15',
        },
      ],
    });
    final steps = journeySteps(route, {}), l = AppLocalizationsIt();
    final before = islandState(steps, 1430, l, 0)!;
    expect(before['title'], '5E · Sali a');
    expect(before['timeout'], 300000);
    expect(before['criticalText'], '23:55');
    expect(islandState(steps, 1441, l, 0)!['criticalText'], '00:15');
    final payload = jsonDecode(before['payload'] as String)['param_v2'];
    expect(payload['filterWhenNoPermission'], false);
    expect(
      payload['param_island']['bigIslandArea']['imageTextInfoLeft']['picInfo']['pic'],
      'miui.focus.pic_line',
    );
    expect(before['line'], '5E');
    expect(
      payload['param_island']['bigIslandArea']['imageTextInfoRight']['textInfo']['title'],
      '23:55',
    );
    expect(
      islandState(steps, 1441, l, 0)!['body'],
      contains('Mestre Centro · 00:15'),
    );
    expect(islandState(steps, 1455, l, 0), isNull);
    expect(islandState(steps, 1200, l, 0), isNull);
  });
  test('Window crossing midnight uses the weekday when monitoring began', () {
    final prefs = {
      'days': [7],
      'from': '22:00',
      'to': '01:00',
    };
    expect(
      NotificationsService.windowOpen(prefs, DateTime(2026, 12, 27, 22)),
      isTrue,
    );
    expect(
      NotificationsService.windowOpen(prefs, DateTime(2026, 12, 28, 0, 59)),
      isTrue,
    );
    expect(
      NotificationsService.windowOpen(prefs, DateTime(2026, 12, 28, 1)),
      isFalse,
    );
    expect(
      NotificationsService.windowOpen(prefs, DateTime(2026, 12, 27, 0, 30)),
      isFalse,
    );
  });
  test(
    'Stop-specific delay carries through a walk and reduces transfer time',
    () {
      final route = PlannedRoute.fromJson({
        'legs': [
          {
            'trip_id': '1',
            'departure_time': '23:35',
            'arrival_time': '23:58',
            'destination_id': '9',
          },
          {
            'type': 'walking',
            'departure_time': '23:58',
            'arrival_time': '00:03',
          },
          {'trip_id': '2', 'departure_time': '24:10', 'arrival_time': '24:24'},
        ],
      });
      final steps = journeySteps(route, {
        '1': {
          'predictions': [
            {'id': 9, 'delay': 360},
          ],
        },
        '2': {'status': 'cancelled'},
      });
      expect(steps.first.end, 1444);
      expect(steps[1].begin, 1444);
      expect(steps[1].end, 1449);
      expect(steps.last.begin - steps.last.ready, 1);
      expect(steps.last.cancelled, isTrue);
    },
  );
}
