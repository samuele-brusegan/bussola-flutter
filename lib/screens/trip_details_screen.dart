import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/vehicle_badge.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../api/api_client.dart';

import 'package:timezone/timezone.dart' as tz;

import '../services/notifications_service.dart';
import '../services/storage_service.dart';
import '../widgets/trip_alert.dart';
import '../l10n/l10n_ext.dart';
import '../models/models.dart';
import '../services/line_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/timeline_row.dart';
import '../utils.dart';
import '../widgets/app_header.dart';
import '../widgets/cards.dart';
import '../widgets/line_badge.dart';

/// Port of `/trip-details` (tripDetails.js): header badge + direction,
/// countdown + delay, stop timeline with passed/next states, fullscreen
/// map with realtime vehicle position and nearby vehicles.
class TripDetailsScreen extends StatefulWidget {
  final String tripId;
  final String? stopId;
  final String? line;
  final String? dest;
  final String? time;
  final bool realtime;
  final String? contextStop;

  const TripDetailsScreen({
    super.key,
    required this.tripId,
    this.stopId,
    this.line,
    this.dest,
    this.time,
    this.realtime = false,
    this.contextStop,
  });

  @override
  State<TripDetailsScreen> createState() => _TripDetailsScreenState();
}

(Vehicle?, List<Vehicle>) tripVehicles(
  List<Vehicle> vehicles,
  String trip,
  List<LatLng> stops,
) {
  final located = vehicles.where((v) => v.hasPosition);
  final current = located
      .where((v) => trip.isNotEmpty && v.tripId == trip)
      .firstOrNull;
  final anchors = current == null
      ? stops
      : [LatLng(current.lat!, current.lon!)];
  const distance = Distance();
  return (
    current,
    [
      for (final v in located)
        if ((trip.isEmpty || v.tripId != trip) &&
            anchors.any((p) => distance(p, LatLng(v.lat!, v.lon!)) <= 800))
          v,
    ],
  );
}

