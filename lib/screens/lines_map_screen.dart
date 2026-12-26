import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:intl/intl.dart';
import 'package:collection/collection.dart';

import '../widgets/map_history.dart';
import '../widgets/route_lanes.dart';
import '../widgets/line_browser.dart';
import '../api/api_client.dart';
import '../l10n/l10n_ext.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/cards.dart';
import '../widgets/map_header.dart';
import '../widgets/service_switch.dart';

// The uncached bus endpoint supplies a bounded network overview.

String _hex(Color color) =>
    color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);

int? _groupNumber(Map row) {
  final value = row['group_number'];
  if (value is num) return value.toInt();
  return int.tryParse('$value');
}

bool _validColor(Map row) =>
    RegExp(r'^#?[0-9a-fA-F]{6}$')
        .hasMatch('${row['route_color'] ?? ''}'.trim());

String lineMapColor(
  Map row,
  String service,
  String name, {
  int? fallbackGroup,
}) {
  final rowService = '${row['service'] ?? ''}';
  final rowMode = '${row['mode'] ?? ''}';
  final isBus =
      rowService == 'automobilistico' ||
      rowMode == 'bus' ||
      (rowService.isEmpty && rowMode.isEmpty && service == 'automobilistico');
  if (isBus) return _hex(networkColor(name));
  if (_validColor(row)) return '${row['route_color']}'.trim();
  final group = _groupNumber(row) ?? fallbackGroup;
  final fallback = group != null
      ? Color(
          0xff000000 |
              networkLineColors[(group - 1) % networkLineColors.length],
        )
      : networkColor(name);
  return _hex(fallback);
}

class LinesMapScreen extends StatefulWidget {
  final VoidCallback? onSwitch;
  const LinesMapScreen({super.key, this.onSwitch});

  @override
  State<LinesMapScreen> createState() => _LinesMapScreenState();
}

class _LinesMapScreenState extends State<LinesMapScreen> {
  List<LineShape>? _lines;
  Object? _error;
  bool _loading = true;

  String _mode = 'both'; // 'both' | 'automobilistico' | 'navigation'
  String _filterMode = 'line'; // 'line' | 'trips'
  String _query = '';
  bool _showStops = false;
  bool _filtersOpen = false;

  final _queryCtl = TextEditingController();
  final _mapController = MapController();
  String _formMode = 'line';
  bool _formStops = false;

  int _loadToken = 0;
  bool _weekly = false;
  final _overview = <String, List>{};
  final _catalog = <String, List<String>>{};
  final _weekCache = <String, Map<String, Set<String>>>{};
  Map<String, Set<String>> _days = {};
  String? _focused;
  final _paths = Expando<String>();
  String pathKey(LineShape line) => _paths[line] ??=
      '${line.routeId}:${line.path.map((s) => s.id).join(",")}:${line.shape.map((p) => "${p.lat}/${p.lng}").join(",")}';

