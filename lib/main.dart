import 'services/permission_prompt.dart';
import 'services/app_updates.dart';
import 'services/hyper_island.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'services/stops_service.dart';
import 'screens/stop_detail_screen.dart';
import 'screens/trip_details_screen.dart';
import 'screens/line_schedule_screen.dart';
import 'screens/trip_finder_screen.dart';
import 'screens/lines_map_screen.dart';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_client.dart';
import 'l10n/app_localizations.dart';
import 'l10n/l10n_ext.dart';
import 'screens/home_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/live_map_screen.dart';

import 'screens/route_finder_screen.dart';
import 'screens/stops_screen.dart';
import 'services/notifications_service.dart';
import 'theme/app_theme.dart';

import 'widgets/cookie_banner.dart';
import 'widgets/active_journey.dart';
import 'services/storage_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // I font Inter sono bundled in assets/google_fonts/: niente fetch a runtime.
  GoogleFonts.config.allowRuntimeFetching = false;
  await ApiClient.init();
  unawaited(NotificationsService.init());
  final active = await Storage.getJson('active_journey');
  if (active is Map<String, dynamic> &&
      active['route'] is Map &&
      active['origin'] is Map &&
      active['destination'] is Map &&
      DateTime.tryParse('${active['date']}') != null) {
    currentJourney.value = active;
  }
  final themeMode = await _loadThemeMode();
  final locale = await _loadLocale();
  runApp(
    BussolaApp(
      themeMode: themeMode,
      oled:
          (await SharedPreferences.getInstance()).getString("theme_mode") ==
          "oled",
      locale: locale,
    ),
  );
}

Future<ThemeMode> _loadThemeMode() async {
  final prefs = await SharedPreferences.getInstance();
  return switch (prefs.getString('theme_mode')) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
}

Future<Locale?> _loadLocale() async {
  final prefs = await SharedPreferences.getInstance();
  return switch (prefs.getString('app_locale')) {
    'it' => const Locale('it'),
    'en' => const Locale('en'),
    _ => null,
  };
}

class BussolaApp extends StatefulWidget {
  final ThemeMode themeMode;
  final bool oled;
  final Locale? locale;
  const BussolaApp({
    super.key,
    required this.themeMode,
    this.oled = false,
    this.locale,
  });

  static BussolaAppState of(BuildContext context) =>
      context.findAncestorStateOfType<BussolaAppState>()!;

  @override
  State<BussolaApp> createState() => BussolaAppState();
}

class BussolaAppState extends State<BussolaApp> {
  late ThemeMode _mode = widget.themeMode;
  late Locale? _locale = widget.locale;

  ThemeMode get themeMode => _mode;
  late bool oled = widget.oled;
  Locale? get locale => _locale;

  Future<void> setLocale(String? code) async {
    setState(() => _locale = code == null ? null : Locale(code));
    final prefs = await SharedPreferences.getInstance();
    if (code == null) {
      await prefs.remove('app_locale');
    } else {
      await prefs.setString('app_locale', code);
    }
    if (kIsWeb) await NotificationsService.sync();
  }

