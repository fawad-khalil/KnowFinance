// Renders the main screens with the app's sample data to a PNG for eyeballing
// layout. Skipped unless SCREENSHOT_DIR is set.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:know_finance/data/app_database.dart';
import 'package:know_finance/data/finance_repository.dart';
import 'package:know_finance/data/sample_data.dart';
import 'package:know_finance/main.dart';
import 'package:know_finance/models/entry_filter.dart';
import 'package:know_finance/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _dir = Platform.environment['SCREENSHOT_DIR'];

Future<void> _loadFonts() async {
  final root = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(Future.value(ByteData.sublistView(File('$root/Roboto-$w.ttf').readAsBytesSync())));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(File('$root/MaterialIcons-Regular.otf').readAsBytesSync())));
  await icons.load();
}

void main() {
  sqfliteFfiInit();

  for (final (tab, dark) in [
    for (final t in ['Entries', 'Insights', 'Money flow', 'Raast', 'Budget', 'Assets', 'Gold', 'Loans', 'Reports']) ...[(t, false), (t, true)],
  ]) {
    testWidgets('$tab screenshot ${dark ? 'dark' : 'light'}', skip: _dir == null, (tester) async {
      // Entries is a long list; a phone-sized frame shows the summary card in context.
      tester.view.physicalSize = Size(1080, tab == 'Entries' ? 2340 : 7600);
      tester.view.devicePixelRatio = 2.6;
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      late AppDatabase db;
      late SharedPreferences prefs;
      await tester.runAsync(() async {
        await _loadFonts();
        db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
        SharedPreferences.setMockInitialValues({});
        prefs = await SharedPreferences.getInstance();
        final repo = FinanceRepository(db);
        await seedSampleData(repo);
      });
      final scope = ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          preferencesProvider.overrideWithValue(prefs),
        ],
        child: const KnowFinanceApp(),
      );
      await tester.pumpWidget(scope);
      final container = ProviderScope.containerOf(tester.element(find.byType(KnowFinanceApp)));
      // Entries keeps the default "This month" so its summary reads like a normal month.
      if (tab != 'Entries') container.read(filterProvider.notifier).update((f) => f.copyWith(preset: DatePreset.allTime));
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      // "Gold" is the gold asset's own page, opened from the Assets list.
      final analytics = const {'Insights', 'Money flow', 'Raast', 'Reports'}.contains(tab);
      await tester.tap(find.text(switch (tab) { 'Gold' || 'Loans' => 'Assets', _ when analytics => 'Analytics', _ => tab }).last);
      await settle();
      // Insights and Reports are sub-tabs at the top of Analytics.
      if (analytics) {
        await tester.tap(find.widgetWithText(Tab, tab == 'Reports' ? 'Reports' : 'Insights'));
        await settle();
      }
      if (tab == 'Money flow' || tab == 'Raast') {
        await tester.tap(find.text('Money patterns'));
        await settle();
      }
      if (tab == 'Raast') {
        await tester.tap(find.text('Raast').last);
        await settle();
      }
      if (tab == 'Loans') {
        await tester.tap(find.text('Loans').last);
        await settle();
      }
      if (tab == 'Gold') {
        await tester.tap(find.widgetWithText(ListTile, 'Gold'));
        await settle();
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_dir/${tab.toLowerCase().replaceAll(' ', '_')}_${dark ? 'dark' : 'light'}.png'));
      await tester.runAsync(db.close);
    });
  }
}
