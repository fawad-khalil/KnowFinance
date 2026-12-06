import '../models/category.dart';
import '../models/entry.dart';
import '../models/enums.dart';
import '../models/recurring_payment.dart';
import 'analytics.dart' show normalizeNote;

/// One subscribed service and what it costs.
class SubscriptionLine {
  const SubscriptionLine({required this.payment, this.next, this.monthly, this.yearly});

  final RecurringPayment payment;

  /// The next due date from today that hasn't been paid or skipped, or
  /// null when paused or ended.
  final DateTime? next;

  /// What it comes to per month and per year in the home currency, or null
  /// when its currency has no rate.
  final double? monthly;
  final double? yearly;

  bool get active => next != null;
}

/// A service paid under the Subscriptions expense type that isn't set up as
/// a recurring payment yet, from its latest expense.
class UntrackedSubscription {
  const UntrackedSubscription({
    required this.name,
    required this.categoryId,
    required this.amount,
    required this.currency,
    required this.lastPaid,
    required this.times,
  });

  final String name;
  final int categoryId;
  final double amount;
  final String currency;
  final DateTime lastPaid;

  /// How many payments for it are in the look-back window.
  final int times;
}

class SubscriptionsOverview {
  const SubscriptionsOverview({
    required this.lines,
    required this.untracked,
    required this.home,
    required this.monthlyTotal,
    required this.yearlyTotal,
    required this.missingRates,
  });

  /// Active ones first, the dearest per month at the top; then paused and
  /// ended ones by name.
  final List<SubscriptionLine> lines;
  final List<UntrackedSubscription> untracked;
  final String home;

  /// What the active subscriptions cost per month and per year.
  final double monthlyTotal;
  final double yearlyTotal;

  /// Active subscriptions left out of the totals for want of a rate.
  final int missingRates;

  int get activeCount => lines.where((l) => l.active).length;
  bool get isEmpty => lines.isEmpty && untracked.isEmpty;
}

/// How far back expenses are searched for untracked subscriptions.
const untrackedLookbackDays = 100;

/// Lists the recurring payments marked as subscriptions with their monthly
/// and yearly cost in [home], converted with [rates] (currency to home), and
/// the subscription expenses of the last [untrackedLookbackDays] days that
/// no recurring payment covers.
SubscriptionsOverview buildSubscriptions({
  required List<RecurringPayment> payments,
  List<RecurringPost> posts = const [],
  required List<Entry> entries,
  required Map<int, Category> categories,
  required String home,
  required Map<String, double> rates,
  required DateTime today,
}) {
  double? rate(String c) => c == home ? 1 : rates[c];

  final lines = <SubscriptionLine>[];
  var monthly = 0.0, missing = 0;
  final settled = <int, Set<String>>{};
  for (final p in posts) {
    settled.putIfAbsent(p.recurringId, () => {}).add(dateKey(p.due));
  }
  for (final p in payments.where((p) => p.subscription)) {
    final r = rate(p.currency);
    final yearly = r == null ? null : p.amount * r * p.timesPerYear;
    final line = SubscriptionLine(
      payment: p,
      next: p.nextDue(today, settled: settled[p.id] ?? const {}),
      monthly: yearly == null ? null : yearly / 12,
      yearly: yearly,
    );
    lines.add(line);
    if (!line.active) continue;
    if (line.monthly == null) {
      missing++;
    } else {
      monthly += line.monthly!;
    }
  }
  lines.sort((a, b) {
    if (a.active != b.active) return a.active ? -1 : 1;
    if (a.active && (b.monthly ?? 0) != (a.monthly ?? 0)) return (b.monthly ?? 0).compareTo(a.monthly ?? 0);
    return a.payment.name.toLowerCase().compareTo(b.payment.name.toLowerCase());
  });

  final known = {for (final p in payments) normalizeNote(p.name)};
  final subscriptionTypes = {
    for (final c in categories.values)
      if (c.kind == EntryKind.expense && !c.isSystem && c.name.toLowerCase() == 'subscriptions') c.id!,
  };
  final since = today.subtract(const Duration(days: untrackedLookbackDays));
  final groups = <String, List<Entry>>{};
  for (final e in entries) {
    if (e.kind != EntryKind.expense || !subscriptionTypes.contains(e.categoryId)) continue;
    if (e.date.isBefore(since) || e.date.isAfter(today)) continue;
    final key = normalizeNote(e.note);
    if (key.isEmpty || known.contains(key)) continue;
    groups.putIfAbsent(key, () => []).add(e);
  }
  final untracked = [
    for (final g in groups.values)
      () {
        final latest = g.reduce((a, b) => b.date.isAfter(a.date) ? b : a);
        return UntrackedSubscription(
          name: latest.note.trim(),
          categoryId: latest.categoryId,
          amount: latest.amount,
          currency: latest.currency,
          lastPaid: latest.date,
          times: g.length,
        );
      }(),
  ]..sort((a, b) => b.lastPaid.compareTo(a.lastPaid));

  return SubscriptionsOverview(
    lines: lines,
    untracked: untracked,
    home: home,
    monthlyTotal: monthly,
    yearlyTotal: monthly * 12,
    missingRates: missing,
  );
}
