import 'package:intl/intl.dart';

import '../models/category.dart';
import '../models/currency.dart';
import '../models/entry.dart';
import '../models/enums.dart';
import '../models/recurring_payment.dart';
import '../models/reminder.dart';
import 'analytics.dart' show normalizeNote;

/// When reminders go out: how many days before a due date, at what time of
/// day, and whether they go out at all.
class ReminderSettings {
  const ReminderSettings({this.enabled = true, this.daysBefore = 1, this.minuteOfDay = 9 * 60});

  final bool enabled;
  final int daysBefore;
  final int minuteOfDay;

  /// The days ahead for a payment or reminder whose own choice is [own],
  /// or null when it sends none.
  int? daysFor(int? own) => switch (own) {
        null => daysBefore,
        reminderOff => null,
        final d => d,
      };
}

/// "On the day", "1 day before", "7 days before".
String remindLabel(int days) => switch (days) {
      0 => 'On the day',
      1 => '1 day before',
      _ => '$days days before',
    };

/// The days-before choices offered in pickers.
const remindChoices = [0, 1, 2, 3, 5, 7];

enum ReminderSource { payment, subscription, custom }

/// One due date coming up (or a manual payment still unpaid), from a
/// recurring payment or a reminder the user added.
class UpcomingReminder {
  const UpcomingReminder({
    required this.title,
    required this.due,
    required this.source,
    this.amount,
    this.currency,
    this.categoryId,
    this.remindDays,
    this.payment,
    this.reminder,
  });

  final String title;
  final DateTime due;
  final ReminderSource source;
  final double? amount;
  final String? currency;
  final int? categoryId;

  /// Days ahead its reminder goes out, or null when it sends none.
  final int? remindDays;
  final RecurringPayment? payment;
  final Reminder? reminder;

  /// Logged on its own on the due date, so the reminder is only a heads-up.
  bool get autoLogged => payment?.autoPost ?? false;

  bool overdue(DateTime today) => due.isBefore(today);

  /// When its notification goes out, or null when it sends none.
  DateTime? remindAt(int minuteOfDay) {
    final days = remindDays;
    if (days == null) return null;
    return DateTime(due.year, due.month, due.day - days, minuteOfDay ~/ 60, minuteOfDay % 60);
  }
}

/// How far back unpaid manual payments are still listed as overdue.
const overdueLookbackDays = 45;

