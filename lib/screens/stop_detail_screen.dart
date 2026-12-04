import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../l10n/l10n_ext.dart';
import '../services/actv_realtime.dart';
import '../services/delay_service.dart';
import '../services/line_colors.dart';
import '../services/notifications_service.dart';
import '../services/passages_service.dart';
import '../services/stops_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_header.dart';
import '../widgets/cards.dart';
import '../widgets/line_badge.dart';
import 'trip_details_screen.dart';

class StopDetailScreen extends StatefulWidget {
  final StopGroup group;
  const StopDetailScreen({super.key, required this.group});

  @override
  State<StopDetailScreen> createState() => _StopDetailScreenState();
}

class _StopDetailScreenState extends State<StopDetailScreen> {
  String get _stationId => widget.group.idsParam;

  List<Passage>? _passages;
  List<Passage> _navPassages = <Passage>[];
  Object? _error;
  bool _favorite = false;
  bool _monitored = false;
  bool _strike = false;
  String? _noticeHtml;
  bool _boardCollapsed = false;
  int _loadToken = 0;
  Timer? _refreshTimer;

  // Filters (persisted per session like `stop_filter`/`filter`).
  List<String> _lineFilter = <String>[];
  List<String> _stopFilter = <String>[];

  @override
  void initState() {
    super.initState();
    FavoritesService.isFavorite(_stationId)
        .then((v) => mounted ? setState(() => _favorite = v) : null);
    NotificationsService.isStopMonitored(_stationId)
        .then((v) => mounted ? setState(() => _monitored = v) : null);
    Storage.getString(
      'board_collapsed',
    ).then((v) => mounted ? setState(() => _boardCollapsed = v == '1') : null);
    _restoreFilters();
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _restoreFilters() async {
    _lineFilter = await _filterSelection('filter');
    _stopFilter = await _filterSelection('stop_filter');
  }

  Future<List<String>> _filterSelection(String key) async {
    final raw = await Storage.getJson(key);
    if (raw is List) {
      return ([for (final v in raw) '$v']) as List<String>;
    }
    if (raw is String && raw.isNotEmpty) return ([raw]) as List<String>;
    return ([]) as List<String>;
  }

  Future<void> _setFilterSelection(String key, List<String> values) async {
    if (values.isEmpty) {
      await Storage.remove(key);
    } else {
      await Storage.setJson(key, values);
    }
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    if (mounted) setState(() => _error = null);

    final noticeFuture = ActvRealtime.noticeboard(_stationId);
    final results = await Future.wait(
      ([
        ActvRealtime.passages(_stationId),
        PassagesService.fetchScheduled(_stationId),
        PassagesService.fetchNavigation(
          widget.group.allIdsParam,
          widget.group.name,
        ),
      ]) as Iterable<Future<dynamic>>,
    );

    if (token != _loadToken || !mounted) return;

    final realtime = results[0] as List<Map<String, dynamic>>?;
    final scheduled = results[1] as List<Passage>;
    final navigation = results[2] as List<Passage>;
    final realtimePassages = realtime?.map((p) => Passage(p)).toList();

    var strike = PassagesService.isLikelyStrike(
      realtimePassages as List<Passage>?,
      scheduled,
    );
    if (strike) {
      strike = await PassagesService.confirmStrikeCrossCheck(_stationId);
      if (token != _loadToken || !mounted) return;
    }

    final merged = PassagesService.mergePassages(
      realtimePassages as List<Passage>?,
      scheduled,
      _stationId,
    );

    setState(() {
      _strike = strike;
      _passages = merged;
      _navPassages = navigation;
      _error = (realtime == null && scheduled.isEmpty && navigation.isEmpty)
          ? 'network'
          : null;
    });

    DelayService.recordPassages(merged, _stationId, widget.group.name);

    noticeFuture.then((text) {
      if (token != _loadToken || !mounted) return;
      setState(() {
        _noticeHtml = text;
        if (text != null &&
            RegExp('sciopero', caseSensitive: false).hasMatch(text)) {
          _strike = true;
        }
      });
    });

    // Progressive enrichment with realtime vehicle positions.
    final candidateIds = [
      ...scheduled.map((p) => p.tripId),
      ...navigation.map((p) => p.tripId),
    ];
    PassagesService.fetchStopVehicles((candidateIds) as List<String?>).then((
      vehicles,
    ) async {
      if (token != _loadToken || !mounted) return;
      final activeIds = vehicles
          .map((v) => v.tripId)
          .where((s) => s.isNotEmpty)
          .toSet();
      List<Passage> list = (_passages ?? []) as List<Passage>;
      if (activeIds.isNotEmpty && realtime != null) {
        list = PassagesService.mergePassages(
          realtimePassages as List<Passage>?,
          scheduled,
          _stationId,
          activeTripIds: (activeIds) as Set<String>,
        );
      }
      final coords = await PassagesService.fetchStopCoords(_stationId);
      PassagesService.attachVehicles(list, vehicles, stationCoords: coords);
      PassagesService.attachVehicles(
        navigation,
        vehicles,
        stationCoords: coords,
      );
      await PassagesService.enrichProgress(<Passage>[...list, ...navigation]);
      if (token != _loadToken || !mounted) return;
      setState(() {
        _passages = list;
        _navPassages = navigation;
      });
    });
  }

  Future<void> _toggleFavorite() async {
    await FavoritesService.toggle(widget.group);
    if (mounted) setState(() => _favorite = !_favorite);
  }

  Future<void> _toggleNotifications() async {
    if (_monitored) {
      await NotificationsService.removeMonitoredStop(_stationId);
      if (mounted) setState(() => _monitored = false);
    } else {
      final enabled =
          await NotificationsService.isEnabled() ||
          await NotificationsService.toggle();
      if (!enabled) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(context.l10n.notifDenied)));
        }
        return;
      }
      await NotificationsService.addMonitoredStop(
        _stationId,
        widget.group.name,
      );
      if (mounted) setState(() => _monitored = true);
    }
  }

  void _showNotificationPanel() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => _NotificationPanel(stopName: widget.group.name),
    );
  }

  void _showShareSheet() {
    final url =
        '/widget?stop=$_stationId&name=${Uri.encodeComponent(widget.group.name)}';
    final full = webUrl(url);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                ctx.l10n.shareStop,
                style: TextStyle(
                  color: ctx.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 12),
              SelectableText(
                full,
                style: TextStyle(color: ctx.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: full));
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(context.l10n.widgetLinkCopied),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: Text(ctx.l10n.copyWidgetUrl),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(
                            text:
                                '<iframe src="$full" style="border:0;width:100%;max-width:400px;height:500px"></iframe>',
                          ),
                        );
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(context.l10n.embedCopied)),
                        );
                      },
                      icon: const Icon(Icons.code, size: 18),
                      label: Text(ctx.l10n.copyIframe),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPassage(Passage p) async {
    final timingPoint = p.timingPoints.isEmpty ? null : p.timingPoints.last;
    var tripId = p.tripId;
    if (tripId == null || tripId.isEmpty) {
      // Fallback: resolve via gtfs-identify.
      try {
        final resolution = p.timingPoints.isNotEmpty
            ? p.timingPoints.first
            : null;
        final dow = [
          'sunday',
          'monday',
          'tuesday',
          'wednesday',
          'thursday',
          'friday',
          'saturday',
        ];
        final day = dow[DateTime.now().weekday % 7];
        final res = await ApiClient.get('/api/gtfs-identify', <String, String>{
          'return': 'true',
          'time': '${resolution?['time'] ?? ''}',
          'busTrack': p.line,
          'busDirection': p.destination,
          'day': day,
          'stop': '${resolution?['stop'] ?? ''}',
          'lineId': '${p.lineId ?? ''}',
          'stopId': _stationId,
        });
        if (res is Map && res['trip_id'] != null) {
          tripId = '${res['trip_id']}';
        }
      } catch (_) {}
    }
    if (!mounted) return;
    if (tripId == null || tripId.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.tripUnidentified)));
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TripDetailsScreen(
          tripId: tripId!,
          stopId: _stationId,
          line: p.line,
          dest: p.destination,
          time: '${timingPoint?['time'] ?? p.time}',
          realtime: p.real,
          contextStop: '${timingPoint?['stop'] ?? ''}',
        ),
      ),
    );
  }

  List<Passage> _visible(List<Passage> list) => list
      .where(
        (p) =>
            (_lineFilter.isEmpty || _lineFilter.contains(p.line)) &&
            (_stopFilter.isEmpty ||
                _stopFilter.contains(p.gtfsStopId ?? p.stop)),
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    final g = widget.group;
    final passages = _visible((_passages ?? []) as List<Passage>);
    final navPassages = _visible(_navPassages);

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: AppHeader(
                showBack: true,
                title: g.name,
                subtitle: _stationId,
                actions: <Widget>[
                  _HeaderAction(
                    icon: _favorite ? Icons.star : Icons.star_border,
                    onTap: _toggleFavorite,
                  ),
                  _HeaderAction(
                    icon: _monitored
                        ? Icons.notifications_active
                        : Icons.notifications_none,
                    onTap: () async {
                      await _toggleNotifications();
                      if (_monitored) _showNotificationPanel();
                    },
                  ),
                  _HeaderAction(icon: Icons.share, onTap: _showShareSheet),
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: _buildFilters(),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _buildBoard(),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: SectionTitle(context.l10n.nextPassages),
              ),
            ),
            if (_error != null)
              const SliverFillRemaining(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: _LoadErrorText(),
                  ),
                ),
              )
            else if (_passages == null)
              SliverFillRemaining(
                child: LoadingView(message: context.l10n.loadingPassages),
              )
            else if (passages.isEmpty && navPassages.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _strike
                          ? context.l10n.noPassagesStrike
                          : context.l10n.noPassagesScheduled,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.muted),
                    ),
                  ),
                ),
              )
            else ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _PassageCard(
                      passage: passages[i],
                      onTap: () => _openPassage(passages[i]),
                    ),
                    childCount: passages.length,
                  ),
                ),
              ),
              if (navPassages.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text(
                      context.l10n.navigationSection,
                      style: TextStyle(
                        color: context.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => _PassageCard(
                        passage: navPassages[i],
                        navigation: true,
                        onTap: () => _openPassage(navPassages[i]),
                      ),
                      childCount: navPassages.length,
                    ),
                  ),
                ),
              ],
            ],
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Center(
                  child: OutlinedButton(
                    onPressed: _load,
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 0,
                      ),
                      child: Text(context.l10n.refresh),
                    ),
                  ),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  Widget _buildFilters() {
    final all = [...?_passages, ..._navPassages];
    final lines = <String>{};
    final stops = <String>{};
    for (final p in all) {
      if (p.line.isNotEmpty) lines.add(p.line);
      final sid = p.gtfsStopId ?? p.stop;
      if (sid.isNotEmpty) stops.add(sid);
    }
    final showLines = lines.length > 1;
    final showStops = stops.length > 1;
    if (!showLines && !showStops) return const SizedBox.shrink();

    // Prune stale selections.
    _lineFilter = _lineFilter.where((v) => lines.contains(v)).toList();
    _stopFilter = _stopFilter.where((v) => stops.contains(v)).toList();

    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          if (showLines)
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _FilterBox(
                  label: l,
                  selected: _lineFilter.contains(l),
                  onTap: () => setState(() {
                    _lineFilter =
                        (_lineFilter.contains(l)
                                ? _lineFilter.where((v) => v != l).toList()
                                : [..._lineFilter, l])
                            as List<String>;

                    _setFilterSelection('filter', _lineFilter);
                  }),
                ),
              ),
          if (showLines && showStops)
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
              color: context.border,
            ),
          if (showStops)
            for (final s in stops)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _FilterBox(
                  label: '#$s',
                  selected: _stopFilter.contains(s),
                  onTap: () => setState(() {
                    _stopFilter =
                        (_stopFilter.contains(s)
                                ? _stopFilter.where((v) => v != s).toList()
                                : [..._stopFilter, s])
                            as List<String>;

                    _setFilterSelection('stop_filter', _stopFilter);
                  }),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildBoard() {
    final notes = <(String type, String content)>[];
    if (_strike) {
      notes.add(('strike', context.l10n.boardStrikeHtml));
    }
    if (_noticeHtml != null && _noticeHtml!.isNotEmpty) {
      notes.add((
        RegExp('sciopero', caseSensitive: false).hasMatch(_noticeHtml!)
            ? 'strike'
            : 'notice',
        _noticeHtml!,
      ));
    }
    if (notes.isEmpty) return const SizedBox.shrink();

    if (_boardCollapsed) {
      return Align(
        alignment: Alignment.centerRight,
        child: GestureDetector(
          onTap: () {
            Storage.setString('board_collapsed', '0');
            setState(() => _boardCollapsed = false);
          },
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.surface,
              shape: BoxShape.circle,
              border: Border.all(color: context.border),
              boxShadow: (const [
                BoxShadow(color: Colors.black12, blurRadius: 6),
              ]) as List<BoxShadow>,
            ),
            child: Badge(
              label: Text('${notes.length}'),
              child: Icon(Icons.assignment_outlined, color: context.ink),
            ),
          ),
        ),
      );
    }

    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.assignment_outlined, size: 20, color: context.ink),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.board,
                  style: TextStyle(
                    color: context.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              InkWell(
                onTap: () {
                  Storage.setString('board_collapsed', '1');
                  setState(() => _boardCollapsed = true);
                },
                child: Icon(Icons.remove, color: context.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final (type, html) in notes)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: type == 'strike'
                    ? AppColors.orange.withValues(alpha: 0.12)
                    : context.surface2,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: type == 'strike' ? AppColors.orange : context.border,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    type == 'strike'
                        ? Icons.warning_amber_rounded
                        : Icons.info_outline,
                    size: 18,
                    color: type == 'strike' ? AppColors.orange : context.blue,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: htmlToSpans(html, context.ink)),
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

/// Full URL on the configured web server for a path.
String webUrl(String path) => '${ApiClient.baseUrl}$path';

class _HeaderAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _HeaderAction({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.white),
        ),
      ),
    );
  }
}

