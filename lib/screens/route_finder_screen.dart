import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/l10n_ext.dart';
import '../services/stops_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_header.dart';
import '../widgets/cards.dart';
import 'route_results_screen.dart';
import 'stop_picker_sheet.dart';
import 'trip_finder_screen.dart';

/// Port of `/route-finder` (routeFinder.js): selection cards, swap,
/// options (date/time/optimize/ritorno), favorite routes, persisted state.
class RouteFinderScreen extends StatefulWidget {
  const RouteFinderScreen({super.key});

  @override
  State<RouteFinderScreen> createState() => _RouteFinderScreenState();
}

class _RouteFinderScreenState extends State<RouteFinderScreen> {
  RoutePoint? _origin;
  RoutePoint? _destination;
  DateTime _date = DateTime.now();
  TimeOfDay _time = TimeOfDay.now();
  String _optimize = 'time';
  bool _return = false;
  TimeOfDay? _deadline;
  TimeOfDay? _returnTime;
  bool _arrivalOnly = false;
  List<Map<String, dynamic>> _favRoutes = [];

  @override
  void initState() {
    super.initState();
    _restore();
  }

  String _fmtTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _restore() async {
    final o = await Storage.getJson(Storage.routeOrigin);
    final d = await Storage.getJson(Storage.routeDestination);
    final optimize = await Storage.getString(Storage.routeOptimize);
    final ret = await Storage.getBool(Storage.routeReturnTrip);
    final dateStr = await Storage.getString(Storage.routeDepartureDate);
    final timeStr = await Storage.getString(Storage.routeDepartureTime);
    final retTime = await Storage.getString(Storage.routeReturnTime);
    _favRoutes = await FavoriteRoutesService.load();
    if (!mounted) return;
    setState(() {
      if (o is Map) {
        _origin = RoutePoint.fromJson(Map<String, dynamic>.from(o));
      }
      if (d is Map) {
        _destination = RoutePoint.fromJson(Map<String, dynamic>.from(d));
      }
      if (optimize != null) _optimize = optimize;
      _return = ret;
      if (dateStr != null) {
        final stored = DateTime.tryParse(dateStr);
        if (stored != null &&
            !stored.isBefore(DateUtils.dateOnly(DateTime.now()))) {
          _date = stored;
        }
      }
      if (timeStr != null) {
        final p = timeStr.split(':');
        _time = TimeOfDay(
          hour: int.tryParse(p[0]) ?? 0,
          minute: int.tryParse(p[1]) ?? 0,
        );
      }
      if (retTime != null) {
        final p = retTime.split(':');
        _returnTime = TimeOfDay(
          hour: int.tryParse(p[0]) ?? 0,
          minute: int.tryParse(p[1]) ?? 0,
        );
      }
    });
  }

