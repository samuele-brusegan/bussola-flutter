import 'package:bussola/main.dart';
import 'package:bussola/screens/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
      // Let the home screen's initial request time out in the browser test.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 2));
    });
  }
}
