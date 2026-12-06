import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/entry_filter.dart';
import '../models/reminder.dart';
import '../services/reminder_notifications.dart';
import '../services/reminders.dart';
import 'budget_providers.dart';
import 'providers.dart';

/// Overridden in main() with the device's notifications; tests keep this
/// one, which schedules nothing.
final reminderNotificationsProvider = Provider<ReminderNotifications>((ref) => const NoReminderNotifications());

class ReminderSettingsNotifier extends Notifier<ReminderSettings> {
  static const _enabled = 'reminders_enabled', _days = 'reminders_days_before', _minute = 'reminders_minute';

  @override
  ReminderSettings build() {
    final p = ref.watch(preferencesProvider);
    return ReminderSettings(
      enabled: p.getBool(_enabled) ?? true,
      daysBefore: p.getInt(_days) ?? 1,
      minuteOfDay: p.getInt(_minute) ?? 9 * 60,
    );
  }

  Future<void> set({bool? enabled, int? daysBefore, int? minuteOfDay}) async {
    final p = ref.read(preferencesProvider);
    if (enabled != null) await p.setBool(_enabled, enabled);
    if (daysBefore != null) await p.setInt(_days, daysBefore);
    if (minuteOfDay != null) await p.setInt(_minute, minuteOfDay);
    state = ReminderSettings(
      enabled: enabled ?? state.enabled,
      daysBefore: daysBefore ?? state.daysBefore,
      minuteOfDay: minuteOfDay ?? state.minuteOfDay,
    );
  }
}

final reminderSettingsProvider = NotifierProvider<ReminderSettingsNotifier, ReminderSettings>(ReminderSettingsNotifier.new);

/// Payments found in the expenses that the user said aren't recurring, by
/// normalised note.
class DismissedFindsNotifier extends Notifier<Set<String>> {
  static const _key = 'reminders_dismissed_finds';

  @override
  Set<String> build() => (ref.watch(preferencesProvider).getStringList(_key) ?? const []).toSet();

  Future<void> dismiss(String key) async {
    state = {...state, key};
    await ref.read(preferencesProvider).setStringList(_key, state.toList());
  }
}

final dismissedFindsProvider = NotifierProvider<DismissedFindsNotifier, Set<String>>(DismissedFindsNotifier.new);

final remindersProvider = FutureProvider<List<Reminder>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(repositoryProvider).reminders();
});

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// Due dates of the next [notifyAheadDays] days from every source, and
/// manual payments still unpaid. The screen shows the first month of it.
final upcomingRemindersProvider = FutureProvider<List<UpcomingReminder>>((ref) async {
  ref.watch(dataVersionProvider);
  final today = _today();
  final repo = ref.watch(repositoryProvider);
  final until = today.add(const Duration(days: notifyAheadDays));
  return upcomingReminders(
    payments: await ref.watch(recurringProvider.future),
    posts: await repo.recurringPosts(from: today.subtract(const Duration(days: overdueLookbackDays)), to: until),
    reminders: await ref.watch(remindersProvider.future),
    settings: ref.watch(reminderSettingsProvider),
    today: today,
    until: until,
  );
});

/// How far ahead notifications are scheduled. Each launch schedules again,
/// so this only needs to outlast a stretch without opening the app.
const notifyAheadDays = 62;

/// Payments in the expenses that look like they repeat.
final foundPaymentsProvider = FutureProvider<List<FoundPayment>>((ref) async {
  ref.watch(dataVersionProvider);
  final today = _today();
  final since = today.subtract(const Duration(days: findLookbackDays));
  final repo = ref.watch(repositoryProvider);
  return findRecurringPayments(
    entries: await repo.entries(EntryFilter(preset: DatePreset.custom, range: DateRange(since, today))),
    categories: await ref.watch(categoriesProvider.future).then((l) => {for (final c in l) c.id!: c}),
    payments: await ref.watch(recurringProvider.future),
    reminders: await ref.watch(remindersProvider.future),
    dismissed: ref.watch(dismissedFindsProvider),
    today: today,
  );
});

/// The notifications to have scheduled; the home screen hands each new
/// plan to [reminderNotificationsProvider].
final notificationPlanProvider = FutureProvider<List<PlannedNotification>>((ref) async {
  final upcoming = await ref.watch(upcomingRemindersProvider.future);
  return planNotifications(upcoming, ref.watch(reminderSettingsProvider), DateTime.now());
});
