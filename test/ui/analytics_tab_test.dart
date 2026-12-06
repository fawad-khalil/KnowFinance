import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:know_finance/data/app_database.dart';
import 'package:know_finance/data/finance_repository.dart';
import 'package:know_finance/data/sample_data.dart';
import 'package:know_finance/main.dart';
import 'package:know_finance/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  testWidgets('Insights and Reports live as sub-tabs of one Analytics tab', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    late AppDatabase db;
    late SharedPreferences prefs;
    await tester.runAsync(() async {
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      await seedSampleData(FinanceRepository(db));
    });

    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        preferencesProvider.overrideWithValue(prefs),
      ],
      child: const KnowFinanceApp(),
    ));

    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await settle();
    final nav = find.byType(NavigationBar);
    expect(find.descendant(of: nav, matching: find.text('Analytics')), findsOneWidget);
    expect(find.descendant(of: nav, matching: find.text('Insights')), findsNothing);
    expect(find.descendant(of: nav, matching: find.text('Reports')), findsNothing);

    await tester.tap(find.descendant(of: nav, matching: find.text('Analytics')));
    await settle();
    expect(find.widgetWithText(Tab, 'Insights'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Reports'), findsOneWidget);
    expect(find.text('Money patterns'), findsOneWidget);

    await tester.tap(find.widgetWithText(Tab, 'Reports'));
    await settle();
    expect(find.text('Year by year'), findsOneWidget);
    expect(find.text('Money patterns'), findsNothing);

    await tester.runAsync(db.close);
  });
}