  @override
  void dispose() {
    _queryCtl.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Iterable<LineShape> get _visibleLines => (_lines ?? const <LineShape>[])
      .where((l) => _focused == null || pathKey(l) == _focused);

  List<LatLng> _linePoints(Iterable<LineShape> lines) => [
    for (final l in lines)
      if (l.shape.length > 1)
        ...l.shape.map((p) => LatLng(p.lat, p.lng))
      else
        ...l.path
            .where((s) => s.lat != null && s.lng != null)
            .map((s) => LatLng(s.lat!, s.lng!)),
  ];

  void _fitVisiblePaths() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final points = _linePoints(_visibleLines);
      if (points.isEmpty) return;
      if (points.length == 1) {
        _mapController.move(points.first, 13);
        return;
      }
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: const EdgeInsets.all(32),
        ),
      );
    });
  }

  Future<Map<String, Set<String>>> _week(
    String service,
    String line,
    int token,
  ) async {
    final now = DateTime.now();
    final locale = Localizations.localeOf(context).languageCode;
    final key = '$service/$line/${DateFormat('yyyyMMdd').format(now)}';
    if (_weekCache.containsKey(key)) return _weekCache[key]!;
    final unique = <String, String>{}, dates = <String, Set<String>>{};
    for (var i = 0; i < 7; i++) {
      if (!mounted || token != _loadToken) return {};
      final day = DateTime(now.year, now.month, now.day + i);
      final res = await ApiClient.get('/api/line-variants', {
        'service': service,
        'line': line,
        'day': DateFormat('EEEE', 'en').format(day).toLowerCase(),
        'date': DateFormat('yyyy-MM-dd').format(day),
      });
      for (final item in res['variants'] as List? ?? []) {
        final v = LineVariant.fromJson(item);
        if (v.tripId == null) continue;
        final id = unique.putIfAbsent(
          '${v.shapeId}:${v.stops.map((s) => s.id).join(",")}',
          () => v.tripId!,
        );
        dates.putIfAbsent(id, () => {}).add(DateFormat.E(locale).format(day));
      }
    }
    return _weekCache[key] = dates;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<String> get _queryValues => [
    ...{
      for (final v in _query.split(RegExp(r'[,;\n]+')))
        if (v.trim().isNotEmpty) v.trim(),
    },
  ];

  List<String> get _activeServices =>
      _mode == 'both' ? const ['automobilistico', 'navigation'] : [_mode];

  Future<void> _load() async {
    final token = ++_loadToken;
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final values = _queryValues;
      final out = <LineShape>[];
      final days = <String, Set<String>>{};
      for (final service in _activeServices) {
        if (!mounted || token != _loadToken) return;
        if (!_catalog.containsKey(service)) {
          final res = await ApiClient.get('/api/line-catalog', {
            'service': service,
            'all': '1',
          });
          _catalog[service] = [
            for (final row in res['lines']) row['line'].toString(),
          ]..sort(compareLines);
        }

        final requests = <Map<String, String>>[];
        if (values.isEmpty || _filterMode == 'exclude') {
          requests.add({
            'service': service,
            if (service == 'navigation' && !_showStops) 'cache': '1',
          });
        } else if (_filterMode == 'trips') {
          requests.add({'service': service, 'tripIds': values.join(',')});
        } else {
          for (final value in values) {
            final line = value.toUpperCase();
            if (!_catalog[service]!.contains(line) &&
                _activeServices.length > 1 &&
                _catalog.values.any((c) => c.contains(line))) {
              continue;
            }
            requests.add({'service': service, 'line': line});
            if (_weekly) {
              final week = await _week(service, line, token);
              days.addAll(week);
              for (final batch in week.keys.toList().slices(25)) {
                requests.add({
                  'service': service,
                  'line': line,
                  'tripIds': batch.join(','),
                });
              }
            }
          }
        }
        for (final q in requests) {
          if (token != _loadToken || !mounted) return;
          final overview = values.isEmpty || _filterMode == 'exclude';
          final cacheKey = '$service:$_showStops';
          final res =
              (overview ? _overview[cacheKey] : null) ??
              await ApiClient.get('/api/lines-shapes', q);
          if (overview && res is List) {
            _overview[cacheKey] = res;
          }
          if (res is List) {
            for (final entry in res.indexed) {
              final row = entry.$2;
              final name = '${row['route_short_name'] ?? row['route_id']}';
              if (_filterMode == 'exclude' &&
                  values.any((q) => q.toUpperCase() == name.toUpperCase())) {
                continue;
              }
              out.add(
                LineShape.fromJson({
                  ...row,
                  'service': row['service'] ?? service,
                  'route_color': lineMapColor(
                    row,
                    service,
                    name,
                    fallbackGroup: overview ? null : entry.$1 + 1,
                  ),
                }),
              );
            }
          }
        }
      }
      final distinct = <String, LineShape>{};
      for (final line in out) {
        final key = pathKey(line);
        final existing = distinct[key];
        if (existing == null || existing.tripId == null) {
          distinct[key] = line;
        } else if (line.tripId != null) {
          days
              .putIfAbsent(existing.tripId!, () => {})
              .addAll(days[line.tripId] ?? {});
        }
      }

      if (token != _loadToken || !mounted) return;
      setState(() {
        _days = days;
        _focused = null;
        _lines = distinct.values.toList();
        _loading = false;
      });
      _fitVisiblePaths();
    } catch (e) {
      if (mounted && token == _loadToken) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  String get _summary {
    final values = _queryValues;
    final l10n = context.l10n;
    String base;
    if (_filterMode == 'trips' && values.isNotEmpty) {
      base = l10n.lmLineTripsCount(values.length);
    } else if (_filterMode == 'line' && values.isNotEmpty) {
      base = values.length == 1
          ? '${l10n.lmByLine} ${values.join(', ')}'
          : '${l10n.lmLinesLabel} ${values.join(', ')}';
    } else {
      base = values.isEmpty ? l10n.lmAllLines : '− ${values.join(", ")}';
    }
    return _showStops ? '$base · ${l10n.lmStopsSuffix}' : base;
  }

  int get _filterCount =>
      (_queryValues.isNotEmpty ? 1 : 0) + (_showStops ? 1 : 0);

  void _applyFilters() {
    setState(() {
      _filterMode = _formMode;
      _query = _queryCtl.text;
      _showStops = _formStops;
      _filtersOpen = false;
    });
    for (final q in _queryValues) {
      MapHistory.remember(_filterMode, q, service: _mode);
    }
    FocusScope.of(context).unfocus();
    _load();
  }

  void _resetFilters() {
    setState(() {
      _formMode = 'line';
      _queryCtl.text = '';
      _formStops = false;
      _filterMode = 'line';
      _query = '';
      _showStops = false;
      _filtersOpen = false;
    });
    _load();
  }

  Future<void> _setMode(String mode) async {
    setState(() => _mode = mode);

    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      body: Column(
        children: [
          MapHeader(lines: true, onSwitch: widget.onSwitch),
          const SizedBox(height: 8),
          // Toolbar: service switch + filter summary + filters button.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                ServiceSwitch(mode: _mode, onChanged: _setMode),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _summary,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _filtersOpen = !_filtersOpen;
                      if (_filtersOpen) {
                        _formMode = _queryValues.isEmpty
                            ? 'exclude'
                            : _filterMode;
                        _queryCtl.text = _query;
                        _formStops = _showStops;
                      }
                    });
                  },
                  icon: const Icon(Icons.tune, size: 18),
                  label: Text(
                    l10n.lmFilters +
                        (_filterCount > 0 ? ' ($_filterCount)' : ''),
                  ),
                ),
              ],
            ),
          ),
          if (_filtersOpen)
            Expanded(child: SingleChildScrollView(child: _filtersPanel()))
          else
            Expanded(
              child: _error != null
                  ? ErrorView(error: _error!, onRetry: _load)
                  : Stack(
                      children: [
                        _buildMap(),
                        if (!_loading &&
                            _queryValues.isNotEmpty &&
                            (_lines?.isEmpty ?? true))
                          Center(
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(l10n.noActiveVariants),
                              ),
                            ),
                          ),
                        if (_loading)
                          Container(
                            color: context.surface.withValues(alpha: 0.55),
                            child: const Center(
                              child: CircularProgressIndicator(),
                            ),
                          ),
                      ],
                    ),
            ),
          if (!_filtersOpen &&
              _queryValues.isNotEmpty &&
              _filterMode == 'line') ...[
            SwitchListTile(
              dense: true,
              title: Text(l10n.weekRoutes),
              value: _weekly,
              onChanged: (v) {
                _weekly = v;
                _load();
              },
            ),
            if (_weekly && _lines != null)
              SizedBox(
                height: 54,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final l in _lines!)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          selected: _focused == pathKey(l),
                          avatar: serviceBadge(
                            l.routeId.endsWith('_UN') ? 'navigation' : 'bus',
                            l.shortName,
                          ),
                          label: Text(
                            '${l.path.firstOrNull?.name ?? ""} → ${l.path.lastOrNull?.name ?? ""} ${_days[l.tripId]?.join(" ") ?? ""}',
                          ),
                          onSelected: (v) {
                            setState(() => _focused = v ? pathKey(l) : null);
                            _fitVisiblePaths();
                          },
                        ),
                      ),
                  ],
                ),
              ),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: context.surface,
              border: Border(top: BorderSide(color: context.border)),
            ),
            child: SafeArea(
              top: false,
              child: Text(
                _loading ? l10n.loading : l10n.pathsOnMap(_lines?.length ?? 0),
                style: TextStyle(color: context.muted, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filtersPanel() {
    final l10n = context.l10n;
    final trips = _formMode == 'trips';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.lmFilters,
                    style: TextStyle(
                      color: context.ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => setState(() => _filtersOpen = false),
                  child: Icon(Icons.close, size: 20, color: context.muted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SectionLabel(l10n.lmSearchBy),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: _formMode,
              decoration: const InputDecoration(isDense: true),
              items: [
                DropdownMenuItem(value: 'line', child: Text(l10n.lmByLine)),
                DropdownMenuItem(
                  value: 'exclude',
                  child: Text(
                    Localizations.localeOf(context).languageCode == 'it'
                        ? 'Nascondi linee'
                        : 'Hide lines',
                  ),
                ),
                DropdownMenuItem(value: 'trips', child: Text(l10n.lmByTrip)),
              ],
              onChanged: (v) => setState(() {
                _formMode = v ?? 'line';
                _queryCtl.text = '';
              }),
            ),
            const SizedBox(height: 10),
            SectionLabel(trips ? l10n.lmTripsLabel : l10n.lmLinesLabel),
            const SizedBox(height: 6),
            TextField(
              controller: _queryCtl,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _applyFilters(),
              decoration: InputDecoration(
                hintText: trips ? 'ID corsa, ID corsa…' : '5E, 21',
                isDense: true,
              ),
            ),
            if (!trips)
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final name
                        in (_activeServices
                            .expand((s) => _catalog[s] ?? <String>[])
                            .toSet()
                            .toList()
                          ..sort(compareLines)))
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: FilterChip(
                          label: Text(name),
                          selected: _queryCtl.text
                              .split(',')
                              .map((e) => e.trim())
                              .contains(name),
                          onSelected: (yes) => setState(() {
                            final names = _queryCtl.text
                                .split(',')
                                .map((e) => e.trim())
                                .where((e) => e.isNotEmpty)
                                .toSet();
                            if (yes) {
                              names.add(name);
                            } else {
                              names.remove(name);
                            }
                            _queryCtl.text = names.join(', ');
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            MapHistory(
              scope: _formMode,
              select: (q) {
                _queryCtl.text = q;
                _applyFilters();
              },
            ),
            const SizedBox(height: 6),
            Text(
              trips ? l10n.lmTripHelp : l10n.lmQueryHelp,
              style: TextStyle(color: context.muted, fontSize: 12),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.showStops, style: TextStyle(color: context.ink)),
              value: _formStops,
              onChanged: (v) => setState(() => _formStops = v),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: _resetFilters, child: Text(l10n.lmReset)),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _applyFilters,
                  child: Text(l10n.lmApply),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMap() {
    final lines = _visibleLines.toList();
    final allPoints = _linePoints(lines);

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        backgroundColor: context.surface,
        initialCameraFit: allPoints.isNotEmpty
            ? CameraFit.bounds(
                bounds: LatLngBounds.fromPoints(allPoints),
                padding: const EdgeInsets.all(32),
              )
            : null,
        initialCenter: const LatLng(45.485, 12.245),
        initialZoom: 12,
      ),
      children: [
        TileLayer(
          tileBuilder: mapTile,
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'it.brusegan.bussola',
        ),
        NetworkPaths(
          lines,
          _queryValues.isNotEmpty && _filterMode != "exclude",
          key: ValueKey((_lines, _focused, context.isDark)),
        ),
        if (_showStops)
          MarkerLayer(
            markers: [
              for (final l in lines)
                for (final s in l.path)
                  if (s.lat != null && s.lng != null)
                    Marker(
                      point: LatLng(s.lat!, s.lng!),
                      width: 8,
                      height: 8,
                      child: Container(
                        decoration: BoxDecoration(
                          color: context.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: l.color, width: 1.6),
                        ),
                      ),
                    ),
            ],
          ),
      ],
    );
  }
}
