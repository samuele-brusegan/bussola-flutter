import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api/api_client.dart';
import '../l10n/l10n_ext.dart';
import '../models/models.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/timeline_row.dart';
import '../widgets/app_header.dart';
import '../widgets/cards.dart';
import '../widgets/line_badge.dart';
import 'route_details_screen.dart';
import '../widgets/trip_alert.dart';

/// Port of `/route-results` (routeResults.js): andata/ritorno tabs,
/// compare mode, details modal, realtime enrich, "(N min da ora)".
List<PlannedRoute> orderRoutes(
  List<PlannedRoute> routes,
  TimeOfDay start, {
  required bool fewerChanges,
}) {
  final minutes = start.hour * 60 + start.minute;
  int arrival(PlannedRoute r) {
    try {
      final time = clockMinutes(r.arrivalTime);
      return time < minutes ? time + 1440 : time;
    } catch (_) {
      return 99999;
    }
  }

  int changes(PlannedRoute r) =>
      r.legs.where((leg) => leg.type != 'walking').length.clamp(1, 999);
  final ranked = routes.indexed.toList()
    ..sort((a, b) {
      if (fewerChanges) {
        final c = changes(a.$2).compareTo(changes(b.$2));
        if (c != 0) return c;
      }
      final c = arrival(a.$2).compareTo(arrival(b.$2));
      return c == 0 ? a.$1.compareTo(b.$1) : c;
    });
  return ranked.map((item) => item.$2).toList();
}

/// The server accepts departure times only. Probe earlier windows until
/// a feasible journey is found, then move closer to the requested arrival.
Future<List<PlannedRoute>> routesByArrival(
  TimeOfDay limit,
  Future<List<PlannedRoute>> Function(TimeOfDay) fetch,
) async {
  final end = limit.hour * 60 + limit.minute;
  final found = <String, PlannedRoute>{};
  int low = 0, high = end, start = (end - 60).clamp(0, end);
  for (var i = 0; i < 4; i++) {
    final rows = await fetch(TimeOfDay(hour: start ~/ 60, minute: start % 60));
    var feasible = false;
    for (final r in rows) {
      final dep = clockMinutes(r.departureTime),
          arr = clockMinutes(r.arrivalTime);
      if (dep < start ||
          arr < dep ||
          arr > end ||
          (int.tryParse('${r.raw["day_offset"]}') ?? 0) > 0) {
        continue;
      }
      feasible = true;
      found['${r.departureTime}/${r.arrivalTime}/${r.legs.map((l) => l.line).join(",")}'] =
          r;
      if (dep >= low) low = dep + 1;
    }
    if (feasible) {
      if (low >= high) break;
      start = (low + high) ~/ 2;
    } else {
      high = start;
      if (high <= low) break;
      start = found.isEmpty
          ? (start - 60 * (1 << i)).clamp(0, end)
          : (low + high) ~/ 2;
    }
  }
  return found.values.toList()..sort(
    (a, b) =>
        clockMinutes(b.departureTime).compareTo(clockMinutes(a.departureTime)),
  );
}

class RouteResultsScreen extends StatefulWidget {
  final Map<String, dynamic> origin;
  final Map<String, dynamic> destination;
  final DateTime date;
  final TimeOfDay time;
  final String optimize;
  final TimeOfDay? returnTime;
  final TimeOfDay? deadline;
  final bool arrivalOnly;

  const RouteResultsScreen({
    super.key,
    required this.origin,
    required this.destination,
    required this.date,
    required this.time,
    required this.optimize,
    this.returnTime,
    this.deadline,
    this.arrivalOnly = false,
  });

  @override
  State<RouteResultsScreen> createState() => _RouteResultsScreenState();
}

class _RouteResultsScreenState extends State<RouteResultsScreen> {
  List<PlannedRoute>? _routes;
  List<PlannedRoute>? _returnRoutes;
  Object? _error, _returnError;
  int _sort = 0;
  void _resetComparison() {
    _compareSelection.clear();
    _comparing = false;
  }

  bool _returnTab = false;
  final _deadlines = <bool, TimeOfDay>{};
  int? margin(PlannedRoute route) {
    final limit = _deadlines[_returnTab];
    if (limit == null) return null;
    try {
      return arrivalMargin(route.arrivalTime, limit);
    } on FormatException {
      return null;
    } on RangeError {
      return null;
    }
  }

