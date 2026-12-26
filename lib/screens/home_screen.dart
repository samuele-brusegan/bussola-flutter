import 'package:flutter/material.dart';

import '../widgets/stop_row.dart';

import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart' show Position;

import '../l10n/l10n_ext.dart';
import '../main.dart';
import '../services/stops_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_header.dart';
import '../widgets/cards.dart';
import '../widgets/home_shared.dart';
import '../widgets/qr_fab.dart';
import '../widgets/active_journey.dart';

import 'stops_screen.dart';
import 'line_schedule_screen.dart';
import 'route_finder_screen.dart';
import 'stop_detail_screen.dart';
import 'trip_finder_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.catalog = StopsService.homeCatalog,
    this.locate = StopsService.locate,
    this.checkService = StrikeCheck.run,
  });
  final Future<List<StopGroup>> Function() catalog;
  final Future<Position?> Function() locate;
  final Future<StrikeResult?> Function() checkService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static ({
    DateTime at,
    LatLng position,
    List<StopGroup> nearby,
    List<StopGroup> groups,
  })?
  _lastFix;
  static Future<Position?>? _pending;
  List<StopGroup> _groups = [];
  List<StopGroup> _nearby = [];
  Set<String> _favorites = {};
  LatLng? _userPos;
  String _status = 'waiting';
  bool _mapVisible = false;
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _push(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  bool _showTutorial = false;
  Map<String, dynamic>? _journeyOrigin;
  Map<String, dynamic>? _journeyDestination;
  StrikeResult? _strike;

  // Tour anchors
  final _nearbyKey = GlobalKey();
  final _favoritesKey = GlobalKey();
  final _mapKey = GlobalKey();
  final _actionsKey = GlobalKey();
  final _ctaKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final last = _lastFix;
    if (widget.locate == StopsService.locate && last != null) {
      _userPos = last.position;
      _nearby = last.nearby;
      _groups = last.groups;
      _status = 'found';
    }
    _load(force: false);
    widget.checkService().then((r) {
      if (r != null && mounted) setState(() => _strike = r);
    });
  }

  Future<void> _load({bool force = true}) async {
    _favorites = await FavoritesService.loadIdParams();
    final seen = await Storage.getString(Storage.homeTutorialSeen);
    _showTutorial = seen == null;
    if (mounted && (_showTutorial || seen == 'replay')) {
      await Storage.setString(Storage.homeTutorialSeen, '1');
      if (seen == 'replay' && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _startTour();
        });
      }
    }

    _journeyOrigin =
        await Storage.getJson(Storage.routeOrigin) as Map<String, dynamic>?;
    _journeyDestination = await Storage.getJson(
      Storage.routeDestination,
    ) as Map<String, dynamic>?;
    if (mounted) setState(() {});

    try {
      _groups = await widget.catalog();
      if (!mounted) return;
      setState(() {});
    } catch (_) {}

    if (!mounted) return;
    final native = widget.locate == StopsService.locate;
    if (native &&
        !force &&
        _userPos != null &&
        DateTime.now().difference(_lastFix!.at) < const Duration(minutes: 2)) {
      return;
    }
    Position? fix;
    try {
      fix = native
          ? await (_pending ??= StopsService.locate(
              prompt: seen != null && seen != 'replay',
            ).whenComplete(() => _pending = null))
          : await widget.locate();
    } catch (_) {}
    final pos = fix;
    if (pos == null && _userPos != null) return;

    if (!mounted) return;
    if (pos != null && _groups.isNotEmpty) {
      setState(() {
        _userPos = LatLng(pos.latitude, pos.longitude);

        _status = 'found';
        if (_groups.isNotEmpty) {
          _nearby = StopsService.nearby(
            _groups,
            pos.latitude,
            pos.longitude,
            count: 3,
          );
          if (native) {
            _lastFix = (
              at: DateTime.now(),
              position: _userPos!,
              nearby: _nearby,
              groups: _groups,
            );
          }
        }
      });
    } else {
      final recent = await RecentStopsService.load();
      if (!mounted) return;
      final names = recent.isEmpty
          ? ['P.le Roma "F"', 'MESTRE CENTRO B2', 'Rialto "A"']
          : recent.take(3).map((e) => e['name']);
      setState(() {
        _status = 'unavailable';
        _userPos = null;
        _recent = recent.isNotEmpty;
        _nearby = [
          for (final name in names)
            ?_groups.where((g) => g.name == name).firstOrNull,
        ];
      });
    }
  }

  bool _recent = false;
  Widget _rows(Iterable<StopGroup> groups, {bool distance = false}) {
    return Column(
      children: [
        for (final (i, g) in groups.indexed)
          StopRow(
            group: g,
            first: i == 0,
            last: i == groups.length - 1,
            onTap: () => _openStop(g),
            trailing: distance && _userPos != null
                ? Text(
                    StopsService.formatDistance(
                      StopsService.distanceTo(
                        g,
                        _userPos!.latitude,
                        _userPos!.longitude,
                      ),
                    ),
                    style: TextStyle(fontSize: 13, color: context.muted),
                  )
                : null,
          ),
      ],
    );
  }

  String _statusText(BuildContext context) => switch (_status) {
    'found' => context.l10n.geoFound,
    'unavailable' => context.l10n.geoUnavailable,
    _ => context.l10n.geoWaiting,
  };

  void _startTour() {
    final l10n = context.l10n;
    final steps = <HomeTourStep>[
      if (_nearbyKey.currentContext != null)
        HomeTourStep(_nearbyKey, l10n.tourNearbyTitle, l10n.tourNearbyBody),
      if (_favoritesKey.currentContext != null)
        HomeTourStep(_favoritesKey, l10n.tourFavsTitle, l10n.tourFavsBody),
      HomeTourStep(_mapKey, l10n.tourMapTitle, l10n.tourMapBody),
      HomeTourStep(_actionsKey, l10n.tourMoreTitle, l10n.tourMoreBody),
      HomeTourStep(_ctaKey, l10n.tourCtaTitle, l10n.tourCtaBody),
    ];
    HomeTour.run(context, steps, onDone: _dismissTutorial);
  }

  Future<void> _dismissTutorial() async {
    if (!mounted) return;
    setState(() => _showTutorial = false);
    await Storage.setString(Storage.homeTutorialSeen, '1');
  }

  void _openStop(StopGroup g) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StopDetailScreen(group: g)),
    ).then((_) async {
      _favorites = await FavoritesService.loadIdParams();
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final query = _search.text.trim();
    final matches = query.isEmpty
        ? <StopGroup>[]
        : StopsService.search(_groups, query);
    final inset = ((MediaQuery.sizeOf(context).width - 760) / 2).clamp(
      16.0,
      double.infinity,
    );
    final byId = {
      for (final g in _groups)
        for (final id in g.ids) id: g,
    };
    final favGroups = <StopGroup>{
      for (final f in _favorites)
        ?f.split('-').map((id) => byId[id]).nonNulls.firstOrNull,
    }.toList();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: AppHeader(
                brand: 'Bussolà',
                title: '',
                actions: [
                  IconButton(
                    color: Colors.white,
                    tooltip: l.actSchedules,
                    onPressed: () => _push(const LineScheduleScreen()),
                    icon: const Icon(Icons.schedule),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: l.shareApp,
                    onPressed: () => showQrDialog(context, '/'),
                    icon: const Icon(Icons.share_outlined),
                  ),
                ],
                search: TextField(
                  key: _ctaKey,
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _push(StopsScreen(initialQuery: query)),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: context.surface,
                    hintText: MediaQuery.sizeOf(context).width < 390
                        ? l.shortQuery
                        : l.homeQuery,
                    hintStyle: TextStyle(color: context.muted, fontSize: 15),
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(inset, 10, inset, 24),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (query.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text('${l.tripsResults} (${matches.length})'),
                        ),
                        TextButton(
                          onPressed: () {
                            _search.clear();
                            setState(() {});
                          },
                          child: Text(l.cancel),
                        ),
                      ],
                    ),
                    _rows(matches.take(8)),
                    TextButton(
                      onPressed: () => _push(StopsScreen(initialQuery: query)),
                      child: Text('${l.allHomeStops} →'),
                    ),
                  ] else ...[
                    if (_showTutorial) _tutorialCard(),
                    ValueListenableBuilder(
                      valueListenable: currentJourney,
                      builder: (_, data, child) => data == null
                          ? child!
                          : ActiveJourney(key: ObjectKey(data), data: data),
                      child:
                          _journeyOrigin?['name'] != null &&
                              _journeyDestination?['name'] != null
                          ? JourneyResumeCard(
                              origin: '${_journeyOrigin!['name']}',
                              destination: '${_journeyDestination!['name']}',
                              onResume: () => resumeJourney(
                                context,
                                _journeyOrigin!,
                                _journeyDestination!,
                              ),
                              onModify: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const RouteFinderScreen(),
                                ),
                              ),
                            )
                          : Material(
                              color: context.isDark
                                  ? const Color(0xff193f31)
                                  : const Color(0xffddf5e9),
                              borderRadius: BorderRadius.circular(15),
                              child: ListTile(
                                textColor: context.isDark
                                    ? const Color(0xff8cebc0)
                                    : const Color(0xff00633f),
                                leading: const Icon(Icons.route_outlined),
                                title: Text(
                                  l.homePlan,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 17,
                                  ),
                                ),
                                trailing: const Icon(Icons.arrow_forward),
                                onTap: () => MainShell.of(context).select(2),
                              ),
                            ),
                    ),
                    const SizedBox(height: 20),
                    if (favGroups.isNotEmpty) ...[
                      Container(
                        key: _favoritesKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: SectionTitle(l.yourStops)),
                                TextButton(
                                  onPressed: () =>
                                      MainShell.of(context).select(4),
                                  child: Text(l.editHome),
                                ),
                              ],
                            ),
                            _rows(favGroups),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Container(
                      key: _nearbyKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: SectionTitle(
                                  _status == 'unavailable'
                                      ? (_recent ? l.homeRecent : l.homeHubs)
                                      : l.nearbyStops,
                                ),
                              ),
                              TextButton.icon(
                                key: _mapKey,
                                onPressed: () =>
                                    setState(() => _mapVisible = !_mapVisible),
                                icon: Icon(
                                  _mapVisible
                                      ? Icons.expand_less
                                      : Icons.map_outlined,
                                ),
                                label: Text(l.mapTitle),
                              ),
                            ],
                          ),
                          if (_mapVisible)
                            HomeMap(
                              groups: _groups,
                              nearby: _nearby,
                              userPos: _userPos,
                              onOpenStop: _openStop,
                            ),
                          if (_userPos == null || _nearby.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                _nearby.isEmpty && _userPos != null
                                    ? l.noNearbyStops
                                    : _statusText(context),
                                style: TextStyle(
                                  color: context.muted,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          if (_status == 'unavailable')
                            TextButton.icon(
                              icon: const Icon(Icons.my_location),
                              onPressed: () async {
                                if (await StopsService.openLocationSettings()) {
                                  return;
                                }
                                if (mounted) {
                                  setState(() => _status = 'waiting');
                                  await _load();
                                }
                              },
                              label: Text(StopsService.locationAction(l)),
                            ),
                          _rows(_nearby, distance: true),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => MainShell.of(context).select(1),
                      child: Text('${l.allHomeStops} →'),
                    ),
                    const SizedBox(height: 16),
                    Material(
                      key: _actionsKey,
                      color: context.surface,
                      borderRadius: BorderRadius.circular(17),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: TextButton(
                                onPressed: () =>
                                    MainShell.of(context).showMap(true),
                                child: Text(
                                  l.moreLinesMap,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                            const VerticalDivider(width: 1),
                            Expanded(
                              child: TextButton(
                                onPressed: () =>
                                    _push(const TripFinderScreen()),
                                child: Text(
                                  l.actTripSearch,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                ]),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: _strike != null
          ? StrikeFab(onTap: () => showStrikeDialog(context, _strike!))
          : null,
    );
  }

  Widget _tutorialCard() {
    return AppCard(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(context.l10n.welcome),
          const SizedBox(height: 6),
          Text(
            context.l10n.tourQ,
            style: TextStyle(
              color: context.ink,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.tourIntroBody,
            style: TextStyle(color: context.muted, fontSize: 14),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _startTour,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 44),
                  ),
                  child: Text(context.l10n.startTour),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: _dismissTutorial,
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 44),
                  ),
                  child: Text(context.l10n.coachSkip),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Cerca una fermata" CTA card (`home-primary-action`).
