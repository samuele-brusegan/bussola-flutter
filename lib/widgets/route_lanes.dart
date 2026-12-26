import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/models.dart';

const networkLineColors = [
  0xD95D50,
  0x5B8DC9,
  0x5FA871,
  0xD99A45,
  0x9B72CF,
  0x4FA8A4,
  0xC4659B,
  0x83A05C,
  0xD9A63C,
  0x6878B8,
  0x4E9E97,
  0xD98862,
  0x8577B8,
  0xA8B45C,
];

Color networkColor(String line) {
  var hash = 0;
  for (final c in line.codeUnits) {
    final shifted = (hash.toSigned(32) << 5).toSigned(32);
    hash = c + shifted - hash;
  }
  return Color(
    0xff000000 | networkLineColors[hash.abs() % networkLineColors.length],
  );
}

// Web Mercator pixels at zoom 18, matching mapRouteLanes.js.
const _r = 67108864 / (2 * math.pi);
Offset _point(LatLng p) => Offset(
  _r * p.longitudeInRad,
  -_r * math.log(math.tan(math.pi / 4 + p.latitudeInRad / 2)),
);
LatLng _geo(Offset p) => LatLng(
  (2 * math.atan(math.exp(-p.dy / _r)) - math.pi / 2) * 180 / math.pi,
  p.dx / _r * 180 / math.pi,
);
double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

class _Segment {
  final Offset a, b;
  final String key;
  late final length = (b - a).distance;
  late final unit = (b - a) / length;
  final overlaps = <(double, double, _Segment)>[];
  _Segment(this.a, this.b, this.key);
}

(double, double)? _sharedInterval(_Segment a, _Segment b, double tolerance) {
  // A crossing is not a shared road. Compare only nearly parallel segments.
  if (_dot(a.unit, b.unit).abs() < 0.985) return null;
  final start = _dot(b.a - a.a, a.unit) / a.length;
  final end = _dot(b.b - a.a, a.unit) / a.length;
  final low = math.max(0.0, math.min(start, end));
  final high = math.min(1.0, math.max(start, end));
  final minimumOverlap = math.min(tolerance, math.min(a.length, b.length) / 2);
  if ((high - low) * a.length < minimumOverlap) return null;
  for (final t in [low, high]) {
    final point = Offset.lerp(a.a, a.b, t)!;
    final delta = point - b.a;
    if ((delta.dx * b.unit.dy - delta.dy * b.unit.dx).abs() > tolerance) {
      return null;
    }
  }
  return (low, high);
}

extension on _Segment {
  Iterable<_Part> parts() sync* {
    final cuts = {
      0.0,
      1.0,
      for (final o in overlaps) ...[o.$1, o.$2],
    }.toList()..sort();
    for (var i = 1; i < cuts.length; i++) {
      final low = cuts[i - 1], high = cuts[i], middle = (low + high) / 2;
      if (high - low < 1e-8) continue;
      final near = <String, _Segment>{
        key: this,
        for (final o in overlaps)
          if (o.$1 <= middle && o.$2 >= middle) o.$3.key: o.$3,
      };
      final keys = near.keys.toList()..sort();
      // Use the same reference direction for all routes, including return journeys.
      final direction = _dot(unit, near[keys.first]!.unit) >= 0 ? 1.0 : -1.0;
      yield _Part(
        Offset.lerp(a, b, low)!,
        Offset.lerp(a, b, high)!,
        (keys.indexOf(key) - (keys.length - 1) / 2) * direction,
        keys.length,
      );
    }
  }
}

class _Part {
  final Offset a, b;
  final double lane;
  final int count;
  _Part(this.a, this.b, this.lane, this.count);
}

String _laneKey(LineShape line) {
  if (line.groupNumber != null) return 'group:${line.groupNumber}';
  final service = line.service ?? line.mode ?? '';
  final name = line.shortName.isNotEmpty ? line.shortName : line.routeId;
  return '$service:$name';
}

class RouteLanes {
  final paths = <List<_Part>>[];
  RouteLanes(List<LineShape> lines) {
    final grid = <(int, int), List<_Segment>>{};
    final routes = <List<_Segment>>[];
    for (final l in lines) {
      final points = l.shape.length > 1
          ? [for (final p in l.shape) _point(LatLng(p.lat, p.lng))]
          : [
              for (final p in l.path)
                if (p.lat != null && p.lng != null)
                  _point(LatLng(p.lat!, p.lng!)),
            ];
      final route = <_Segment>[];
      routes.add(route);
      for (int i = 1; i < points.length; i++) {
        final s = _Segment(points[i - 1], points[i], _laneKey(l));
        if (s.length < .001 || !s.length.isFinite) continue;
        route.add(s);
        final n = (s.length / 64).ceil().clamp(1, 4096);
        final cells = <(int, int)>{};
        for (int j = 0; j <= n; j++) {
          final p = Offset.lerp(s.a, s.b, j / n)!;
          cells.add(((p.dx / 128).floor(), (p.dy / 128).floor()));
        }
        final candidates = <_Segment>{};
        for (final (x, y) in cells) {
          for (int dx = -1; dx <= 1; dx++) {
            for (int dy = -1; dy <= 1; dy++) {
              final hits = grid[(x + dx, y + dy)];
              if (hits != null) candidates.addAll(hits);
            }
          }
        }
        for (final c in candidates) {
          if (c.key == s.key) continue;
          final interval = _sharedInterval(s, c, 8);
          final reverse = _sharedInterval(c, s, 8);
          if (interval == null || reverse == null) continue;
          s.overlaps.add((interval.$1, interval.$2, c));
          c.overlaps.add((reverse.$1, reverse.$2, s));
        }
        for (final cell in cells) {
          (grid[cell] ??= []).add(s);
        }
      }
    }
    for (final route in routes) {
      paths.add(route.expand((s) => s.parts()).toList());
    }
  }