class _TripDetailsScreenState extends State<TripDetailsScreen> {
  List<TripStop>? _stops;
  List<ShapePoint> _shape = [];
  Object? _error;
  LatLng? _vehiclePos;
  Vehicle? _vehicle;
  List<Vehicle> _nearby = [];
  final _mapRevision = ValueNotifier<int>(0);
  bool _fetching = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _loadVehicle());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _mapRevision.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final res = await ApiClient.get('/api/bus-position', {
        'tripId': widget.tripId,
      });
      if (res is Map && res['stops'] is List) {
        _stops = [for (final s in (res['stops'] as List)) TripStop.fromJson(s)];
        _shape = [
          for (final p in ((res['shape'] as List?) ?? []))
            ShapePoint.fromJson(p),
        ];
      } else {
        throw ApiException(
          res is Map ? '${res['error'] ?? 'Corsa non trovata'}' : 'Errore',
        );
      }
      await _loadVehicle();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadVehicle() async {
    if (_fetching || !mounted) return;
    _fetching = true;
    try {
      final rt = await ApiClient.get('/api/realtime/vehicles', {
        'service': 'automobilistico',
        // The trip filter excludes passing buses. Filter positions locally.
      });
      final vehicles = [
        for (final v in ((rt as Map)['vehicles'] as List? ?? []))
          if (v is Map) Vehicle.fromJson(Map<String, dynamic>.from(v)),
      ];
      if (!mounted) return;
      final stops = [
        for (final s in _stops ?? <TripStop>[])
          if (s.lat != null && s.lng != null) LatLng(s.lat!, s.lng!),
      ];
      final (current, passing) = tripVehicles(vehicles, widget.tripId, stops);
      setState(() {
        _vehicle = current;
        _vehiclePos = current == null
            ? null
            : LatLng(current.lat!, current.lon!);
        _nearby = passing;
      });
      _mapRevision.value++;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _vehicle = null;
        _vehiclePos = null;
        _nearby = [];
      });
      _mapRevision.value++;
    } finally {
      _fetching = false;
    }
  }

  Future<void> _alight(int index) async {
    final l = context.l10n;
    final stop = _stops![index];
    final lead =
        int.tryParse(await Storage.getString('alight_lead') ?? '') ?? 1;
    if (!mounted) return;
    final prior = _stops![(index - lead).clamp(0, index)];
    final clock = prior.arrivalTime ?? prior.departureTime ?? prior.time;
    var text = l.alertError;
    try {
      await NotificationsService.init();
      final now = tz.TZDateTime.now(tz.getLocation('Europe/Rome'));
      final minutes = clockMinutes(clock!);
      var at = tz.TZDateTime(
        now.location,
        now.year,
        now.month,
        now.day,
        (minutes ~/ 60) % 24,
        minutes % 60,
      ).add(Duration(seconds: _vehicle?.delaySeconds ?? 0));
      if (at.difference(now).inHours < -12) {
        at = tz.TZDateTime(
          now.location,
          at.year,
          at.month,
          at.day + 1,
          at.hour,
          at.minute,
        );
      }
      if (at.isAfter(now) && at.difference(now) <= const Duration(hours: 4)) {
        final title = '${l.rideExit} ${stop.name}';
        final line = widget.line ?? _vehicle?.shortName ?? '';
        final summary =
            '$title · $line · ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
        await NotificationsService.scheduleTrip(
          [at],
          false,
          title,
          '$line · ${l.ridePlan}',
          summary,
          ride: {
            'trip': widget.tripId,
            'stop': stop.id,
            'sequence': stop.seq,
            'name': stop.name,
            'lead': lead,
            'expires': now.millisecondsSinceEpoch ~/ 1000 + 14400,
          },
        );
        text = kIsWeb && !NotificationsService.background.value
            ? l.browserAlerts
            : l.alertSaved;
      } else {
        text = l.outsideRide;
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  /// Index of the next stop the vehicle will reach (with delay).
  int? _nextStopIndex() {
    if (_stops == null || _stops!.isEmpty) return null;
    final now = DateTime.now();
    final nowSec = now.hour * 3600 + now.minute * 60 + now.second;
    final delay = _vehicle?.delaySeconds ?? 0;
    final virtualNow = nowSec - delay;
    for (var i = 0; i < _stops!.length - 1; i++) {
      var a = timeToSec(_stops![i].arrivalTime ?? _stops![i].time);
      var b = timeToSec(_stops![i + 1].arrivalTime ?? _stops![i + 1].time);
      if (b < a) b += 86400;
      if (virtualNow <= a || (virtualNow >= a && virtualNow <= b)) {
        return virtualNow <= a ? i : i + 1;
      }
    }
    if (virtualNow < timeToSec(_stops!.last.arrivalTime ?? _stops!.last.time)) {
      return _stops!.length - 1;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final nextIdx = _nextStopIndex();
    final line = widget.line ?? _vehicle?.shortName ?? '';
    final headsign = widget.dest ?? _vehicle?.headsign ?? '';

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: AppHeader(
              showBack: true,
              title: headsign.isEmpty
                  ? context.l10n.tripDetail
                  : context.l10n.directionTo(headsign),
              subtitle: _subtitle(),
              brand: line.isEmpty ? null : null,
              actions: [
                if (line.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 0),
                    child: FutureBuilder<(Color, Color)>(
                      future: LineColors.badge('bus', line),
                      builder: (context, snap) {
                        final (bg, fg) =
                            snap.data ?? LineColors.fallbackBadge(line);
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: LineBadge(
                            label: line,
                            color: bg,
                            textColor: fg,
                            large: true,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (_error != null)
            SliverFillRemaining(
              child: ErrorView(error: _error!, onRetry: _load),
            )
          else if (_stops == null)
            const SliverFillRemaining(child: LoadingView())
          else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_vehicle != null) _vehicleInfo(context, nextIdx),
                    SectionTitle(context.l10n.stopsTitleCount(_stops!.length)),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => _StopRow(
                    stop: _stops![i],
                    onAlert: i == 0 || nextIdx != null && i <= nextIdx
                        ? null
                        : () => _alight(i),
                    isFirst: i == 0,
                    isLast: i == _stops!.length - 1,
                    passed: nextIdx != null && i < nextIdx,
                    isNext: nextIdx != null && i == nextIdx,
                  ),
                  childCount: _stops!.length,
                ),
              ),
            ),
          ],
        ],
      ),
      floatingActionButton: _stops != null ? _MapFab(onTap: _openMap) : null,
    );
  }

  String _subtitle() {
    final v = _vehicle;
    if (v == null || !v.isRealtime) return widget.time ?? '';
    final delayMin = (v.delaySeconds / 60).round();
    final delayText = delayMin > 0
        ? context.l10n.delayLate(delayMin)
        : delayMin < 0
        ? context.l10n.delayEarly(-delayMin)
        : context.l10n.onTime;
    return '${widget.time ?? ''} $delayText';
  }

  Widget _vehicleInfo(BuildContext context, int? nextIdx) {
    String countdown = '';
    if (nextIdx != null) {
      final t = _stops![nextIdx].arrivalTime ?? _stops![nextIdx].time;
      final sec =
          timeToSec(t) +
          (_vehicle?.delaySeconds ?? 0) -
          (DateTime.now().hour * 3600 +
              DateTime.now().minute * 60 +
              DateTime.now().second);
      final min = (sec / 60).round();
      countdown = min > 0
          ? context.l10n.nextStopIn(_stops![nextIdx].name, min)
          : context.l10n.nextStopNow(_stops![nextIdx].name);
    }
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(Icons.gps_fixed, color: context.green),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              countdown.isEmpty ? context.l10n.realtimeActive : countdown,
              style: TextStyle(color: context.ink, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  void _openMap() {
    final points = _shape.isNotEmpty
        ? _shape.map((p) => LatLng(p.lat, p.lng)).toList()
        : [
            for (final s in _stops ?? <TripStop>[])
              if (s.lat != null && s.lng != null) LatLng(s.lat!, s.lng!),
          ];
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'mappa',
      pageBuilder: (ctx, _, _) => ValueListenableBuilder<int>(
        valueListenable: _mapRevision,
        builder: (ctx, _, _) => Material(
          child: SafeArea(
            child: Stack(
              children: [
                FlutterMap(
                  options: MapOptions(
                    backgroundColor: context.surface,
                    initialCameraFit: points.length > 1
                        ? CameraFit.bounds(
                            bounds: LatLngBounds.fromPoints(points),
                            padding: const EdgeInsets.all(40),
                          )
                        : null,
                    initialCenter:
                        _vehiclePos ??
                        (points.isNotEmpty
                            ? points.first
                            : const LatLng(45.485, 12.245)),
                    initialZoom: 13,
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
                          Polyline(
                            points: points,
                            color: ctx.blue,
                            strokeWidth: 4,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        for (var i = 0; i < (_stops?.length ?? 0); i++)
                          if (_stops![i].lat != null && _stops![i].lng != null)
                            Marker(
                              point: LatLng(_stops![i].lat!, _stops![i].lng!),
                              width: 10,
                              height: 10,
                              child: Container(
                                decoration: BoxDecoration(
                                  color:
                                      _nextStopIndex() != null &&
                                          i < _nextStopIndex()!
                                      ? ctx.muted
                                      : ctx.surface,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: ctx.blue, width: 2),
                                ),
                              ),
                            ),
                        for (final v in _nearby)
                          if (v.lat != null)
                            Marker(
                              point: LatLng(v.lat!, v.lon!),
                              width: 24,
                              height: 24,
                              child: Tooltip(
                                message: [
                                  v.shortName,
                                  v.headsign,
                                  v.vehicleId,
                                ].where((s) => s.isNotEmpty).join(' · '),
                                child: VehicleBadge(vehicle: v),
                              ),
                            ),
                        if (_vehiclePos != null)
                          Marker(
                            point: _vehiclePos!,
                            width: 32,
                            height: 32,
                            child: VehicleBadge(
                              vehicle: _vehicle!,
                              selected: true,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: Material(
                    color: ctx.surface,
                    shape: const CircleBorder(),
                    child: IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MapFab extends StatelessWidget {
  final VoidCallback onTap;
  const _MapFab({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      heroTag: 'trip-map-fab',
      onPressed: onTap,
      backgroundColor: context.greenDark,
      shape: const CircleBorder(),
      child: const Icon(Icons.map_outlined, color: Colors.white),
    );
  }
}

class _StopRow extends StatelessWidget {
  final TripStop stop;
  final bool isFirst;
  final bool isLast;
  final bool passed;
  final bool isNext;

  final VoidCallback? onAlert;
  const _StopRow({
    required this.onAlert,
    required this.stop,
    required this.isFirst,
    required this.isLast,
    required this.passed,
    required this.isNext,
  });

  @override
  Widget build(BuildContext context) {
    final time = stop.departureTime ?? stop.arrivalTime ?? stop.time ?? '';
    final label = time.length >= 5 ? time.substring(0, 5) : time;
    return TimelineRow(
      node: true,
      first: isFirst,
      last: isLast,
      passed: passed,
      highlight: isNext,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stop.name,
                  style: TextStyle(
                    color: passed ? context.muted : context.ink,
                    fontSize: 16,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (label.isNotEmpty) label,
                    if (passed) context.l10n.passed,
                    if (isNext) context.l10n.nextStopLabel,
                  ].join(' · '),
                  style: TextStyle(
                    color: isNext ? context.blue : context.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (onAlert != null)
            IconButton(
              icon: const Icon(Icons.notifications_none),
              tooltip: context.l10n.alightAlert,
              onPressed: onAlert,
            ),
        ],
      ),
    );
  }
}
