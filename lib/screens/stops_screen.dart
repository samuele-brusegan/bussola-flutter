import 'package:flutter/material.dart';

import '../widgets/service_switch.dart';
import '../l10n/l10n_ext.dart';
import '../widgets/stop_row.dart';
import '../services/stops_service.dart';
import '../widgets/app_header.dart';
import '../widgets/cards.dart';

import 'stop_detail_screen.dart';
import 'line_schedule_screen.dart';

class StopsScreen extends StatefulWidget {
  final String initialQuery;
  const StopsScreen({super.key, this.initialQuery = ''});

  @override
  State<StopsScreen> createState() => _StopsScreenState();
}

class _StopsScreenState extends State<StopsScreen> {
  List<StopGroup>? _groups;
  Object? _error;
  late String _query = widget.initialQuery;
  List<StopGroup>? _near;
  List<String> _recent = [];
  Set<String> _fav = {};
  Future<void> _refreshSaved() async {
    final recent = await RecentStopsService.load();
    final fav = await FavoritesService.loadIdParams();
    if (mounted) {
      setState(() {
        _recent = recent.map((s) => '${s['id']}').toList();
        _fav = fav;
      });
    }
  }

  Future<void> _locate() async {
    if (_near != null) {
      setState(() => _near = null);
      return;
    }
    final pos = await StopsService.locate();
    if (!mounted) return;
    if (pos == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.geoUnavailable),
          action: SnackBarAction(
            label: StopsService.locationAction(context.l10n),
            onPressed: () async {
              if (!await StopsService.openLocationSettings() && mounted) {
                _locate();
              }
            },
          ),
        ),
      );

      return;
    }
    setState(() {
      _zone = null;
      _near = StopsService.nearby(
        (_groups ?? <StopGroup>[]).where(_matches).toList(),
        pos.latitude,
        pos.longitude,
        count: 12,
      );
    });
  }

  String? _zone;
  String _mode = 'both';
  bool _matches(StopGroup g) =>
      _mode == 'both' || g.isNavigation == (_mode == 'navigation');

  @override
  void initState() {
    super.initState();
    _refreshSaved();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final groups = await StopsService.homeCatalog();
      if (!mounted) return;
      setState(() => _groups = groups);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = (_groups ?? const <StopGroup>[]).where(_matches).toList();
    final l = context.l10n;
    final zones = StopsService.zones(groups);
    final base = _near?.where(_matches).toList() ?? zones[_zone] ?? groups;
    final filtered = StopsService.search(base, _query);
    final byId = {
      for (final g in groups)
        for (final id in g.ids) id: g,
    };
    List<StopGroup> resolve(Iterable<String> keys) => <StopGroup>{
      for (final key in keys)
        ?key.split('-').map((id) => byId[id]).nonNulls.firstOrNull,
    }.toList();
    final saved = resolve(_fav);
    final recent = resolve(_recent);
    final dashboard = _zone == null && _near == null && _query.trim().isEmpty;
    Widget label(String name) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: SectionTitle(name),
      ),
    );
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: AppHeader(
              showBack: Navigator.canPop(context),
              title: l.navStops,
              actions: [
                ServiceSwitch(
                  mode: _mode,
                  onChanged: (m) => setState(() {
                    _mode = m;
                    _zone = null;
                    _near = null;
                  }),
                ),
                IconButton(
                  color: Colors.white,
                  tooltip: l.actSchedules,
                  icon: const Icon(Icons.schedule),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const LineScheduleScreen(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Column(
                children: [
                  TextFormField(
                    initialValue: _query,
                    decoration: InputDecoration(
                      hintText: MediaQuery.sizeOf(context).width < 390
                          ? l.shortQuery
                          : l.homeQuery,
                      prefixIcon: const Icon(Icons.search),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: _zone ?? '',
                          items: [
                            DropdownMenuItem(
                              value: '',
                              child: Text(l.allZones),
                            ),
                            for (final z in zones.keys)
                              DropdownMenuItem(
                                value: z,
                                child: Text(z, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            _zone = v == '' ? null : v;
                            _near = null;
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: Text(l.nearStops),
                        selected: _near != null,
                        onSelected: _groups == null ? null : (_) => _locate(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_error != null)
            SliverFillRemaining(
              child: ErrorView(error: _error!, onRetry: _load),
            )
          else if (_groups == null)
            const SliverFillRemaining(child: LoadingView())
          else if (filtered.isEmpty)
            SliverToBoxAdapter(child: Center(child: Text(l.noStationFound)))
          else ...[
            if (dashboard && recent.isNotEmpty) ...[
              label(l.recentStops),
              _listSliver(recent),
            ],
            if (dashboard && saved.isNotEmpty) ...[
              label(l.favStops),
              _listSliver(saved),
            ],
            label(dashboard ? l.allHomeStops : l.tripsResults),
            _listSliver(filtered),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _listSliver(List<StopGroup> list) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, i) => StopRow(
            first: i == 0,
            last: i == list.length - 1,
            group: list[i],
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StopDetailScreen(group: list[i]),
              ),
            ).then((_) => _refreshSaved()),
          ),
          childCount: list.length,
        ),
      ),
    );
  }
}
