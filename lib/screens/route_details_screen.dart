import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../services/hyper_island.dart';
import '../api/api_client.dart';

import 'package:latlong2/latlong.dart';

import '../l10n/l10n_ext.dart';
import '../models/models.dart';
import '../services/stops_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../utils.dart';
import '../widgets/app_header.dart';
import '../widgets/cards.dart';
import 'route_results_screen.dart';
import '../widgets/trip_alert.dart';
import '../widgets/active_journey.dart';

/// Port of `/route-details` (routeDetails.js): full legs timeline,
/// map modal, "parti da qui" hint, save to favorite_routes.
class RouteDetailsScreen extends StatefulWidget {
  final PlannedRoute route;
  final DateTime day;
  final Map<String, dynamic> origin;
  final Map<String, dynamic> destination;

  const RouteDetailsScreen({
    super.key,
    required this.route,
    required this.day,
    required this.origin,
    required this.destination,
  });

  @override
  State<RouteDetailsScreen> createState() => _RouteDetailsScreenState();
}

class _RouteDetailsScreenState extends State<RouteDetailsScreen> {
  bool _saved = false;
  bool _nearOrigin = false;

  String _short(String t) => t.length >= 5 ? t.substring(0, 5) : t;

  @override
  void initState() {
    super.initState();
    Storage.setJson('selected_route', widget.route.raw);
    FavoriteRoutesService.isFavorite(
      widget.origin,
      widget.destination,
    ).then((v) => mounted ? setState(() => _saved = v) : null);
    _checkProximity();
  }

  /// "Parti da qui" if the user is within ~500 m of the origin.
  Future<void> _checkProximity() async {
    final lat = widget.origin['lat'];
    final lng = widget.origin['lng'];
    if (lat == null || lng == null) return;
    final pos = await StopsService.locate();
    if (pos == null || !mounted) return;
    final d = getDist(
      pos.latitude,
      pos.longitude,
      (lat as num).toDouble(),
      (lng as num).toDouble(),
    );
    if (d <= 500) setState(() => _nearOrigin = true);
  }

