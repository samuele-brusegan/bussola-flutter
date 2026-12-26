import 'package:bussola/services/passages_service.dart';
import 'package:bussola/services/notifications_service.dart';
import 'package:bussola/widgets/trip_alert.dart';
import 'package:bussola/widgets/map_header.dart';
import 'package:bussola/widgets/stop_tags.dart';
import 'package:bussola/widgets/service_switch.dart';
import 'package:bussola/widgets/transit_icon.dart';
import 'package:bussola/models/line_palette.dart';
import 'package:bussola/screens/trip_details_screen.dart';
import 'package:bussola/screens/route_finder_screen.dart';
import 'package:bussola/theme/app_theme.dart';
import 'package:latlong2/latlong.dart';
import 'package:bussola/models/models.dart';
import 'package:bussola/screens/route_results_screen.dart';
import 'package:bussola/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:bussola/screens/home_screen.dart';
import 'package:bussola/services/stops_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

void main() {
  testWidgets('Home merges directions and applies website stop tags', (
    tester,
  ) async {
    final groups = StopsService.mergeHomeStops([
      for (final (id, lines) in [
        ('365', ['21', '48H', '5E', '11E']),
        ('1365', ['21', '80', '48H', '5E', '11E']),
      ])
        {
          'stop_id': id,
          'stop_name': 'Maerne Chiesa [$id]',
          'stop_lat': 45.5,
          'stop_lon': 12.1,
          'lines': lines,
          'lineTags': {'21': 'UM', '5E': 'EN'},
        },
    ]);
    final stop = groups.single;
    expect(stop.idsParam, '365-1365');
    expect(stop.lines.map((l) => l.alias), ['21', '48H', '5E', '11E', '80']);
    expect(StopTags.tone(stop.lines.first), const Color(0xffcc2738));
    expect(StopTags.tone(stop.lines[2]), const Color(0xff0874b5));
    expect(
      StopTags.tone(const LineAlias(alias: 'N2')),
      const Color(0xff424486),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Row(
            children: [
              const SizedBox.square(
                dimension: 38,
                child: StopSymbol(water: false),
              ),
              StopTags(lines: stop.lines),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('80'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  test('Web line palette distinguishes buses and water services', () {
    expect(
      catalogBadge('automobilistico', '5E_EN')?.$1,
      const Color(0xff393185),
    );
    expect(catalogBadge('bus', '10')?.$1, const Color(0xffe31e24));
    expect(catalogBadge('navigation', '10')?.$1, const Color(0xff4dc8e9));
    expect(
      Vehicle.fromJson({'route_short_name': '10', 'service': 'navigation'})
          .color,
      const Color(0xff4dc8e9),
    );
    expect(
      Vehicle.fromJson({'route_short_name': '10', 'route_color': '#112233'})
          .color,
      const Color(0xff112233),
    );
    expect(lineInk(Colors.white), Colors.black);
    expect(lineInk(const Color(0xff393185)), Colors.white);
    expect(busMapColor('5E'), const Color(0xff800080));
  });

  testWidgets('Both web transport icons render and switch services', (
    tester,
  ) async {
    String? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ServiceSwitch(mode: 'both', onChanged: (v) => changed = v),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final icons = find.byType(TransitIcon);
    expect(tester.widget<TransitIcon>(icons.first).boat, isFalse);
    expect(tester.widget<TransitIcon>(icons.last).boat, isTrue);
    await tester.tap(icons.first);
    expect(changed, 'navigation');
    await tester.tap(icons.last);
    expect(changed, 'automobilistico');
    expect(tester.takeException(), isNull);
  });
  testWidgets('Route finder expands options and returns in dark mode', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        locale: const Locale('it'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(body: Text('start')),
      ),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute(builder: (_) => const RouteFinderScreen()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(ExpansionTile));
    await tester.tap(find.byType(ExpansionTile));
    await tester.pumpAndSettle();
    for (final label in ['Tempo', 'Cambi', 'A piedi', 'Solo arrivo']) {
      expect(find.text(label), findsWidgets);
    }

    expect(find.byType(SwitchListTile), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('start'), findsOneWidget);
  });
  test('Passing buses never stand in for the selected trip', () {
    Vehicle bus(String trip, double lat, [double? lon = 12.25]) =>
        Vehicle.fromJson({
          'trip_id': trip,
          'vehicle_position': {'lat': lat, 'lon': lon},
        });
    final near = bus('', 45.481);
    final target = bus('5E', 45.48);
    final others = [near, bus('7', 45.6), bus('broken', 45.48, null)];
    final (missing, passing) = tripVehicles(others, '5E', const [
      LatLng(45.48, 12.25),
    ]);
    expect(missing, isNull);
    expect(passing, [near]);
    final (selected, nearby) = tripVehicles([...others, target], '5E', []);
    expect(selected, target);
    expect(nearby, [near]);
  });
  testWidgets('Only dark map tiles receive a colour filter', (tester) async {
    for (final dark in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: Builder(
            builder: (context) =>
                mapTile(context, const Text('tile'), Object()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.ancestor(
          of: find.text('tile'),
          matching: find.byType(ColorFiltered),
        ),
        dark ? findsOneWidget : findsNothing,
      );
    }
  });
  testWidgets('Narrow dark timeline separates walking and actual waiting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final route = PlannedRoute.fromJson({
      'departure_time': '07:53',
      'arrival_time': '08:53',
      'legs': [
        {
          'type': 'walking',
          'distance': 100,
          'departure_time': '07:53',
          'arrival_time': '07:55',
        },
        {
          'type': 'transit',
          'line': '10',
          'departure_time': '08:21',
          'arrival_time': '08:53',
          'to_name': 'Asseggiano Chiesa',
          'stops_count': 28,
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        locale: const Locale('it'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: RouteTimeline(route: route, short: (s) => s),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Attesa · 26 min'), findsOneWidget);
    expect(find.text('08:21'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('5E and final walk show actual ride time, stops and metres', (
    tester,
  ) async {
    final route = PlannedRoute.fromJson({
      'departure_time': '07:02',
      'arrival_time': '07:10',
      'duration': 376,
      'legs': [
        {
          'type': 'transit',
          'line': '5E',
          'headsign': 'Olmo Giovanni XXIII',
          'stops_count': 3,
        },
        {'type': 'walking', 'distance': 286, 'duration': 4},
      ],
    });
    for (final lang in ['en', 'it']) {
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: RouteTimeline(route: route, short: (v) => v),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('286 m'), findsOneWidget);
      expect(
        find.textContaining(lang == 'en' ? '3 stops' : '3 fermate'),
        findsOneWidget,
      );
      expect(find.textContaining('07:10 · 8 min'), findsOneWidget);
    }
  });
  test('Journey duration handles midnight and missing times', () {
    for (final end in ['00:05', '24:05']) {
      expect(
        PlannedRoute.fromJson({
          'departure_time': '23:55:00',
          'arrival_time': end,
        }).duration,
        10,
      );
    }
    expect(PlannedRoute.fromJson({'duration': 17}).duration, 17);
  });
  test('Route order accounts for midnight, walking and stable ties', () {
    PlannedRoute route(String arrival, int rides) => PlannedRoute.fromJson({
      'arrival_time': arrival,
      'legs': [
        {'type': 'walking'},
        for (var i = 0; i < rides; i++) {'type': 'transit'},
      ],
    });
    final late = route('00:10', 1);
    final early = route('23:50', 2);
    final tie = route('23:50', 2);
    final routes = [late, early, tie];
    const start = TimeOfDay(hour: 23, minute: 10);
    expect(orderRoutes(routes, start, fewerChanges: false), [early, tie, late]);
    expect(orderRoutes(routes, start, fewerChanges: true), [late, early, tie]);
    expect(routes.first, late);
  });
  testWidgets('Map tabs switch only on the inactive view at 320px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var switches = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('it'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: MapHeader(lines: false, onSwitch: () => switches++),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Mezzi'));
    expect(switches, 0);
    await tester.tap(find.text('Linee'));
    expect(switches, 1);
    expect(find.byIcon(Icons.schedule), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Home opens and dismisses inline search at 320px', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('it'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: HomeScreen(
          catalog: () async => [
            StopGroup(name: 'Mestre Centro', service: 'automobilistico')
              ..ids.add('12'),
          ],
          locate: () async => null,
          checkService: () async => null,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Trova percorso'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Mestre');
    await tester.pump();
    expect(find.text('Mestre Centro'), findsOneWidget);
    expect(find.text('Annulla'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pump();
    expect(find.text('Trova percorso'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  zones.initializeTimeZones();
  final rome = tz.getLocation('Europe/Rome');
  final now = tz.TZDateTime(rome, 2026, 12, 24, 8);
  test('Waiting time alone is not a delay', () {
    expect(Passage({'real': true, 'time': "15'"}).delayMinutes, isNull);
    expect(
      Passage({'real': true, 'time': "15'", 'delay_seconds': '360'})
          .delayMinutes,
      6,
    );
    expect(NotificationsService.passageMinutes('08:15'), isNull);
  });
  test('Match trip id across midnight', () {
    final merged = PassagesService.mergePassages(
      [
        Passage({'real': true, 'trip_id': '1', 'time': '00:04'}),
      ],
      [
        Passage({'trip_id': '1', 'time': '23:56'}),
      ],
      '12',
    );
    expect(merged.first.delayMinutes, 8);
    expect(PassagesService.inScheduleWindow('24:04', 1430), isTrue);
    expect(PassagesService.inScheduleWindow('16:00', 1430), isFalse);
  });
  test('An updated estimate is not a departure', () {
    expect(
      NotificationsService.detectDepartures(
        {'2|A': 1},
        [
          {'real': true, 'line': '2', 'destination': 'A', 'time': "3'"},
        ],
      ).$1,
      isEmpty,
    );
  });
  test('Skip elapsed alerts and use the scheduled service day', () {
    expect(reminderTimes(now, '08:05', 10, {}, now), isEmpty);
    expect(
      reminderTimes(now, '24:05', 10, {}, now).single,
      tz.TZDateTime(rome, 2026, 12, 24, 23, 55),
    );
  });
  test('Weekly alarm belongs to the day of boarding', () {
    final alarms = reminderTimes(now, '00:05', 15, {4, 5}, now);
    expect(alarms.map((t) => t.day), [30, 24]);
    expect(alarms.first.hour, 23);
  });
  test('Signed arrival buffer', () {
    const limit = TimeOfDay(hour: 0, minute: 5);
    expect(arrivalMargin('23:55', limit), 10);
    expect(arrivalMargin('24:15', limit), -10);
  });
  testWidgets('Italian reminder form on a small screen', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('it'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: ListView(
            children: [
              TripAlert(
                day: now,
                departure: '10:00',
                arrival: '10:30',
                route: 'A → B',
                lines: '2',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avvisami prima di partire'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.byType(FilterChip), findsNWidgets(7));
    expect(tester.takeException(), isNull);
  });
}