  Future<void> _save() async {
    if (_origin != null) {
      await Storage.setJson(Storage.routeOrigin, _origin!.toJson());
    }
    if (_destination != null) {
      await Storage.setJson(Storage.routeDestination, _destination!.toJson());
    }
    await Storage.setString(
      Storage.routeDepartureDate,
      DateFormat('yyyy-MM-dd').format(_date),
    );
    if (_arrivalOnly) {
      await Storage.remove(Storage.routeDepartureTime);
    } else {
      await Storage.setString(Storage.routeDepartureTime, _fmtTime(_time));
    }
    await Storage.setString(Storage.routeOptimize, _optimize);
    await Storage.setBool(Storage.routeReturnTrip, _return);
    if (_returnTime != null) {
      await Storage.setString(Storage.routeReturnTime, _fmtTime(_returnTime!));
    }
    await Storage.setString(
      Storage.routeLastUsedAt,
      '${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  Future<void> _pickStation(bool isOrigin) async {
    final p = await showStationSelector(
      context,
      type: isOrigin ? 'origin' : 'destination',
    );
    if (p == null) return;
    setState(() {
      if (isOrigin) {
        _origin = p;
      } else {
        _destination = p;
      }
    });
    await _save();
  }

  void _swap() => setState(() {
    final t = _origin;
    _origin = _destination;
    _destination = t;
  });

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickTime(bool isReturn) async {
    final t = await showTimePicker(
      context: context,
      initialTime: isReturn ? (_returnTime ?? _time) : _time,
    );
    if (t != null) {
      setState(() {
        if (isReturn) {
          _returnTime = t;
        } else {
          _time = t;
        }
      });
    }
  }

  Future<void> _search() async {
    if (_origin == null || _destination == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.selectOriginDest)));
      return;
    }
    await _save();
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RouteResultsScreen(
          origin: _origin!.toJson(),
          destination: _destination!.toJson(),
          date: _date,
          time: _arrivalOnly ? _deadline! : _time,
          arrivalOnly: _arrivalOnly,
          deadline: _deadline,
          optimize: _optimize,
          returnTime: _return ? _returnTime : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat.yMd(Localizations.localeOf(context).toLanguageTag());

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: AppHeader(
              showBack: Navigator.canPop(context),
              title: context.l10n.navRoutes,
              actions: [
                IconButton(
                  color: Colors.white,
                  tooltip: context.l10n.actTripSearch,
                  icon: const Icon(Icons.schedule),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TripFinderScreen()),
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Stack(
                    alignment: Alignment.centerRight,
                    children: [
                      Column(
                        children: [
                          _SelectionCard(
                            icon: Icons.trip_origin,
                            label: context.l10n.departure,
                            value:
                                _origin?.name ?? context.l10n.selectDeparture,
                            selected: _origin != null,
                            onTap: () => _pickStation(true),
                          ),
                          const Divider(height: 1, indent: 52, endIndent: 60),
                          _SelectionCard(
                            icon: Icons.place_outlined,
                            label: context.l10n.destination,
                            value:
                                _destination?.name ??
                                context.l10n.selectDestination,
                            selected: _destination != null,
                            onTap: () => _pickStation(false),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: IconButton.outlined(
                          onPressed: _swap,
                          icon: Icon(Icons.swap_vert, color: context.greenDark),
                          style: IconButton.styleFrom(
                            backgroundColor: context.surface2,
                            side: BorderSide(color: context.border),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: false,
                            label: Text(context.l10n.departure),
                          ),
                          ButtonSegment(
                            value: true,
                            label: Text(context.l10n.arrivalOnly),
                          ),
                        ],
                        selected: {_arrivalOnly},
                        onSelectionChanged: (v) => setState(() {
                          _arrivalOnly = v.first;
                          _deadline = _arrivalOnly
                              ? (_deadline ?? _time)
                              : null;
                        }),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            onPressed: _pickDate,
                            child: Text(df.format(_date)),
                          ),
                          if (!_arrivalOnly)
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              onPressed: () => _pickTime(false),
                              child: Text(_fmtTime(_time)),
                            ),
                          if (!_arrivalOnly)
                            TextButton(
                              onPressed: () => setState(() {
                                _date = DateTime.now();
                                _time = TimeOfDay.fromDateTime(_date);
                              }),
                              child: Text(context.l10n.now),
                            ),
                          if (_arrivalOnly)
                            OutlinedButton.icon(
                              icon: const Icon(Icons.schedule),
                              label: Text(_fmtTime(_deadline!)),
                              onPressed: () async {
                                final t = await showTimePicker(
                                  context: context,
                                  initialTime: _deadline!,
                                );
                                if (mounted && t != null) {
                                  setState(() => _deadline = t);
                                }
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _search,
                  child: Text(context.l10n.searchSolutions),
                ),
                const SizedBox(height: 14),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: ExpansionTile(
                    leading: const Icon(Icons.tune),
                    title: Text(context.l10n.departureReturnOptions),
                    subtitle: Text(
                      [
                        switch (_optimize) {
                          'walking' => context.l10n.optWalking,
                          'transfers' => context.l10n.optTransfers,
                          _ => context.l10n.optTime,
                        },
                        if (_return) context.l10n.returnTrip,
                        if (!_arrivalOnly && _deadline != null)
                          _fmtTime(_deadline!),
                      ].join(' · '),
                    ),
                    children: [
                      if (!_arrivalOnly)
                        InputChip(
                          avatar: const Icon(Icons.flag_outlined, size: 18),
                          label: Text(
                            _deadline == null
                                ? context.l10n.arriveBy
                                : '${context.l10n.arriveBy} ${_fmtTime(_deadline!)}',
                          ),
                          selected: _deadline != null,
                          showCheckmark: false,
                          onDeleted: _deadline == null
                              ? null
                              : () => setState(() {
                                  _deadline = null;
                                  _arrivalOnly = false;
                                }),
                          onPressed: () async {
                            final t = await showTimePicker(
                              context: context,
                              initialTime:
                                  _deadline ??
                                  _time.replacing(hour: (_time.hour + 1) % 24),
                            );
                            if (mounted && t != null) {
                              setState(() => _deadline = t);
                            }
                          },
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SectionLabel(context.l10n.optimizeFor),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final (value, label) in [
                                  ('time', context.l10n.optTime),
                                  ('transfers', context.l10n.optTransfers),
                                  ('walking', context.l10n.optWalking),
                                ])
                                  ChoiceChip(
                                    label: Text(label),
                                    selected: _optimize == value,
                                    onSelected: (_) =>
                                        setState(() => _optimize = value),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                context.l10n.returnTrip,
                                style: TextStyle(
                                  color: context.ink,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              value: _return,
                              onChanged: (v) => setState(() => _return = v),
                            ),
                            if (_return)
                              _Trigger(
                                text: _returnTime == null
                                    ? '--:--'
                                    : _fmtTime(_returnTime!),
                                onTap: () => _pickTime(true),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_favRoutes.isNotEmpty) ...[
                  SectionLabel(context.l10n.favRoutes),
                  const SizedBox(height: 8),
                  for (final r in _favRoutes) _favRouteTile(r),
                  const SizedBox(height: 12),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _favRouteTile(Map<String, dynamic> r) {
    final o = r['origin'] as Map?;
    final d = r['destination'] as Map?;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () {
        if (o == null || d == null) return;
        setState(() {
          _origin = RoutePoint.fromJson(Map<String, dynamic>.from(o));
          _destination = RoutePoint.fromJson(Map<String, dynamic>.from(d));
        });
      },
      child: Row(
        children: [
          Icon(Icons.star, color: AppColors.gold, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${o?['name'] ?? ''} → ${d?['name'] ?? ''}',
              style: TextStyle(color: context.ink, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: context.l10n.leaveNow,
            icon: Icon(Icons.near_me_outlined, color: context.greenDark),
            onPressed: o == null || d == null
                ? null
                : () {
                    setState(() {
                      _origin = RoutePoint.fromJson(
                        Map<String, dynamic>.from(o),
                      );
                      _destination = RoutePoint.fromJson(
                        Map<String, dynamic>.from(d),
                      );
                      _date = DateTime.now();
                      _time = TimeOfDay.fromDateTime(_date);
                      _return = false;
                      _arrivalOnly = false;
                      _deadline = null;
                    });
                    _search();
                  },
          ),
          InkWell(
            onTap: () async {
              await FavoriteRoutesService.remove('${r['key']}');
              _favRoutes = await FavoriteRoutesService.load();
              if (mounted) setState(() {});
            },
            child: Icon(Icons.close, size: 18, color: context.muted),
          ),
        ],
      ),
    );
  }
}

class _SelectionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool selected;
  final VoidCallback onTap;

  const _SelectionCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: const EdgeInsets.fromLTRB(17, 10, 64, 10),
        child: Row(
          children: [
            Icon(icon, color: context.green, size: 26),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: context.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    style: TextStyle(
                      color: selected ? context.ink : context.muted,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Trigger extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  const _Trigger({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: context.surface2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              text,
              style: TextStyle(color: context.ink, fontWeight: FontWeight.w600),
            ),
            Icon(Icons.chevron_right, size: 18, color: context.muted),
          ],
        ),
      ),
    );
  }
}