  Future<void> _toggleSave() async {
    final now = await FavoriteRoutesService.toggle(
      widget.origin,
      widget.destination,
      line: widget.route.legs
          .firstWhere(
            (l) => l.type != 'walking',
            orElse: () => widget.route.legs.first,
          )
          .line,
    );
    if (mounted) {
      setState(() => _saved = now);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            now ? context.l10n.routeSaved : context.l10n.routeRemoved,
          ),
        ),
      );
    }
  }

  void _showMap() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      builder: (ctx) => RouteMapModal(
        route: widget.route,
        origin: widget.origin,
        destination: widget.destination,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.route;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: AppHeader(
              showBack: true,
              title: '${_short(r.departureTime)} → ${_short(r.arrivalTime)}',
              subtitle:
                  '${r.duration} min · ${widget.origin['name']} → ${widget.destination['name']}',
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                if (_nearOrigin)
                  AppCard(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(Icons.near_me, color: context.green, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            context.l10n.nearOriginHint,
                            style: TextStyle(color: context.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (r.legs.isNotEmpty)
                  FilledButton.icon(
                    icon: const Icon(Icons.navigation_outlined),
                    label: Text(context.l10n.followRide),
                    onPressed: () async {
                      await HyperIsland.prepare();
                      if (!context.mounted) return;
                      await setJourney({
                        'date': widget.day.toIso8601String().substring(0, 10),
                        'origin': widget.origin,
                        'destination': widget.destination,
                        'route': r.raw,
                      });
                      if (context.mounted) {
                        Navigator.of(context)
                            .popUntil((route) => route.isFirst);
                      }
                    },
                  ),
                TripAlert(
                  day: widget.day,
                  departure: _short(r.departureTime),
                  arrival: _short(r.arrivalTime),
                  route:
                      '${widget.origin['name']} → ${widget.destination['name']}',
                  lines: r.legs
                      .where((leg) => leg.line.isNotEmpty)
                      .map((leg) => leg.line)
                      .join(' → '),
                ),
                RouteTimeline(route: r, short: _short),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _toggleSave,
                        icon: Icon(_saved ? Icons.star : Icons.star_border),
                        label: Text(
                          _saved ? context.l10n.saved : context.l10n.saveRoute,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _showMap,
                        icon: const Icon(Icons.map_outlined),
                        label: Text(context.l10n.viewOnMap),
                      ),
                    ),
                  ],
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fullscreen-ish map modal with legs polylines and stop markers.
LatLng? routeCoordinate(Map row) {
  final lat = double.tryParse('${row['lat'] ?? row['stop_lat']}');
  final lng = double.tryParse('${row['lng'] ?? row['lon'] ?? row['stop_lon']}');
  if (lat == null ||
      lng == null ||
      !(lat.abs() <= 90 && lng.abs() <= 180) ||
      (lat == 0 && lng == 0)) {
    return null;
  }
  return LatLng(lat, lng);
}

List<LatLng> tripSegment(RouteLeg leg, Map data) {
  final stops = (data['stops'] as List? ?? []).whereType<Map>().toList();
  bool matches(Map s, String key) {
    final id = leg.raw['${key}_id'];
    return id != null
        ? '${s['stop_id'] ?? s['id']}' == '$id'
        : leg.raw[key] != null && leg.raw[key] == (s['stop_name'] ?? s['name']);
  }

  var start = stops.indexWhere(
    (s) => matches(s, 'origin') && s['departure_time'] == leg.departure,
  );
  if (start < 0) start = stops.indexWhere((s) => matches(s, 'origin'));
  if (start < 0) return [];
  final end = stops.indexWhere((s) => matches(s, 'destination'), start + 1);
  if (end < 0) return [];
  final path = stops
      .sublist(start, end + 1)
      .map(routeCoordinate)
      .whereType<LatLng>()
      .toList();
  final shape = (data['shape'] as List? ?? [])
      .whereType<Map>()
      .map(routeCoordinate)
      .whereType<LatLng>()
      .toList();
  if (path.length < 2 || shape.length < 2) return path;
  // Match stops in order so a loop cannot send the line back to an earlier segment.
  int cursor = 0, first = 0;
  for (var i = 0; i < path.length; i++) {
    final p = path[i];
    var best = double.infinity;
    for (int j = cursor; j < shape.length; j++) {
      final x = (shape[j].longitude - p.longitude) * .7,
          y = shape[j].latitude - p.latitude;
      final d = x * x + y * y;
      if (d < best) {
        best = d;
        cursor = j;
      }
      if (d < 1e-10) break;
    }
    if (best > 0.000004) return path;
    if (i == 0) first = cursor;
  }
  return cursor > first
      ? [path.first, ...shape.sublist(first, cursor + 1), path.last]
      : path;
}

class RouteMapModal extends StatefulWidget {
  final PlannedRoute route;
  final Map origin, destination;
  const RouteMapModal({
    super.key,
    required this.route,
    required this.origin,
    required this.destination,
  });
  @override
  State<RouteMapModal> createState() => _RouteMapModalState();
}

class _RouteMapModalState extends State<RouteMapModal> {
  double fraction = .85;
  late final geometry = load();
  Future<List<List<LatLng>>> load() async {
    final legs = widget.route.legs;
    final lines = await Future.wait(
      legs.map((leg) async {
        if (leg.tripId.isNotEmpty) {
          try {
            final data = await ApiClient.get('/api/bus-position', {
              'tripId': leg.tripId,
            });
            final segment = tripSegment(leg, data);
            if (segment.length >= 2) return segment;
          } catch (_) {}
        }
        return <LatLng>[
          for (final s in (leg.raw['stops'] as List? ?? []).whereType<Map>())
            ?routeCoordinate(s),
        ];
      }),
    );
    final byId = <String, LatLng>{};
    if (legs.indexed.any(
      (e) => e.$2.type != 'walking' && lines[e.$1].length < 2,
    )) {
      try {
        for (final stop in await StopsService.all()) {
          if (stop.lat != null && stop.lon != null) {
            byId[stop.id] = LatLng(stop.lat!, stop.lon!);
          }
        }
      } catch (_) {}
    }
    for (final walking in [false, true]) {
      for (final (i, leg) in legs.indexed) {
        if ((leg.type == 'walking') != walking || lines[i].length >= 2) {
          continue;
        }
        LatLng? endpoint(String key) =>
            routeCoordinate({
              'lat': leg.raw['${key}_lat'] ?? leg.raw['${key}Lat'],
              'lng':
                  leg.raw['${key}_lon'] ??
                  leg.raw['${key}_lng'] ??
                  leg.raw['${key}Lng'],
            }) ??
            byId['${leg.raw['${key}_id']}'];
        final a =
            endpoint('origin') ??
            (i == 0 ? routeCoordinate(widget.origin) : lines[i - 1].lastOrNull);
        final b =
            endpoint('destination') ??
            (i == legs.length - 1
                ? routeCoordinate(widget.destination)
                : lines[i + 1].firstOrNull);
        lines[i] = [?a, ?b];
      }
    }
    return lines;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: geometry,
    builder: (context, snapshot) {
      final lines = snapshot.data ?? <List<LatLng>>[];
      final points = lines.expand((l) => l).toList();
      final markers = {
        for (final line in lines)
          if (line.isNotEmpty) ...[line.first, line.last],
      };
      final height = MediaQuery.sizeOf(context).height;
      return Container(
        height: height * fraction,
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) => setState(
                () =>
                    fraction = (fraction - d.delta.dy / height).clamp(.3, .96),
              ),
              onVerticalDragEnd: (d) {
                if (fraction <= .31 && d.velocity.pixelsPerSecond.dy > 300) {
                  Navigator.pop(context);
                }
              },
              child: Column(
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    width: 46,
                    height: 5,
                    decoration: BoxDecoration(
                      color: context.muted,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.l10n.yourRoute,
                            style: TextStyle(
                              color: context.ink,
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: !snapshot.hasData
                  ? const Center(child: CircularProgressIndicator())
                  : points.length < 2
                  ? Center(
                      child: Text(
                        Localizations.localeOf(context).languageCode == 'it'
                            ? 'Tracciato non disponibile'
                            : 'Route unavailable',
                      ),
                    )
                  : FlutterMap(
                      options: MapOptions(
                        backgroundColor: context.surface,
                        initialCameraFit: points.length > 1
                            ? CameraFit.bounds(
                                bounds: LatLngBounds.fromPoints(points),
                                padding: const EdgeInsets.all(40),
                              )
                            : null,
                        initialCenter: points.isNotEmpty
                            ? points.first
                            : const LatLng(45.485, 12.245),
                        initialZoom: 12,
                      ),
                      children: [
                        TileLayer(
                          tileBuilder: mapTile,
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'it.brusegan.bussola',
                        ),
                        if (points.length > 1)
                          PolylineLayer(
                            polylines: [
                              for (final (i, line) in lines.indexed)
                                if (line.length >= 2)
                                  Polyline(
                                    points: line,
                                    color:
                                        widget.route.legs[i].type == 'walking'
                                        ? context.blue
                                        : widget.route.legs[i].color,
                                    borderColor: Colors.white,
                                    borderStrokeWidth: 1,
                                    strokeWidth: 5,
                                  ),
                            ],
                          ),
                        MarkerLayer(
                          markers: [
                            for (final p in markers)
                              Marker(
                                point: p,
                                width: 10,
                                height: 10,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: context.surface,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: context.blue,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
            ),
          ],
        ),
      );
    },
  );
}
