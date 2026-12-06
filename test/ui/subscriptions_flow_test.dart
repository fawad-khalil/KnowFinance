import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:know_finance/data/app_database.dart';
import 'package:know_finance/data/finance_repository.dart';
import 'package:know_finance/main.dart';
import 'package:know_finance/models/entry.dart';
import 'package:know_finance/models/enums.dart';
import 'package:know_finance/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  testWidgets('lists subscriptions with their cost and sets up one found in the expenses', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    late AppDatabase db;
    late SharedPreferences prefs;
    await tester.runAsync(() async {
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      final repo = FinanceRepository(db);
      final subs = (await repo.categories()).firstWhere((c) => c.name == 'Subscriptions').id!;
      final n = DateTime.now();
      await repo.saveEntry(Entry(
          kind: EntryKind.expense, amount: 999, currency: 'PKR', homeCurrency: 'PKR', fxRate: 1,
          categoryId: subs, date: DateTime(n.year, n.month, n.day).subtract(const Duration(days: 5)), note: 'Spotify'));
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
    await tester.tap(find.text('Budget').last);
    await settle();
    await tester.tap(find.byTooltip('Subscriptions'));
    await settle();
    expect(find.text('Found in your expenses'), findsOneWidget);
    expect(find.text('Spotify'), findsOneWidget);

    // Set up the one found: the form comes filled in from the last payment.
    await tester.tap(find.byTooltip('Add Spotify'));
    await settle();
    expect(find.text('New subscription'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await settle();
    expect(find.text('Found in your expenses'), findsNothing);
    expect(find.text('Per month'), findsOneWidget);
    expect(find.text('PKR 999'), findsWidgets);
    expect(find.text('PKR 11,988'), findsOneWidget, reason: 'per year');

    // Add a yearly one by hand: the type is picked already.
    await tester.tap(find.text('Add'));
    await settle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Domain');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '6000');
    await tester.tap(find.text('month').last);
    await settle();
    await tester.tap(find.text('year').last);
    await settle();
    await tester.tap(find.text('Save'));
    await settle();
    expect(find.textContaining('Yearly · next'), findsOneWidget);
    expect(find.textContaining('PKR 500 a month'), findsOneWidget);
    expect(find.text('PKR 1,499'), findsOneWidget, reason: '999 + 500 a month');

    await tester.runAsync(db.close);
  });
}
