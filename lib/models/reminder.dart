import 'entry.dart' show dateKey;
import 'recurring_payment.dart';

/// Something to be reminded of that isn't set up as a recurring payment:
/// a one-off fee, a bill paid in cash, a card's due date. It only reminds;
/// nothing is logged for it.
class Reminder {
  const Reminder({
    this.id,
    required this.title,
    this.amount,
    this.currency,
    this.categoryId,
    required this.date,
    this.every = 1,
    this.unit,
    this.remindDays,
    this.note = '',
    required this.createdOn,
  });

  final int? id;
  final String title;

  /// What it usually comes to, when known.
  final double? amount;
  final String? currency;

  /// The expense type it is paid under, when known (set for ones found in
  /// the expenses).
  final int? categoryId;

  /// The (first) due date.
  final DateTime date;

  /// Repeats every [every] [unit]s from [date], or happens once when
  /// [unit] is null.
  final int every;
  final RepeatUnit? unit;

  /// Days before each due date to remind: null follows the setting,
  /// [reminderOff] sends none, 0 is on the day.
  final int? remindDays;
  final String note;
  final DateTime createdOn;

  bool get repeats => unit != null;

  String get scheduleLabel => switch (unit) {
        null => 'Once',
        final u => every == 1 ? u.adverb[0].toUpperCase() + u.adverb.substring(1) : 'Every $every ${u.label}s',
      };

  /// Due dates from [from] to [to], both inclusive. Repeating ones use the
  /// same calendar rules as recurring payments.
  List<DateTime> dueDates(DateTime from, DateTime to) {
    final u = unit;
    if (u == null) return date.isBefore(from) || date.isAfter(to) ? const [] : [date];
    return RecurringPayment(
      name: title,
      categoryId: categoryId ?? 0,
      amount: amount ?? 0,
      currency: currency ?? '',
      every: every,
      unit: u,
      startDate: date,
      createdOn: createdOn,
    ).dueDates(from, to);
  }

  /// The first due date from [today] on, or null when a one-off has passed.
  DateTime? nextDue(DateTime today) {
    final d = dueDates(today, DateTime(today.year + 3, today.month, today.day));
    return d.isEmpty ? null : d.first;
  }

  Reminder copyWith({
    String? title,
    double? Function()? amount,
    String? Function()? currency,
    int? Function()? categoryId,
    DateTime? date,
    int? every,
    RepeatUnit? Function()? unit,
    int? Function()? remindDays,
    String? note,
  }) =>
      Reminder(
        id: id,
        title: title ?? this.title,
        amount: amount != null ? amount() : this.amount,
        currency: currency != null ? currency() : this.currency,
        categoryId: categoryId != null ? categoryId() : this.categoryId,
        date: date ?? this.date,
        every: every ?? this.every,
        unit: unit != null ? unit() : this.unit,
        remindDays: remindDays != null ? remindDays() : this.remindDays,
        note: note ?? this.note,
        createdOn: createdOn,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'amount': amount,
        'currency': currency,
        'category_id': categoryId,
        'due_date': dateKey(date),
        'every': every,
        'unit': unit?.name,
        'remind_days': remindDays,
        'note': note,
        'created_on': dateKey(createdOn),
      };

  factory Reminder.fromMap(Map<String, Object?> m) => Reminder(
        id: m['id'] as int,
        title: m['title'] as String,
        amount: (m['amount'] as num?)?.toDouble(),
        currency: m['currency'] as String?,
        categoryId: m['category_id'] as int?,
        date: DateTime.parse(m['due_date'] as String),
        every: m['every'] as int,
        unit: m['unit'] == null ? null : RepeatUnit.values.byName(m['unit'] as String),
        remindDays: m['remind_days'] as int?,
        note: m['note'] as String,
        createdOn: DateTime.parse(m['created_on'] as String),
      );
}
