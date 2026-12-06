import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:know_finance/data/app_database.dart';
import 'package:know_finance/data/finance_repository.dart';
import 'package:know_finance/main.dart';
import 'package:know_finance/models/entry.dart';
import 'package:know_finance/models/enums.dart';
import 'package:know_finance/services/reminder_notifications.dart';
import 'package:know_finance/services/reminders.dart';
import 'package:know_finance/state/providers.dart';
import 'package:know_finance/state/reminder_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Keeps the last plan instead of scheduling it.
class _FakeNotifications implements ReminderNotifications {
  List<PlannedNotification> last = const [];

  @override
  Future<void> reschedule(List<PlannedNotification> plan) async => last = plan;
}

void main() {
  sqfliteFfiInit();

  testWidgets('finds a bill in the expenses, reminds about it and adds a reminder of your own', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    late AppDatabase db;
    late SharedPreferences prefs;
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    await tester.runAsync(() async {
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      // Late in the day, so today's reminders are still ahead whenever this runs.
      SharedPreferences.setMockInitialValues({'reminders_minute': 23 * 60 + 59});
      prefs = await SharedPreferences.getInstance();
      final repo = FinanceRepository(db);
      final cats = await repo.categories();
      final utilities = cats.firstWhere((c) => c.name == 'Utilities').id!;
      final groceries = cats.firstWhere((c) => c.name == 'Groceries').id!;
      // Paid monthly, the latest 10 days ago: due again in about 20 days.
      for (final m in [3, 2, 1]) {
        final d = DateTime(today.year, today.month - m, today.day - 10);
        await repo.saveEntry(Entry(
            kind: EntryKind.expense, amount: 4500, currency: 'PKR', homeCurrency: 'PKR', fxRate: 1,
            categoryId: utilities, date: d, note: 'K-Electric'));
      }
      await repo.saveEntry(Entry(
          kind: EntryKind.expense, amount: 300, currency: 'PKR', homeCurrency: 'PKR', fxRate: 1,
          categoryId: groceries, date: today.subtract(const Duration(days: 3)), note: 'Bread'));
    });

    final notifications = _FakeNotifications();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        preferencesProvider.overrideWithValue(prefs),
        reminderNotificationsProvider.overrideWithValue(notifications),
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
    await tester.tap(find.byTooltip('Reminders'));
    await settle();
    expect(find.text('Send reminders'), findsOneWidget);
    expect(find.text('Found in your expenses'), findsOneWidget);
    expect(find.text('K-Electric'), findsOneWidget);
    expect(find.text('Bread'), findsNothing);
    expect(notifications.last, isEmpty);

    // Set it up as a recurring payment: the form comes filled in.
    await tester.tap(find.byTooltip('Set up K-Electric'));
    await settle();
    await tester.tap(find.text('Add as a recurring payment'));
    await settle();
    expect(find.text('New recurring payment'), findsOneWidget);
    expect(find.text('Default (1 day before)'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await settle();
    expect(find.text('Found in your expenses'), findsNothing);
    expect(find.text('Coming up'), findsOneWidget);
    expect(find.textContaining('reminds 1 day before'), findsOneWidget);
    expect(notifications.last.first.title, 'K-Electric is due tomorrow');

    // A reminder of one's own, due today, once, reminding on the day.
    await tester.tap(find.text('Add'));
    await settle();
    await tester.enterText(find.widgetWithText(TextFormField, 'What to pay'), 'Car insurance');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount (optional)'), '42000');
    await tester.tap(find.text('month').last);
    await settle();
    await tester.tap(find.text("Doesn't repeat").last);
    await settle();
    await tester.tap(find.text('Default (1 day before)'));
    await settle();
    await tester.tap(find.text('On the day').last);
    await settle();
    await tester.tap(find.text('Save'));
    await settle();
    expect(find.text('Your reminders'), findsOneWidget);
    expect(find.text('Car insurance'), findsNWidgets(2), reason: 'coming up, and in its own list');
    expect(find.text('PKR 42,000'), findsWidgets);
    expect(notifications.last.map((p) => p.title), contains('Car insurance is due today'));

    // Turning reminders off clears what is scheduled.
    await tester.tap(find.text('Send reminders'));
    await settle();
    expect(notifications.last, isEmpty);
    expect(find.textContaining('no reminder'), findsWidgets);

    await tester.runAsync(db.close);
  });
}