  Future<void> setThemeMode(ThemeMode mode, {bool useOled = false}) async {
    setState(() {
      _mode = mode;
      oled = useOled;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'theme_mode',
      useOled
          ? 'oled'
          : switch (mode) {
              ThemeMode.light => 'light',
              ThemeMode.dark => 'dark',
              ThemeMode.system => 'system',
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: permissionNavigator,
      scaffoldMessengerKey: NotificationsService.messenger,
      title: 'Bussolà',
      debugShowCheckedModeBanner: false,
      locale: _locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(oled: oled),
      themeMode: oled ? ThemeMode.dark : _mode,
      home: const CookieBanner(child: OfflineIndicator(child: MainShell())),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  static MainShellState of(BuildContext context) =>
      context.findAncestorStateOfType<MainShellState>()!;

  @override
  State<MainShell> createState() => MainShellState();
}

class MainShellState extends State<MainShell> {
  int _index = 0;
  bool _lines = false;
  void showMap(bool lines) => setState(() {
    _lines = lines;
    _index = 3;
  });

  void select(int index) => setState(() => _index = index);

  @override
  void initState() {
    super.initState();
    currentJourney.addListener(_follow);
    if (HyperIsland.android) {
      HyperIsland.channel.setMethodCallHandler((call) async {
        if (mounted && call.method == 'open') {
          await _openIsland();
        }
      });
    }
    NotificationsService.opened.addListener(_openAlert);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (kIsWeb) {
        final target =
            Uri.tryParse(Uri.base.queryParameters['open'] ?? '') ?? Uri.base;
        _openUrl(target.path.isEmpty ? Uri.base : target);
      }
      _openAlert();
      if (HyperIsland.android) {
        _openIsland();
        AppUpdates.check(context);
      }
    });
  }

  Future<void> _openIsland() async {
    final args = await HyperIsland.channel.invokeMapMethod<String, String?>(
      'consumeJourney',
    );
    if (!mounted || args == null) return;
    Navigator.popUntil(context, (route) => route.isFirst);
    final trip = args['tripId'];
    if (trip == null || trip.isEmpty) {
      select(0);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TripDetailsScreen(
          tripId: trip,
          stopId: args['stopId'],
          line: args['line'],
          navigation: args['mode'] == 'navigation',
        ),
      ),
    );
  }

  void _openAlert() {
    final payload = NotificationsService.opened.value;
    if (payload == null) return;
    NotificationsService.opened.value = null;
    if (payload.startsWith('stop/')) {
      _openUrl(
        Uri(
          path: '/aut/stops/stop',
          queryParameters: {'id': payload.substring(5)},
        ),
      );
    }
    if (payload.startsWith('trip/')) {
      Navigator.popUntil(context, (route) => route.isFirst);
      select(currentJourney.value == null ? 2 : 0);
    }
  }

  Future<void> _openUrl(Uri url) async {
    final q = url.queryParameters;
    final tab = {
      '/stopList': 1,
      '/route-finder': 2,
      '/live-map': 3,
      '/profile': 4,
    }[url.path];
    if (tab != null) select(tab);
    Widget? page;
    if (url.path == '/trip-details' && q['tripId'] != null) {
      page = TripDetailsScreen(tripId: q['tripId']!, stopId: q['stopId']);
    }
    if (url.path == '/line-schedule') {
      page = q['view'] == 'trips'
          ? const TripFinderScreen()
          : const LineScheduleScreen();
    }
    if (url.path == '/live-map' && q['view'] == 'lines') {
      showMap(true);
    }
    if (url.path == '/stopList' && q['q'] != null) {
      page = StopsScreen(initialQuery: q['q']!);
    }
    if (url.path == '/aut/stops/stop' || url.path == '/fermata') {
      final id = q['id'] ?? '';
      if (!RegExp(r'^\d+(?:-\d+)*$').hasMatch(id)) return;
      final groups = await StopsService.catalog();
      if (!mounted) return;
      final group =
          groups.where((g) => g.idsParam == id).firstOrNull ??
          groups.where((g) => g.ids.contains(id.split('-').first)).firstOrNull;
      if (group != null) {
        page = StopDetailScreen(group: group);
      } else {
        page = StopsScreen(initialQuery: q['name'] ?? id);
      }
    }
    if (page != null && mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => page!));
    }
  }

  void _follow() {
    if (mounted) select(currentJourney.value == null ? _index : 0);
  }

  @override
  void dispose() {
    if (HyperIsland.android) HyperIsland.channel.setMethodCallHandler(null);
    NotificationsService.opened.removeListener(_openAlert);
    currentJourney.removeListener(_follow);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          if (_index == 0 || currentJourney.value != null)
            const HomeScreen()
          else
            const SizedBox(),
          if (_index == 1) const StopsScreen() else const SizedBox(),
          if (_index == 2) const RouteFinderScreen() else const SizedBox(),
          if (_index == 3)
            (_lines
                ? LinesMapScreen(onSwitch: () => showMap(false))
                : LiveMapScreen(onSwitch: () => showMap(true)))
          else
            const SizedBox(),
          if (_index == 4) const ProfileScreen() else const SizedBox(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 800),
            margin: wide
                ? EdgeInsets.fromLTRB(
                    MediaQuery.sizeOf(context).width * .03,
                    6,
                    MediaQuery.sizeOf(context).width * .03,
                    12,
                  )
                : EdgeInsets.zero,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            decoration: BoxDecoration(
              color: context.surface,
              border: wide
                  ? Border.all(color: context.border)
                  : Border(top: BorderSide(color: context.border)),
              borderRadius: wide ? BorderRadius.circular(18) : null,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0a10231f),
                  offset: Offset(0, -4),
                  blurRadius: 16,
                ),
              ],
            ),
            child: Row(
              children: [
                for (final (i, label) in [
                  context.l10n.navHome,
                  context.l10n.navStops,
                  context.l10n.navRoutes,
                  context.l10n.mapTitle,
                  context.l10n.profileTab,
                ].indexed)
                  _navItem(i, label, wide),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _paths = [
    "M3 10 12 3l9 7v11h-6v-7H9v7H3Z",
    "M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 1 1 16 0M15 10a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
    "M8 5a3 3 0 1 1-6 0 3 3 0 1 1 6 0H18a3.5 3.5 0 0 1 0 7H6a3.5 3.5 0 0 0 0 7h10m0 0a3 3 0 1 0 6 0 3 3 0 1 0-6 0",
    "M2 5l7-3 6 3 7-3v17l-7 3-6-3-7 3ZM9 2v17m6-14v17",
    "M17 7a5 5 0 1 1-10 0 5 5 0 1 1 10 0M3 21a9 7 0 0 1 18 0Z",
  ];
  Widget _navItem(int index, String label, bool wide) {
    final active = _index == index;
    final color = active
        ? context.isDark
              ? const Color(0xff72e6af)
              : context.greenDark
        : context.muted;
    return Expanded(
      child: Semantics(
        selected: active,
        button: true,
        child: Material(
          color: active
              ? Color.alphaBlend(
                  context.green.withValues(alpha: .11),
                  context.surface,
                )
              : context.surface,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => select(index),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: wide ? 48 : 55),
              child: Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SvgPicture.string(
                    '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path d="${_paths[index]}" fill="none" stroke="black" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"/></svg>',
                    width: 23,
                    height: 23,
                    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
                  ),
                  SizedBox(width: wide ? 9 : 0, height: wide ? 0 : 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: wide ? 15 : 12,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
