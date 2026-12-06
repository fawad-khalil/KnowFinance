import 'package:flutter_test/flutter_test.dart';
import 'package:know_finance/models/category.dart';
import 'package:know_finance/models/entry.dart';
import 'package:know_finance/models/enums.dart';
import 'package:know_finance/models/recurring_payment.dart';
import 'package:know_finance/services/subscriptions.dart';

void main() {
  final today = DateTime(2026, 12, 6);
  const subs = 7, rent = 3;
  final categories = {
    subs: const Category(id: subs, name: 'Subscriptions', kind: EntryKind.expense, bucket: Bucket.wants),
    rent: const Category(id: rent, name: 'Rent', kind: EntryKind.expense, bucket: Bucket.needs),
  };

  RecurringPayment payment(String name, double amount,
          {String currency = 'PKR', RepeatUnit unit = RepeatUnit.month, int every = 1, bool subscription = true,
          bool paused = false, DateTime? end, int category = subs}) =>
      RecurringPayment(
          name: name, categoryId: category, amount: amount, currency: currency, unit: unit, every: every,
          startDate: DateTime(2026, 1, 15), endDate: end, paused: paused, subscription: subscription,
          createdOn: DateTime(2026, 1, 1));

  Entry expense(String note, double amount, DateTime date, {int category = subs}) => Entry(
      kind: EntryKind.expense, amount: amount, currency: 'PKR', homeCurrency: 'PKR', fxRate: 1,
      categoryId: category, date: date, note: note);

  test('lists subscriptions with monthly and yearly cost in the home currency', () {
    final s = buildSubscriptions(
      payments: [
        payment('Netflix', 1500),
        payment('iCloud', 2.99, currency: 'USD'),
        payment('Domain', 6000, unit: RepeatUnit.year),
        payment('Gym', 2000, unit: RepeatUnit.week, every: 2),
        payment('Spotify', 999, paused: true),
        payment('Old app', 500, end: DateTime(2026, 6, 30)),
        payment('Adobe', 20, currency: 'EUR'),
        payment('House rent', 70000, subscription: false, category: rent),
      ],
      entries: const [],
      categories: categories,
      home: 'PKR',
      rates: {'USD': 280},
      today: today,
    );

    expect(s.lines.map((l) => l.payment.name), ['Gym', 'Netflix', 'iCloud', 'Domain', 'Adobe', 'Old app', 'Spotify'],
        reason: 'active ones by monthly cost, the one without a rate last among them, then the inactive ones by name');
    final byName = {for (final l in s.lines) l.payment.name: l};
    expect(byName['Netflix']!.next, DateTime(2026, 12, 15));
    expect(byName['Netflix']!.monthly, 1500);
    expect(byName['Netflix']!.yearly, 18000);
    expect(byName['iCloud']!.monthly, closeTo(837.2, 0.01));
    expect(byName['Domain']!.monthly, 500);
    expect(byName['Gym']!.yearly, closeTo(2000 * 365.25 / 14, 0.01));
    expect(byName['Spotify']!.active, isFalse);
    expect(byName['Old app']!.active, isFalse);
    expect(byName['Adobe']!.monthly, isNull);
    expect(s.activeCount, 5);
    expect(s.missingRates, 1);
    expect(s.monthlyTotal, closeTo(1500 + 837.2 + 500 + 2000 * 365.25 / 14 / 12, 0.01));
    expect(s.yearlyTotal, closeTo(s.monthlyTotal * 12, 0.001));
  });

  test('a payment already logged or skipped today shows its following date as next', () {
    final netflix = RecurringPayment(
        id: 1, name: 'Netflix', categoryId: subs, amount: 1500, currency: 'PKR', startDate: DateTime(2026, 1, 6),
        subscription: true, createdOn: DateTime(2026, 1, 1));
    final domain = RecurringPayment(
        id: 2, name: 'Domain', categoryId: subs, amount: 6000, currency: 'PKR', unit: RepeatUnit.year,
        startDate: today, subscription: true, createdOn: today);
    List<DateTime?> next(List<RecurringPost> posts) => buildSubscriptions(
            payments: [netflix, domain], posts: posts, entries: const [], categories: categories, home: 'PKR',
            rates: const {}, today: today)
        .lines
        .map((l) => l.next)
        .toList();
    expect(next(const []), [today, today]);
    expect(next([RecurringPost(recurringId: 2, due: today, entryId: 9), RecurringPost(recurringId: 1, due: today, skipped: true)]),
        [DateTime(2027, 1, 6), DateTime(2027, 12, 6)], reason: 'Netflix first, being dearer per month');
  });

  test('finds subscription expenses that are not set up yet', () {
    final s = buildSubscriptions(
      payments: [payment('Netflix', 1500)],
      entries: [
        expense('Netflix', 1500, DateTime(2026, 12, 3)),
        expense('ChatGPT Plus', 5600, DateTime(2026, 10, 20)),
        expense('chatgpt  plus', 5800, DateTime(2026, 11, 20)),
        expense('YouTube Premium', 479, DateTime(2026, 11, 28)),
        expense('Old thing', 100, DateTime(2026, 6, 1)),
        expense('', 300, DateTime(2026, 11, 1)),
        expense('Landlord', 70000, DateTime(2026, 12, 2), category: rent),
      ],
      categories: categories,
      home: 'PKR',
      rates: const {},
      today: today,
    );
    expect(s.untracked.map((u) => (u.name, u.amount, u.times)), [
      ('YouTube Premium', 479.0, 1),
      ('chatgpt  plus', 5800.0, 2),
    ]);
    expect(s.untracked.last.lastPaid, DateTime(2026, 11, 20));
    expect(s.untracked.first.categoryId, subs);
  });

  test('is empty with nothing to show', () {
    final s = buildSubscriptions(
        payments: [payment('House rent', 70000, subscription: false, category: rent)],
        entries: const [], categories: categories, home: 'PKR', rates: const {}, today: today);
    expect(s.isEmpty, isTrue);
    expect(s.monthlyTotal, 0);
  });
}
