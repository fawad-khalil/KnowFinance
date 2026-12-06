import 'package:flutter_test/flutter_test.dart';
import 'package:know_finance/data/app_database.dart';
import 'package:know_finance/data/finance_repository.dart';
import 'package:know_finance/models/category.dart';
import 'package:know_finance/models/entry.dart';
import 'package:know_finance/models/enums.dart';
import 'package:know_finance/models/recurring_payment.dart';
import 'package:know_finance/models/reminder.dart';
import 'package:know_finance/services/reminders.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final today = DateTime(2026, 12, 6);
  const subs = 7, utilities = 3, dining = 9, groceries = 4;
  final categories = {
    subs: const Category(id: subs, name: 'Subscriptions', kind: EntryKind.expense, bucket: Bucket.wants),
    utilities: const Category(id: utilities, name: 'Utilities', kind: EntryKind.expense, bucket: Bucket.needs),
    dining: const Category(id: dining, name: 'Dining out', kind: EntryKind.expense, bucket: Bucket.wants),
    groceries: const Category(id: groceries, name: 'Groceries', kind: EntryKind.expense, bucket: Bucket.needs),
  };

  RecurringPayment payment(String name,
          {int? id, bool autoPost = true, bool subscription = false, int? remindDays, DateTime? start, bool paused = false}) =>
      RecurringPayment(
          id: id, name: name, categoryId: utilities, amount: 5000, currency: 'PKR', startDate: start ?? DateTime(2026, 1, 10),
          autoPost: autoPost, subscription: subscription, remindDays: remindDays, paused: paused,
          createdOn: DateTime(2026, 1, 1));

  Entry expense(String note, double amount, DateTime date, int category) => Entry(
      kind: EntryKind.expense, amount: amount, currency: 'PKR', homeCurrency: 'PKR', fxRate: 1,
      categoryId: category, date: date, note: note);

  group('upcoming', () {
    test('lists unpaid due dates from payments and own reminders, soonest first', () {
      final list = upcomingReminders(
        payments: [
          payment('K-Electric', id: 1, autoPost: false, start: DateTime(2026, 1, 3)),
          payment('Netflix', id: 2, subscription: true, start: DateTime(2026, 1, 20), remindDays: 3),
          payment('Gym', id: 3, paused: true),
          payment('Water', id: 4, remindDays: reminderOff, start: DateTime(2026, 1, 8)),
        ],
        posts: [
          RecurringPost(recurringId: 1, due: DateTime(2026, 11, 3)),
          RecurringPost(recurringId: 4, due: DateTime(2026, 12, 8), skipped: true),
        ],
        reminders: [
          Reminder(title: 'Car insurance', date: DateTime(2026, 12, 15), createdOn: today),
          Reminder(title: 'Old fee', date: DateTime(2026, 11, 1), createdOn: today),
        ],
        settings: const ReminderSettings(daysBefore: 2),
        today: today,
        until: DateTime(2027, 1, 10),
      );
      expect([for (final u in list) '${u.title} ${dateKey(u.due)} ${u.remindDays}'], [
        'K-Electric 2026-12-03 2', // manual and still unpaid
        'Car insurance 2026-12-15 2',
        'Netflix 2026-12-20 3',
        'K-Electric 2027-01-03 2',
        'Water 2027-01-08 null',
      ]);
      expect(list.first.overdue(today), isTrue);
      expect(list.firstWhere((u) => u.title == 'Netflix').source, ReminderSource.subscription);
    });

    test('plans notifications at the chosen time, skipping past and turned-off ones', () {
      final list = upcomingReminders(
        payments: [payment('K-Electric', id: 1, autoPost: false, start: DateTime(2026, 1, 7))],
        posts: const [],
        reminders: [
          Reminder(title: 'Card bill', amount: 20000, currency: 'PKR', date: DateTime(2026, 12, 6), remindDays: 0,
              unit: RepeatUnit.month, note: 'Pay from HBL', createdOn: today),
          Reminder(title: 'Muted', date: DateTime(2026, 12, 9), remindDays: reminderOff, createdOn: today),
        ],
        settings: const ReminderSettings(),
        today: today,
        until: DateTime(2027, 1, 10),
      );
      final plan = planNotifications(list, const ReminderSettings(minuteOfDay: 9 * 60 + 30), DateTime(2026, 12, 6, 8));
      expect([for (final n in plan) '${n.at} ${n.title}'], [
        '2026-12-06 09:30:00.000 Card bill is due today',
        '2026-12-06 09:30:00.000 K-Electric is due tomorrow',
        '2027-01-06 09:30:00.000 Card bill is due today',
        '2027-01-06 09:30:00.000 K-Electric is due tomorrow',
      ]);
      expect(plan.first.body, 'PKR 20,000 · Sun 6 Dec · Pay from HBL');
      expect(plan[1].body, contains('mark it paid'));
      expect([for (final n in plan) n.id], [0, 1, 2, 3]);
      expect(planNotifications(list, const ReminderSettings(enabled: false), DateTime(2026, 12, 6)), isEmpty);
    });
  });

  group('finding payments that repeat', () {
    List<FoundPayment> find(List<Entry> entries, {List<RecurringPayment> payments = const [], Set<String> dismissed = const {}}) =>
        findRecurringPayments(
            entries: entries, categories: categories, payments: payments, reminders: const [], dismissed: dismissed, today: today);

    test('finds monthly bills, varying amounts and all', () {
      final found = find([
        for (final (m, amt) in [(9, 4200.0), (10, 5100.0), (11, 4800.0)]) expense('K-Electric', amt, DateTime(2026, m, 12), utilities),
      ]);
      expect(found, hasLength(1));
      final f = found.single;
      expect((f.name, f.kindLabel, f.unit, f.every, f.varies, f.times), ('K-Electric', 'Utility bill', RepeatUnit.month, 1, true, 3));
      expect(f.next, DateTime(2026, 12, 12));
    });

    test('two payments are enough for a bill type, three for any other', () {
      final found = find([
        expense('PTCL', 3000, DateTime(2026, 10, 25), utilities),
        expense('PTCL', 3000, DateTime(2026, 11, 25), utilities),
        expense('Kolachi', 9000, DateTime(2026, 10, 2), dining),
        expense('Kolachi', 9000, DateTime(2026, 11, 2), dining),
        expense('Milk man', 6000, DateTime(2026, 9, 1), groceries),
        expense('Milk man', 6000, DateTime(2026, 10, 1), groceries),
        expense('milk  man', 6000, DateTime(2026, 11, 1), groceries),
      ]);
      expect([for (final f in found) '${f.name} ${f.kindLabel}'], ['PTCL Utility bill', 'milk  man Groceries']);
    });

    test('a single subscription payment counts as monthly', () {
      final found = find([expense('Spotify', 999, DateTime(2026, 11, 20), subs)]);
      expect(found.single.kindLabel, 'Subscription');
      expect(found.single.subscription, isTrue);
      expect(found.single.next, DateTime(2026, 12, 20));
    });

    test('finds yearly and weekly ones, and a month paid late counts', () {
      final found = find([
        expense('Domain', 6000, DateTime(2025, 12, 20), subs),
        expense('Domain', 6000, DateTime(2026, 12, 1), subs),
        for (var d = 0; d < 5; d++) expense('Maid', 2500, DateTime(2026, 11, 2 + 7 * d), groceries),
        expense('Fees', 15000, DateTime(2026, 6, 10), utilities),
        expense('Fees', 15000, DateTime(2026, 7, 10), utilities),
        expense('Fees', 15000, DateTime(2026, 9, 11), utilities), // August skipped
        expense('Fees', 15000, DateTime(2026, 10, 10), utilities),
        expense('Fees', 15000, DateTime(2026, 11, 10), utilities),
      ]);
      final byName = {for (final f in found) f.name: f};
      expect(byName['Domain']!.unit, RepeatUnit.year);
      expect(byName['Domain']!.next, DateTime(2027, 12, 1));
      expect(byName['Maid']!.unit, RepeatUnit.week);
      expect(byName['Maid']!.next, DateTime(2026, 12, 7));
      expect(byName['Fees']!.unit, RepeatUnit.month);
    });

    test('leaves out irregular, stopped, covered and dismissed ones', () {
      final found = find([
        for (final d in [DateTime(2026, 8, 1), DateTime(2026, 8, 9), DateTime(2026, 10, 20), DateTime(2026, 11, 2)])
          expense('Imtiaz', 8000, d, groceries),
        expense('Old gym', 3000, DateTime(2026, 6, 5), utilities),
        expense('Old gym', 3000, DateTime(2026, 7, 5), utilities),
        expense('Rent', 70000, DateTime(2026, 10, 1), utilities),
        expense('Rent', 70000, DateTime(2026, 11, 1), utilities),
        expense('SSGC', 900, DateTime(2026, 10, 15), utilities),
        expense('SSGC', 900, DateTime(2026, 11, 15), utilities),
      ], payments: [payment('rent')], dismissed: {'ssgc'});
      expect(found, isEmpty);
    });
  });

  test('reminders and the payment setting are saved', () async {
    sqfliteFfiInit();
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(db.close);
    final repo = FinanceRepository(db);
    final id = await repo.saveReminder(Reminder(
        title: 'Car insurance', amount: 42000, currency: 'PKR', date: DateTime(2027, 3, 1), unit: RepeatUnit.year,
        remindDays: 7, note: 'EFU', createdOn: today));
    var r = (await repo.reminders()).single;
    expect((r.id, r.title, r.amount, r.unit, r.remindDays, r.note), (id, 'Car insurance', 42000.0, RepeatUnit.year, 7, 'EFU'));
    await repo.saveReminder(r.copyWith(unit: () => null, remindDays: () => null));
    r = (await repo.reminders()).single;
    expect((r.unit, r.remindDays, r.nextDue(today)), (null, null, DateTime(2027, 3, 1)));
    await repo.deleteReminder(id);
    expect(await repo.reminders(), isEmpty);

    final cat = (await repo.categories()).first.id!;
    final pid = await repo.saveRecurring(RecurringPayment(
        name: 'Rent', categoryId: cat, amount: 1, currency: 'PKR', startDate: today, remindDays: reminderOff, createdOn: today));
    expect((await repo.recurringPayments()).single.remindDays, reminderOff);
    expect(pid, isPositive);
  });
}