/// Due dates from [today] to [until] (inclusive) of recurring [payments]
/// that haven't been paid or skipped, manual ones still unpaid from the
/// last [overdueLookbackDays] days, and the user's own [reminders]; soonest
/// first. [posts] must cover the paid and skipped dates over that span.
List<UpcomingReminder> upcomingReminders({
  required List<RecurringPayment> payments,
  required List<RecurringPost> posts,
  required List<Reminder> reminders,
  required ReminderSettings settings,
  required DateTime today,
  required DateTime until,
}) {
  final settled = <int, Set<String>>{};
  for (final p in posts) {
    settled.putIfAbsent(p.recurringId, () => {}).add(dateKey(p.due));
  }
  final out = <UpcomingReminder>[];
  final overdueFrom = today.subtract(const Duration(days: overdueLookbackDays));
  for (final p in payments) {
    if (p.paused) continue;
    // Automatic ones are logged on the day, so only manual ones can be late.
    // Dates before the payment was set up were logged by hand already.
    var from = today;
    if (!p.autoPost) from = p.createdOn.isAfter(overdueFrom) ? p.createdOn : overdueFrom;
    for (final d in p.dueDates(from, until)) {
      if (settled[p.id]?.contains(dateKey(d)) ?? false) continue;
      out.add(UpcomingReminder(
        title: p.name,
        due: d,
        source: p.subscription ? ReminderSource.subscription : ReminderSource.payment,
        amount: p.amount,
        currency: p.currency,
        categoryId: p.categoryId,
        remindDays: settings.daysFor(p.remindDays),
        payment: p,
      ));
    }
  }
  for (final r in reminders) {
    for (final d in r.dueDates(today, until)) {
      out.add(UpcomingReminder(
        title: r.title,
        due: d,
        source: ReminderSource.custom,
        amount: r.amount,
        currency: r.currency,
        categoryId: r.categoryId,
        remindDays: settings.daysFor(r.remindDays),
        reminder: r,
      ));
    }
  }
  out.sort((a, b) {
    final c = a.due.compareTo(b.due);
    return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return out;
}

/// "today", "tomorrow", "in 5 days", "yesterday", "3 days ago".
String dueInWords(DateTime due, DateTime today) {
  final days = DateTime.utc(due.year, due.month, due.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  return switch (days) {
    0 => 'today',
    1 => 'tomorrow',
    -1 => 'yesterday',
    > 1 => 'in $days days',
    _ => '${-days} days ago',
  };
}

/// A local notification to schedule.
class PlannedNotification {
  const PlannedNotification({required this.id, required this.at, required this.title, required this.body});

  final int id;
  final DateTime at;
  final String title;
  final String body;
}

/// iOS keeps at most 64 pending notifications per app; staying under it
/// leaves room, and the plan is redone every time the app opens.
const maxPlannedNotifications = 60;

/// The notifications for [upcoming] that go out after [now], soonest first.
List<PlannedNotification> planNotifications(List<UpcomingReminder> upcoming, ReminderSettings settings, DateTime now,
    {int max = maxPlannedNotifications}) {
  if (!settings.enabled) return const [];
  final timed = <(DateTime, UpcomingReminder)>[
    for (final u in upcoming)
      if (u.remindAt(settings.minuteOfDay) case final at? when at.isAfter(now)) (at, u),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [
    for (final (i, (at, u)) in timed.take(max).indexed)
      PlannedNotification(
        id: i,
        at: at,
        title: '${u.title} is due ${dueInWords(u.due, DateTime(at.year, at.month, at.day))}',
        body: [
          if (u.amount case final a? when a > 0) formatMoney(a, u.currency ?? ''),
          DateFormat('EEE d MMM').format(u.due),
          if (u.payment != null) u.autoLogged ? 'logged automatically' : 'mark it paid on the Budget tab',
          if (u.reminder?.note case final n? when n.trim().isNotEmpty) n.trim(),
        ].join(' · '),
      ),
  ];
}

/// A payment that looks like it repeats, found in the expenses but not set
/// up as a recurring payment or reminder yet.
class FoundPayment {
  const FoundPayment({
    required this.key,
    required this.name,
    required this.categoryId,
    required this.kindLabel,
    required this.amount,
    required this.currency,
    required this.varies,
    required this.every,
    required this.unit,
    required this.lastPaid,
    required this.next,
    required this.times,
    required this.subscription,
  });

  /// Its normalised note, for remembering a dismissal.
  final String key;
  final String name;
  final int categoryId;

  /// "Subscription", "Utility bill" or the expense type's name.
  final String kindLabel;

  /// The latest amount, and whether earlier ones differed by over 10%.
  final double amount;
  final String currency;
  final bool varies;

  final int every;
  final RepeatUnit unit;
  final DateTime lastPaid;

  /// When the next one is expected, from today on.
  final DateTime next;

  /// Payments found for it.
  final int times;
  final bool subscription;

  String get scheduleLabel => every == 1 ? unit.adverb[0].toUpperCase() + unit.adverb.substring(1) : 'Every $every ${unit.label}s';
}

/// How far back expenses are searched for payments that repeat.
const findLookbackDays = 400;

/// Expense types whose payments are bills by nature, so two on a regular
/// schedule are enough (three for any other type). Lower case.
const billTypes = {'subscriptions', 'utilities', 'mobile & internet', 'rent', 'education'};
const utilityTypes = {'utilities', 'mobile & internet'};

/// The schedules a run of payments can match, with their length in days.
const _cadences = <(double, int, RepeatUnit)>[
  (7, 1, RepeatUnit.week),
  (14, 2, RepeatUnit.week),
  (30.44, 1, RepeatUnit.month),
  (91.3, 3, RepeatUnit.month),
  (182.6, 6, RepeatUnit.month),
  (365.25, 1, RepeatUnit.year),
];

/// Looks through [entries] for expenses with the same note paid on a
/// regular schedule (weekly, monthly, quarterly, yearly) that no recurring
/// payment or reminder covers and that the user hasn't [dismissed]. A
/// single payment under Subscriptions counts too, taken as monthly, as on
/// the Subscriptions screen. Ones that stopped (no payment for over one and
/// a half schedules) are left out. Most recently paid first.
List<FoundPayment> findRecurringPayments({
  required List<Entry> entries,
  required Map<int, Category> categories,
  required List<RecurringPayment> payments,
  required List<Reminder> reminders,
  Set<String> dismissed = const {},
  required DateTime today,
}) {
  final known = {
    for (final p in payments) normalizeNote(p.name),
    for (final r in reminders) normalizeNote(r.title),
    ...dismissed,
  };
  final since = today.subtract(const Duration(days: findLookbackDays));
  final groups = <String, List<Entry>>{};
  for (final e in entries) {
    if (e.kind != EntryKind.expense || e.isLoan) continue;
    final cat = categories[e.categoryId];
    if (cat == null || cat.isSystem) continue;
    if (e.date.isBefore(since) || e.date.isAfter(today)) continue;
    final key = normalizeNote(e.note);
    if (key.isEmpty || known.contains(key)) continue;
    groups.putIfAbsent(key, () => []).add(e);
  }

  final out = <FoundPayment>[];
  for (final MapEntry(:key, value: list) in groups.entries) {
    list.sort((a, b) => a.date.compareTo(b.date));
    final latest = list.last;
    final type = categories[latest.categoryId]!.name.toLowerCase();
    // One payment a day at most: two on a day are a split, not a schedule.
    final days = <DateTime>[];
    for (final e in list) {
      final d = DateTime(e.date.year, e.date.month, e.date.day);
      if (days.isEmpty || d != days.last) days.add(d);
    }
    (double, int, RepeatUnit)? cadence;
    if (days.length == 1) {
      if (type == 'subscriptions' && today.difference(days.single).inDays <= 100) cadence = _cadences[2];
    } else if (days.length >= (billTypes.contains(type) ? 2 : 3)) {
      cadence = _fit([for (var i = 1; i < days.length; i++) days[i].difference(days[i - 1]).inDays.toDouble()]);
    }
    if (cadence == null) continue;
    final (length, every, unit) = cadence;
    if (today.difference(days.last).inDays > length * 1.5 + 3) continue;

    final schedule = RecurringPayment(
        name: '', categoryId: 0, amount: 0, currency: '', every: every, unit: unit, startDate: days.last, createdOn: today);
    final next = schedule.dueDates(today.isAfter(days.last) ? today : days.last.add(const Duration(days: 1)),
        DateTime(today.year + 2, today.month, today.day));
    if (next.isEmpty) continue;
    final amounts = list.map((e) => e.amount);
    final lo = amounts.reduce((a, b) => a < b ? a : b), hi = amounts.reduce((a, b) => a > b ? a : b);
    out.add(FoundPayment(
      key: key,
      name: latest.note.trim(),
      categoryId: latest.categoryId,
      kindLabel: type == 'subscriptions'
          ? 'Subscription'
          : utilityTypes.contains(type)
              ? 'Utility bill'
              : categories[latest.categoryId]!.name,
      amount: latest.amount,
      currency: latest.currency,
      varies: lo > 0 && hi / lo > 1.1,
      every: every,
      unit: unit,
      lastPaid: latest.date,
      next: next.first,
      times: list.length,
      subscription: type == 'subscriptions',
    ));
  }
  out.sort((a, b) => b.lastPaid.compareTo(a.lastPaid));
  return out;
}

/// The schedule that the gaps between payments (in days) follow: their
/// median is close to it, and at least two thirds of them are close to it
/// or to twice it (a month paid late into the next one).
(double, int, RepeatUnit)? _fit(List<double> gaps) {
  final sorted = [...gaps]..sort();
  final median = sorted[sorted.length ~/ 2];
  for (final c in _cadences) {
    final tolerance = c.$1 < 10 ? 1.5 : c.$1 * 0.2;
    if ((median - c.$1).abs() > tolerance) continue;
    final fits = gaps.where((g) => (g - c.$1).abs() <= tolerance || (g - 2 * c.$1).abs() <= tolerance).length;
    if (fits * 3 >= gaps.length * 2) return c;
  }
  return null;
}