class _FilterBox extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterBox({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? context.blue : context.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? context.blue : context.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : context.ink,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

/// A single passage card: line badge, destination + 'Presso id',
/// realtime dot + time or scheduled time, optional vehicle info.
class _PassageCard extends StatelessWidget {
  final Passage passage;
  final bool navigation;
  final VoidCallback onTap;
  const _PassageCard({
    required this.passage,
    this.navigation = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = passage;
    final isReal = p.real;
    final timeDisplay = p.time == 'departure' ? context.l10n.now : p.time;

    final progress = p.vehicleProgress;
    String? vehicleText;
    if (p.vehicleInfo != null) {
      vehicleText = progress?['boardingPassed'] == true
          ? context.l10n.vehiclePassed
          : PassagesService.vehicleLabel(
                  p.vehicleDistanceM,
                  detected: context.l10n.positionDetected,
                  at: context.l10n.atPreposition,
                ) +
                ((progress?['stopsToBoarding'] as int? ?? 0) > 0
                    ? context.l10n.stopsToBoarding(
                        progress?['stopsToBoarding'] as int,
                      )
                    : '');
    }

    return FutureBuilder<(Color, Color)>(
      future: LineColors.badge(navigation ? 'navigation' : 'bus', p.rawLine),
      builder: (context, snap) {
        final (bg, fg) = snap.data ?? LineColors.fallbackBadge(p.rawLine);
        return AppCard(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          onTap: onTap,
          child: Row(
            children: <Widget>[
              LineBadge(
                label: navigation ? '⛴ ${p.line}' : p.line,
                color: bg,
                textColor: fg,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      p.destination.isEmpty
                          ? context.l10n.unknownDestination
                          : p.destination,
                      style: TextStyle(
                        color: context.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      navigation
                          ? context.l10n.navigationLabel
                          : context.l10n.atStop(
                              p.stop.isEmpty ? p.gtfsStopId ?? '' : p.stop,
                            ),
                      style: TextStyle(color: context.muted, fontSize: 13),
                    ),
                    if (vehicleText != null)
                      Row(
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: context.green,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              vehicleText,
                              style: TextStyle(
                                color: context.green,
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (isReal)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: context.green,
                        shape: BoxShape.circle,
                      ),
                    ),
                  Text(
                    timeDisplay,
                    style: TextStyle(
                      color: isReal ? context.green : context.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bottom sheet with delay threshold options (3/5/10/15 min).
class _NotificationPanel extends StatefulWidget {
  final String stopName;
  const _NotificationPanel({required this.stopName});

  @override
  State<_NotificationPanel> createState() => _NotificationPanelState();
}

class _NotificationPanelState extends State<_NotificationPanel> {
  int _threshold = 5;

  @override
  void initState() {
    super.initState();
    NotificationsService.getThreshold().then(
      (v) => mounted ? setState(() => _threshold = v) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              context.l10n.notifDelays,
              style: TextStyle(
                color: context.ink,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              context.l10n.notifThreshold,
              style: TextStyle(color: context.ink),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: <Widget>[
                for (final m in [3, 5, 10, 15])
                  ChoiceChip(
                    label: Text('$m min'),
                    selected: _threshold == m,
                    onSelected: (_) {
                      NotificationsService.setThreshold(m);
                      setState(() => _threshold = m);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              context.l10n.notifExplain,
              style: TextStyle(color: context.muted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

/// Minimal HTML → TextSpan renderer for the ACTV noticeboard
/// (supports b/strong, i/em, br and entities).
List<InlineSpan> htmlToSpans(String html, Color base) {
  final spans = <InlineSpan>[];
  final stack = <TextStyle>[TextStyle(color: base, fontSize: 14)];
  final tokens = RegExp(r'<[^>]+>|[^<]+').allMatches(html);
  for (final t in tokens) {
    final tok = t.group(0)!;
    if (tok.startsWith('<')) {
      final tag = tok.toLowerCase().replaceAll(RegExp(r'[</>\s]'), '');
      switch (tag) {
        case 'b':
        case 'strong':
          stack.add(stack.last.copyWith(fontWeight: FontWeight.w700));
          break;
        case 'i':
        case 'em':
          stack.add(stack.last.copyWith(fontStyle: FontStyle.italic));
          break;
        case 'br':
          spans.add(const TextSpan(text: '\n'));
          break;
        default:
          if (tag.startsWith('/')) break;
          if (stack.length > 1 && (tok.startsWith('</') || tag.endsWith('/'))) {
            if (tok.startsWith('</')) stack.removeLast();
          }
          break;
      }
      if (tok.startsWith('</') && stack.length > 1) {
        stack.removeLast();
      }
    } else {
      spans.add(
        TextSpan(
          text: tok
              .replaceAll('&amp;', '&')
              .replaceAll('&lt;', '<')
              .replaceAll('&gt;', '>')
              .replaceAll('&quot;', '"')
              .replaceAll('&#39;', "'")
              .replaceAll('&nbsp;', ' '),
          style: stack.last,
        ),
      );
    }
  }
  return spans;
}

class _LoadErrorText extends StatelessWidget {
  const _LoadErrorText();

  @override
  Widget build(BuildContext context) {
    return Text(
      context.l10n.loadError,
      textAlign: TextAlign.center,
      style: const TextStyle(color: Colors.red),
    );
  }
}
