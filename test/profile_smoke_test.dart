import 'package:bussola/main.dart';
import 'package:bussola/services/notifications_service.dart';
import 'package:bussola/screens/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Independent stop windows use ETA and weekday', () {
    final stop = {
      'windows': [
        {
          'days': [1],
          'from': '13:50',
          'to': '14:20',
        },
        {
          'days': [2],
          'from': '14:35',
          'to': '14:45',
        },
      ],
    };
    bool matches(int day, int hour, int minute) =>
        NotificationsService.matchesPassage(
          stop,
          {},
          DateTime(2024, 1, day, hour, minute),
          "5'",
        );
    expect(matches(1, 13, 45), true);
    expect(matches(1, 14, 30), false);
    expect(matches(2, 14, 30), true);
    expect(matches(2, 14, 40), false);
  });
  for (final size in [const Size(420, 800), const Size(1280, 800)]) {
    testWidgets('Profile tab builds at ${size.width}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const BussolaApp(themeMode: ThemeMode.system, locale: Locale('it')),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      tester.state<MainShellState>(find.byType(MainShell)).select(4);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final tile = find.byKey(const ValueKey('alert-settings'));
      for (int i = 0; i < 3; i++) {
        await tester.ensureVisible(tile);
        await tester.tap(
          find.descendant(of: tile, matching: find.byType(ListTile)).first,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        if (i == 0) {
          await tester.enterText(find.byKey(const ValueKey('lines')), '21');
        }
        expect(tester.takeException(), isNull);
      }
      expect(find.text('21'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 2));
    });
  }
}
