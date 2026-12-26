import 'package:bussola/models/models.dart';
import 'package:bussola/screens/route_results_screen.dart';
import 'package:bussola/services/stops_service.dart';
import 'package:bussola/widgets/line_browser.dart';
import 'package:bussola/widgets/qr_fab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('numeric and alphanumeric ACTV order', () {
    final expected = '2 3 4L 5E 10 21 53E A C GSB N N1 T1 T2 T10'.split(' ');
    expect(expected.reversed.toList()..sort(compareLines), expected);
  });
  test('Mestre bays share a meaningful zone', () {
    final stops = [
      for (final n in [
        '27 Ottobre D1',
        '27 Ottobre D3',
        'San Marco A',
        'San Marco B',
        'San Zaccaria',
      ])
        StopGroup(name: n, service: 'automobilistico'),
    ];
    final zones = StopsService.zones(stops);
    expect(zones['27 Ottobre (Mestre)'], hasLength(2));
    expect(zones['San Marco'], hasLength(2));
    expect(zones, isNot(contains('27')));
  });
  test('QR uses the public host', () {
    expect(webUrlFor('/'), 'https://bussola.brusegan.it/');
  });
  test(
    'arrival-only excludes late and overnight results and bounds calls',
    () async {
      var calls = 0;
      final routes = await routesByArrival(
        const TimeOfDay(hour: 8, minute: 0),
        (at) async {
          calls++;
          return [
            for (final pair in [
              ('07:05', '07:59'),
              ('07:18', '08:00'),
              ('07:40', '08:01'),
              ('23:50', '00:01'),
            ])
              PlannedRoute.fromJson({
                'departure_time': pair.$1,
                'arrival_time': pair.$2,
              }),
          ];
        },
      );
      expect(routes.map((r) => r.departureTime), ['07:18', '07:05']);
      expect(calls, lessThanOrEqualTo(4));
    },
  );
}
