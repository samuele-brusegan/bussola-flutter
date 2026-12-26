import 'package:bussola/screens/home_screen.dart';
import 'package:bussola/services/storage_service.dart';
import 'package:bussola/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Offer once and replay the tour from settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('it'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: HomeScreen(
            key: UniqueKey(),
            catalog: () async => [],
            locate: () async => null,
            checkService: () async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('Inizia il tour'), findsOneWidget);
    await open();
    expect(find.text('Inizia il tour'), findsNothing);
    await Storage.setString(Storage.homeTutorialSeen, 'replay');
    await open();
    expect(find.text('Salta'), findsOneWidget);
    await tester.tap(find.text('Salta'));
    await tester.pumpAndSettle();
    expect(find.text('Salta'), findsNothing);
  });
}