  bool _comparing = false;
  final Set<int> _compareSelection = {};
  Map<String, Map<String, dynamic>> _vehicleByTrip = {};

  @override
  void initState() {
    super.initState();
    if (widget.deadline != null) _deadlines[false] = widget.deadline!;
    _load();
    if (widget.returnTime != null) _loadReturn();
  }

  String _hhmm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _apiValue(Map<String, dynamic> p) =>
      p['type'] == 'stop' && p['id'] != null
      ? '${p['id']}'.split('-').first
      : '${p['lat']},${p['lng']}';

  Future<List<PlannedRoute>?> _plan(
    String from,
    String to,
    String date,
    String time, {
    String? fromService,
    String? toService,
  }) async {
    final res = await ApiClient.get('/api/plan-route', {
      'from': from,
      'to': to,
      'date': date,
      'time': time,
      'optimize': widget.optimize,
      if (fromService == 'navigation') 'from_service': 'navigation',
      if (toService == 'navigation') 'to_service': 'navigation',
    });
    if (res is Map && res['success'] == true) {
      return [
        for (final r in (res['routes'] as List? ?? []))
          PlannedRoute.fromJson(r),
      ];
    }
    throw ApiException(res is Map ? '${res['error'] ?? 'Errore'}' : 'Errore');
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      Future<List<PlannedRoute>> fetch(TimeOfDay at) async =>
          await _plan(
            _apiValue(widget.origin),
            _apiValue(widget.destination),
            DateFormat('yyyy-MM-dd').format(widget.date),
            _hhmm(at),
            fromService: '${widget.origin['service']}',
            toService: '${widget.destination['service']}',
          ) ??
          [];
      final routes = widget.arrivalOnly
          ? await routesByArrival(widget.time, fetch)
          : await fetch(widget.time);
      if (!mounted) return;
      setState(() {
        _routes = routes;
        if (!_returnTab) _resetComparison();
      });
      _enrichRealtime(routes);
      Storage.setJson(Storage.routeResultsCache, {
        'routes': [for (final r in routes) r.raw],
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadReturn() async {
    setState(() => _returnError = null);
    try {
      final routes = await _plan(
        _apiValue(widget.destination),
        _apiValue(widget.origin),
        DateFormat('yyyy-MM-dd').format(widget.date),
        _hhmm(widget.returnTime!),
        fromService: '${widget.destination['service']}',
        toService: '${widget.origin['service']}',
      );
      if (!mounted) return;
      setState(() {
        _returnRoutes = routes;
        if (_returnTab) _resetComparison();
      });
      _enrichRealtime(routes ?? []);
    } catch (e) {
      if (mounted) setState(() => _returnError = e);
    }
  }

  /// Realtime vehicle position per transit-leg trip_id.
  Future<void> _enrichRealtime(List<PlannedRoute> routes) async {
    final ids = <String>{
      for (final r in routes)
        for (final l in r.legs)
          if (l.type != 'walking' && l.tripId.isNotEmpty) l.tripId,
    };
    if (ids.isEmpty) return;
    for (final service in ['automobilistico', 'navigation']) {
      try {
        final res = await ApiClient.get('/api/realtime/vehicles', {
          'service': service,
          'tripIds': ids.join(','),
        });
        if (!mounted) return;
        final map = <String, Map<String, dynamic>>{..._vehicleByTrip};
        for (final v in ((res as Map)['vehicles'] as List? ?? [])) {
          if (v is Map) {
            map['${v['trip_id']}'] = Map<String, dynamic>.from(v);
          }
        }
        setState(() => _vehicleByTrip = map);
      } catch (_) {}
    }
  }

  String _short(String t) => t.length >= 5 ? t.substring(0, 5) : t;

  DateTime _departureDay(PlannedRoute r) {
    final requested = _returnTab ? widget.returnTime! : widget.time;
    final offset = int.tryParse('${r.raw['day_offset']}') ?? 0;
    if (offset > 0 &&
        r.departureTime.contains(':') &&
        clockMinutes(r.departureTime) <
            requested.hour * 60 + requested.minute) {
      return DateTime(widget.date.year, widget.date.month, widget.date.day + 1);
    }
    return widget.date;
  }

  String _inMinutes(PlannedRoute r) {
    final parts = r.departureTime.split(':');
    if (parts.length < 2) return '';
    final now = DateTime.now();
    final day = _departureDay(r);
    final dep = DateTime(
      day.year,
      day.month,
      day.day,
      int.tryParse(parts[0]) ?? 0,
      int.tryParse(parts[1]) ?? 0,
    );
    final diff = dep.difference(now).inMinutes;
    if (diff < 0) return '';
    return context.l10n.minFromNow(diff);
  }

  List<PlannedRoute>? get _current {
    final source = _returnTab ? _returnRoutes : _routes;
    if (source == null || _sort == 0) return source;
    final start = _returnTab ? widget.returnTime! : widget.time;
    return orderRoutes(source, start, fewerChanges: _sort == 2);
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat.yMd(Localizations.localeOf(context).toLanguageTag());
    final routes = _current;
    final error = _returnTab ? _returnError : _error;
    final reload = _returnTab ? _loadReturn : _load;
    final from = _returnTab ? widget.destination : widget.origin;
    final to = _returnTab ? widget.origin : widget.destination;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: reload,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: AppHeader(
                showBack: true,
                title: context.l10n.travelSolutions,
                subtitle:
                    '${from['name']} → ${to['name']}\n${df.format(widget.date)} · ${widget.arrivalOnly && !_returnTab ? context.l10n.arriveBy : ''} ${_hhmm(_returnTab ? widget.returnTime! : widget.time)}',
              ),
            ),
            if (!widget.arrivalOnly || _returnTab)
              SliverToBoxAdapter(
                child: ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: Text(context.l10n.arriveBy),
                  subtitle: Text(
                    _deadlines[_returnTab]?.format(context) ?? '—',
                  ),
                  trailing: _deadlines[_returnTab] == null
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () =>
                              setState(() => _deadlines.remove(_returnTab)),
                        ),
                  onTap: () async {
                    final time = await showTimePicker(
                      context: context,
                      initialTime:
                          _deadlines[_returnTab] ??
                          (_returnTab ? widget.returnTime! : widget.time),
                    );
                    if (mounted && time != null) {
                      setState(() => _deadlines[_returnTab] = time);
                    }
                  },
                ),
              ),
            if (widget.returnTime != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Row(
                    children: [
                      for (final (v, label) in [
                        (false, context.l10n.outbound),
                        (true, context.l10n.returnTab),
                      ])
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _returnTab = v;
                              _resetComparison();
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              margin: EdgeInsets.only(right: v ? 0 : 8),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: _returnTab == v
                                    ? context.blue
                                    : context.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _returnTab == v
                                      ? context.blue
                                      : context.border,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    color: _returnTab == v
                                        ? Colors.white
                                        : context.ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (routes != null && routes.length > 1)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final (i, label) in [
                        context.l10n.routeDefault,
                        context.l10n.earliestArrival,
                        context.l10n.fewestChanges,
                      ].indexed)
                        ChoiceChip(
                          label: Text(label),
                          selected: _sort == i,
                          onSelected: (_) => setState(() {
                            _sort = i;
                            _resetComparison();
                          }),
                        ),
                    ],
                  ),
                ),
              ),
            if (error != null)
              SliverFillRemaining(
                child: ErrorView(error: error, onRetry: reload),
              )
            else if (routes == null)
              SliverFillRemaining(
                child: LoadingView(message: context.l10n.searchingRoutes),
              )
            else if (routes.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.block, size: 44, color: context.muted),
                        const SizedBox(height: 12),
                        Text(
                          context.l10n.noRouteFound,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(context.l10n.back),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _RouteCard(
                      route: routes[i],
                      index: i,
                      margin: margin(routes[i]),
                      short: _short,
                      inMinutes: _inMinutes(routes[i]),
                      comparing: _comparing,
                      selected: _compareSelection.contains(i),
                      onCompareToggle: () => setState(() {
                        _compareSelection.contains(i)
                            ? _compareSelection.remove(i)
                            : _compareSelection.add(i);
                      }),
                      onDetails: () => _showDetails(routes[i]),
                      onSelect: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RouteDetailsScreen(
                            route: routes[i],
                            day: _departureDay(routes[i]),
                            origin: _returnTab
                                ? widget.destination
                                : widget.origin,
                            destination: _returnTab
                                ? widget.origin
                                : widget.destination,
                          ),
                        ),
                      ),
                      vehicleByTrip: _vehicleByTrip,
                    ),
                    childCount: routes.length,
                  ),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: routes != null && routes.length > 1
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: _comparing
                    ? Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => setState(() {
                                _comparing = false;
                                _compareSelection.clear();
                              }),
                              child: Text(context.l10n.cancel),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: FilledButton(
                              onPressed: _compareSelection.length >= 2
                                  ? _showCompare
                                  : null,
                              child: Text(context.l10n.compareRoutes),
                            ),
                          ),
                        ],
                      )
                    : OutlinedButton.icon(
                        onPressed: () => setState(() => _comparing = true),
                        icon: const Icon(Icons.compare_arrows),
                        label: Text(context.l10n.compare),
                      ),
              ),
            )
          : null,
    );
  }

  void _showDetails(PlannedRoute route) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.82,
        builder: (_, scroll) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_short(route.departureTime)} → ${_short(route.arrivalTime)} · ${route.duration} min',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: RouteTimeline(
                  route: route,
                  short: _short,
                  showSummary: false,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showCompare() {
    final selected = _compareSelection.map((i) => _current![i]).toList();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        builder: (_, scroll) => SingleChildScrollView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Align(
                alignment: Alignment.centerRight,
                child: CloseButton(),
              ),
              Text(
                ctx.l10n.compareRoutes,
                style: TextStyle(
                  color: ctx.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < selected.length; i++) ...[
                Text(
                  ctx.l10n.solutionN(_compareSelection.elementAt(i) + 1),
                  style: TextStyle(
                    color: ctx.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
                RouteTimeline(route: selected[i], short: _short),
                const SizedBox(height: 16),
              ],
              AppCard(
                child: Column(
                  children: [
                    for (final r in selected)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_short(r.departureTime)} → ${_short(r.arrivalTime)}',
                                style: TextStyle(
                                  color: ctx.ink,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '${r.duration} min',
                              style: TextStyle(color: ctx.ink),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              ctx.l10n.transfersCount(
                                r.legs
                                        .where((l) => l.type != 'walking')
                                        .length -
                                    1,
                              ),
                              style: TextStyle(color: ctx.muted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Complete legs timeline (shared by details modal + route-details page).
class RouteTimeline extends StatelessWidget {
  final PlannedRoute route;
  final String Function(String) short;
  final bool showSummary;
  const RouteTimeline({
    super.key,
    required this.route,
    required this.short,
    this.showSummary = true,
  });

  int gap(int i) {
    if (i == 0) return 0;
    try {
      final prev = clockMinutes(route.legs[i - 1].arrival);
      final next = clockMinutes(route.legs[i].departure);
      final wait = (next - prev) % 1440;
      return wait <= route.duration ? wait : 0;
    } catch (_) {
      return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showSummary)
          Text(
            '${short(route.departureTime)} → ${short(route.arrivalTime)} · ${route.duration} min',
            style: TextStyle(
              color: context.ink,
              fontWeight: FontWeight.w800,
              fontSize: 17,
            ),
          ),
        if (showSummary) const SizedBox(height: 12),
        for (var i = 0; i < route.legs.length; i++) ...[
          if (gap(i) case final wait when wait > 0)
            TimelineRow(
              paddingBottom: 14,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.surface2,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.schedule, size: 16, color: context.muted),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${context.l10n.routeWait} · $wait min',
                          style: TextStyle(
                            color: context.ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          _TimelineLeg(
            leg: route.legs[i],
            isFirst: i == 0,
            isLast: i == route.legs.length - 1,
            short: short,
          ),
        ],
      ],
    );
  }
}

class _TimelineLeg extends StatelessWidget {
  final bool isFirst;
  final RouteLeg leg;
  final bool isLast;
  final String Function(String) short;
  const _TimelineLeg({
    required this.isFirst,
    required this.leg,
    required this.isLast,
    required this.short,
  });

  @override
  Widget build(BuildContext context) {
    final walking = leg.type == 'walking';
    final distance = leg.raw['distance']?.toString();
    final stopsCount = leg.raw['stops_count'];
    return TimelineRow(
      node: true,
      first: isFirst,
      last: isLast,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (walking)
                Icon(Icons.directions_walk, color: context.muted, size: 20)
              else
                LineBadge(
                  label: leg.line.isEmpty ? '?' : leg.line,
                  color: leg.color,
                  textColor: leg.textColor,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  walking
                      ? '${context.l10n.walk}${distance != null ? ' ${context.l10n.walkFor(distance)}' : ''}${leg.raw['duration'] != null ? ' (${leg.raw['duration']} min)' : ''}'
                      : '${leg.headsign.isEmpty ? leg.toName : leg.headsign}${stopsCount != null ? context.l10n.stopsCount(int.tryParse('$stopsCount') ?? 0) : ''}',
                  style: TextStyle(
                    color: context.ink,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final (time, name) in [
            (leg.departure, leg.fromName),
            (leg.arrival, leg.toName),
          ])
            if (time.isNotEmpty || name.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 56,
                      child: Text(
                        short(time),
                        style: TextStyle(
                          fontSize: 13,
                          color: context.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        name,
                        style: TextStyle(color: context.muted, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  final PlannedRoute route;
  final int index;
  final String Function(String) short;
  final String inMinutes;
  final bool comparing;
  final bool selected;
  final VoidCallback onCompareToggle;
  final VoidCallback onDetails;
  final VoidCallback onSelect;
  final Map<String, Map<String, dynamic>> vehicleByTrip;

  final int? margin;
  const _RouteCard({
    required this.margin,
    required this.route,
    required this.index,
    required this.short,
    required this.inMinutes,
    required this.comparing,
    required this.selected,
    required this.onCompareToggle,
    required this.onDetails,
    required this.onSelect,
    required this.vehicleByTrip,
  });

  @override
  Widget build(BuildContext context) {
    final transitLegs = route.legs.where((l) => l.type != 'walking').toList();
    final transfers = transitLegs.isEmpty ? 0 : transitLegs.length - 1;

    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      onTap: comparing ? onCompareToggle : onSelect,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (margin != null)
            Text(
              '${margin! < 0 ? context.l10n.lateTime : context.l10n.spareTime} · ${margin!.abs()} min',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: margin! < 5
                    ? Theme.of(context).colorScheme.error
                    : context.green,
              ),
            ),
          Row(
            children: [
              if (comparing)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    color: selected ? context.green : context.muted,
                  ),
                ),
              SectionLabel(context.l10n.solutionN(index + 1)),
              const Spacer(),
              Text(
                '${route.duration} min',
                style: TextStyle(
                  color: context.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                short(route.departureTime),
                style: TextStyle(
                  color: context.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_forward,
                  size: 18,
                  color: context.muted,
                ),
              ),
              Text(
                short(route.arrivalTime),
                style: TextStyle(
                  color: context.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    context.l10n.transfersCount(transfers),
                    style: TextStyle(color: context.muted, fontSize: 13),
                  ),
                  if (inMinutes.isNotEmpty)
                    Text(
                      inMinutes,
                      style: TextStyle(color: context.muted, fontSize: 12),
                    ),
                ],
              ),
            ],
          ),
          if (transitLegs.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final leg in route.legs)
                  if (leg.type == 'walking')
                    Icon(Icons.directions_walk, size: 20, color: context.muted)
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LineBadge(
                          label: leg.line.isEmpty ? '?' : leg.line,
                          color: leg.color,
                          textColor: leg.textColor,
                        ),
                        if (vehicleByTrip[leg.tripId]?['vehicle_position'] !=
                            null)
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Icon(
                              Icons.gps_fixed,
                              size: 12,
                              color: context.green,
                            ),
                          ),
                      ],
                    ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onDetails,
                child: Text(context.l10n.details),
              ),
              const SizedBox(width: 8),
              Text(
                context.l10n.selectArrow,
                style: TextStyle(
                  color: context.blue,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