  List<LatLng> points(int index, double zoom, bool filtered) {
    final path = paths[index];
    if (path.isEmpty) return [];
    final scale = math.pow(2, 18 - zoom).toDouble();
    final gap = (filtered ? 10 : 6) * scale;
    final maxOffset =
        (filtered ? 24 : (8 + (zoom - 12).clamp(0, 4) * 4)) * scale;
    if (path.every((p) => p.lane == 0)) {
      return [_geo(path.first.a), for (final p in path) _geo(p.b)];
    }

    // Smooth lane changes over four gaps. Bound sampling for a fully zoomed network.
    final totalLength = path.fold<double>(
      0,
      (total, p) => total + (p.b - p.a).distance,
    );
    final step = math.max(gap / 2, math.max(.001, totalLength / 3000));
    final samples = <({Offset point, double distance, double shift})>[];
    double travelled = 0, nextSample = 0;
    for (final (index, part) in path.indexed) {
      final length = (part.b - part.a).distance;
      if (length == 0) continue;
      // Compress the whole bundle rather than clamping different lines onto the same lane.
      final spacing = math.min(
        gap,
        maxOffset * 2 / math.max(1, part.count - 1),
      );
      final shift = (part.lane * spacing)
          .clamp(-maxOffset, maxOffset)
          .toDouble();
      while (nextSample <= travelled + length) {
        samples.add((
          point: Offset.lerp(
            part.a,
            part.b,
            math.max(0, (nextSample - travelled) / length),
          )!,
          distance: nextSample,
          shift: shift,
        ));
        nextSample += step;
      }
      travelled += length;
      if (index == path.length - 1 &&
          (samples.isEmpty || travelled - samples.last.distance > .001)) {
        samples.add((point: part.b, distance: travelled, shift: shift));
      }
    }
    if (samples.isEmpty) return [];

    // A triangular window makes lane changes gradual when routes join or leave a road.
    final radius = gap * 4;
    return List.generate(samples.length, (i) {
      final sample = samples[i];
      double weight = 0, total = 0;
      for (
        var j = i;
        j >= 0 && sample.distance - samples[j].distance < radius;
        j--
      ) {
        final influence = 1 - (sample.distance - samples[j].distance) / radius;
        total += samples[j].shift * influence;
        weight += influence;
      }
      for (
        var j = i + 1;
        j < samples.length && samples[j].distance - sample.distance < radius;
        j++
      ) {
        final influence = 1 - (samples[j].distance - sample.distance) / radius;
        total += samples[j].shift * influence;
        weight += influence;
      }
      final before = samples[math.max(0, i - 2)].point;
      final after = samples[math.min(samples.length - 1, i + 2)].point;
      var vector = after - before;
      var length = vector.distance;
      if (length < .001) {
        vector =
            samples[math.min(samples.length - 1, i + 1)].point - sample.point;
        length = vector.distance;
      }
      final shift = weight == 0 ? 0.0 : total / weight;
      if (length < .001) return _geo(sample.point);
      return _geo(
        sample.point + Offset(-vector.dy, vector.dx) * (shift / length),
      );
    });
  }
}

class NetworkPaths extends StatefulWidget {
  final List<LineShape> lines;
  final bool filtered;
  const NetworkPaths(this.lines, this.filtered, {super.key});
  @override
  State<NetworkPaths> createState() => _NetworkPathsState();
}

class _NetworkPathsState extends State<NetworkPaths> {
  late final layout = RouteLanes(widget.lines);
  int? level;
  List<Polyline> paths = [];
  @override
  Widget build(BuildContext context) {
    final zoom = (MapCamera.of(context).zoom * 4).round();
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (level != zoom) {
      level = zoom;
      paths = [
        for (final (i, l) in widget.lines.indexed)
          if (layout.paths[i].isNotEmpty)
            Polyline(
              points: layout.points(i, zoom / 4, widget.filtered),
              color: l.color.withValues(alpha: .9),
              strokeWidth: 5,
              borderColor: dark
                  ? Colors.white.withValues(alpha: .35)
                  : const Color(0x4d10231f),
              borderStrokeWidth: 1,
            ),
      ];
    }
    return PolylineLayer(polylines: paths);
  }
}
