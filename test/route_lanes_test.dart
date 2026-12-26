import 'package:bussola/models/models.dart';
import 'package:bussola/screens/lines_map_screen.dart';
import 'package:bussola/widgets/route_lanes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LineShape line(
  String key,
  List<(double, double)> points, {
  String? service,
  int? groupNumber,
}) => LineShape(
  routeId: key,
  shortName: key.split('_').first,
  longName: '',
  color: Colors.red,
  path: const [],
  shape: [
    for (final p in points)
      ShapePoint(45 + p.$2 * 0.00001, 12 + p.$1 * 0.00001),
  ],
  service: service,
  groupNumber: groupNumber,
);

void main() {
  test('networkColor uses the web palette deterministically', () {
    expect(networkColor('21'), const Color(0xffD99A45));
    expect(networkColor('5E'), const Color(0xff9B72CF));
    expect(networkColor('6'), const Color(0xff8577B8));
    expect(networkColor('21'), networkColor('21'));
    expect(networkColor('21'), isNot(networkColor('5E')));
    // JavaScript bitwise math overflows at 32 bits; long names must match it.
    expect(networkColor('123456789'), const Color(0xffD99A45));
    expect(networkColor('EXTRAURBANO'), const Color(0xffA8B45C));
  });

  test('map colors follow the web rules for bus and navigation', () {
    expect(lineMapColor(const {}, 'automobilistico', '21'), 'd99a45');
    expect(
      lineMapColor(const {'route_color': '#12AB34'}, 'navigation', '1'),
      '#12AB34',
    );
    expect(
      lineMapColor(const {'group_number': 2}, 'navigation', '1'),
      '5b8dc9',
    );
    expect(lineMapColor(const {}, 'navigation', '1'), isNot('0759b8'));
    expect(
      lineMapColor(
        const {'service': 'automobilistico', 'route_color': '#FFFFFF'},
        'navigation',
        '21',
      ),
      'd99a45',
    );
    expect(
      lineMapColor(const {}, 'navigation', '1', fallbackGroup: 3),
      '5fa871',
    );
  });

  test('separates three overlapping lines symmetrically', () {
    final lanes = RouteLanes([
      line('21_UM', [(0, 0), (200, 0)]),
      line('5E_UM', [(0, 0), (200, 0)]),
      line('6_UM', [(0, 0), (200, 0)]),
    ]);
    final latitudes = [
      for (var i = 0; i < 3; i++) lanes.points(i, 18, false).first.latitude,
    ];
    expect(latitudes.toSet(), hasLength(3));
    final ordered = [...latitudes]..sort();
    expect((ordered.first - 45).abs(), greaterThan(0.000001));
    expect((ordered.last - 45).abs(), greaterThan(0.000001));
    expect((ordered[1] - 45).abs(), lessThan(0.0000001));
  });

  test('opposite directions stay on distinct sides', () {
    final lanes = RouteLanes([
      line('A_UM', [(0, 0), (200, 0)]),
      line('B_UM', [(200, 0), (0, 0)]),
    ]);
    final a = lanes.points(0, 18, false).first.latitude - 45;
    final b = lanes.points(1, 18, false).last.latitude - 45;
    expect(a * b, lessThan(0));
  });

  test(
    'crossings, distinct roads and variants of one route are not shifted',
    () {
      final lanes = RouteLanes([
        line('A_UM', [(0, 0), (200, 0)]),
        line('B_UM', [(100, -100), (100, 100)]),
        line('C_UM', [(0, 40), (200, 40)]),
        line('A_UM', [(200, 0), (0, 0)]),
      ]);
      for (var i = 0; i < 4; i++) {
        final points = lanes.points(i, 18, false);
        expect(
          points.every((p) => p.latitude.isFinite && p.longitude.isFinite),
          isTrue,
        );
      }
      expect(lanes.points(0, 18, false).first.latitude, closeTo(45, 0.0000001));
      expect(
        lanes.points(1, 18, false).first.latitude,
        closeTo(44.999, 0.0000001),
      );
      expect(
        lanes.points(2, 18, false).first.latitude,
        closeTo(45.0004, 0.0000001),
      );
      expect(lanes.points(3, 18, false).first.latitude, closeTo(45, 0.0000001));
    },
  );

  test('separates only the shared interval of branching routes', () {
    final lanes = RouteLanes([
      line('A_UM', [(0, 0), (300, 0)]),
      line('B_UM', [(100, 0), (150, 0), (200, 0), (200, 100)]),
    ]);
    expect(lanes.paths[0].first.lane, 0);
    expect(lanes.paths[0].last.lane, 0);
    expect(lanes.paths[0].any((p) => p.lane != 0), isTrue);
    expect(lanes.paths[1].last.lane, 0);
  });

  test('lane ordering uses service and line name like the web map', () {
    final lanes = RouteLanes([
      line('11_UM', [(0, 0), (200, 0)], service: 'automobilistico'),
      line('1_UN', [(0, 0), (200, 0)], service: 'navigation'),
    ]);
    final busShift = lanes.points(0, 18, false).first.latitude - 45;
    final waterShift = lanes.points(1, 18, false).first.latitude - 45;
    expect(busShift, greaterThan(0));
    expect(waterShift, lessThan(0));
  });

  test('trip group numbers separate variants of the same line', () {
    final lanes = RouteLanes([
      line(
        '21_UM',
        [(0, 0), (200, 0)],
        service: 'automobilistico',
        groupNumber: 1,
      ),
      line(
        '21_UM',
        [(0, 0), (200, 0)],
        service: 'automobilistico',
        groupNumber: 2,
      ),
    ]);
    final first = lanes.points(0, 18, true).first.latitude - 45;
    final second = lanes.points(1, 18, true).first.latitude - 45;
    expect(first * second, lessThan(0));
  });

  test('dense bundles stay bounded without collapsing lanes', () {
    final lanes = RouteLanes([
      for (var i = 0; i < 20; i++)
        line('${i.toString().padLeft(2, '0')}_UM', [(0, 0), (2000, 0)]),
    ]);
    final starts = [
      for (var i = 0; i < 20; i++)
        lanes.points(i, 18, false).first.latitude - 45,
    ];
    expect(starts.toSet().length, 20);
    expect(starts.reduce((a, b) => a > b ? a : b), lessThan(0.0001));
    expect(starts.reduce((a, b) => a < b ? a : b), greaterThan(-0.0001));
  });
}
