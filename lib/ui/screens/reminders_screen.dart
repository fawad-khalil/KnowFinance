import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../models/category.dart';
import '../../models/currency.dart';
import '../../models/enums.dart';
import '../../models/recurring_payment.dart';
import '../../models/reminder.dart';
import '../../services/reminders.dart';
import '../../state/providers.dart';
import '../../state/reminder_providers.dart';
import 'recurring_screen.dart';

/// What is coming up to pay (recurring payments, subscriptions and the
/// user's own reminders), payments in the expenses that look like they
/// repeat, and when reminders go out.
class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RemindersScreen()));

  /// How many days ahead the list shows.
  static const showDays = 31;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final upcoming = ref.watch(upcomingRemindersProvider);
    final found = ref.watch(foundPaymentsProvider).value ?? const <FoundPayment>[];
    final own = ref.watch(remindersProvider).value ?? const <Reminder>[];
    final cats = ref.watch(categoryByIdProvider);
    final settings = ref.watch(reminderSettingsProvider);

    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
          child: Text(text, style: theme.textTheme.titleSmall),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-reminder',
        onPressed: () => ReminderForm.open(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: upcoming.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load: $e')),
        data: (all) {
          final soon = all.where((u) => u.due.isBefore(today.add(const Duration(days: showDays)))).toList();
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              const _SettingsCard(),
              header('Coming up'),
              if (soon.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Nothing due in the next $showDays days. Recurring payments and subscriptions show here before '
                    'they fall due, along with reminders you add.',
                    style: muted,
                  ),
                ),
              for (final u in soon)
                ListTile(
                  leading: Icon(switch (u.source) {
                    ReminderSource.subscription => Icons.subscriptions_outlined,
                    ReminderSource.payment => Icons.event_repeat,
                    ReminderSource.custom => Icons.notifications_none,
                  }),
                  title: Text(u.title),
                  subtitle: Text(
                    [
                      u.overdue(today)
                          ? 'Unpaid since ${DateFormat('d MMM').format(u.due)}'
                          : 'Due ${dueInWords(u.due, today)} (${DateFormat('EEE d MMM').format(u.due)})',
                      ?cats[u.categoryId]?.name,
                      if (!settings.enabled || u.remindDays == null)
                        'no reminder'
                      else if (!u.overdue(today))
                        'reminds ${remindLabel(u.remindDays!).toLowerCase()}',
                    ].join(' · '),
                    style: u.overdue(today) ? TextStyle(color: theme.colorScheme.error) : null,
                  ),
                  trailing: u.amount == null || u.amount! <= 0
                      ? null
                      : Text(formatMoney(u.amount!, u.currency ?? ''), style: theme.textTheme.titleSmall),
                  onTap: () => u.payment != null
                      ? RecurringForm.open(context, payment: u.payment)
                      : ReminderForm.open(context, reminder: u.reminder),
                ),
              if (found.isNotEmpty) ...[
                header('Found in your expenses'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text(
                    'These were paid on a regular schedule but have no reminder. Set one up as a recurring payment to '
                    'have it logged and budgeted too, or just get reminded.',
                    style: muted,
                  ),
                ),
                for (final f in found)
                  ListTile(
                    leading: const Icon(Icons.manage_search),
                    title: Text(f.name),
                    subtitle: Text([
                      f.kindLabel,
                      f.scheduleLabel,
                      'next around ${DateFormat('d MMM').format(f.next)}',
                      if (f.times > 1) 'paid ${f.times} times',
                    ].join(' · ')),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${f.varies ? '~' : ''}${formatMoney(f.amount, f.currency)}', style: theme.textTheme.titleSmall),
                        IconButton(
                          tooltip: 'Set up ${f.name}',
                          icon: const Icon(Icons.add_alert_outlined),
                          onPressed: () => _setUp(context, ref, f),
                        ),
                      ],
                    ),
                    onTap: () => _setUp(context, ref, f),
                  ),
              ],
              if (own.isNotEmpty) ...[
                header('Your reminders'),
                for (final r in own)
                  ListTile(
                    enabled: r.nextDue(today) != null,
                    leading: const Icon(Icons.notifications_none),
                    title: Text(r.title),
                    subtitle: Text([
                      r.scheduleLabel,
                      if (r.nextDue(today) case final next?) 'next ${dueLabel(next, today)}' else 'done',
                    ].join(' · ')),
                    trailing: r.amount == null
                        ? null
                        : Text(formatMoney(r.amount!, r.currency ?? ''), style: theme.textTheme.titleSmall),
                    onTap: () => ReminderForm.open(context, reminder: r),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  /// Offers the ways to handle a payment found in the expenses.
  static Future<void> _setUp(BuildContext context, WidgetRef ref, FoundPayment f) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(f.name, style: Theme.of(ctx).textTheme.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.event_repeat),
              title: Text(f.subscription ? 'Add as a subscription' : 'Add as a recurring payment'),
              subtitle: const Text('Logged when due, budgeted for, and reminded before.'),
              onTap: () => Navigator.pop(ctx, 'recurring'),
            ),
            ListTile(
              leading: const Icon(Icons.notifications_none),
              title: const Text('Just remind me'),
              subtitle: const Text('A reminder before each due date. You log the payment yourself.'),
              onTap: () => Navigator.pop(ctx, 'remind'),
            ),
            ListTile(
              leading: const Icon(Icons.block),
              title: const Text("It doesn't repeat"),
              subtitle: const Text('Stop suggesting it.'),
              onTap: () => Navigator.pop(ctx, 'dismiss'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    switch (choice) {
      case 'recurring':
        // Due dates up to the last payment count as logged already.
        await RecurringForm.open(context,
            draft: RecurringPayment(
              name: f.name,
              categoryId: f.categoryId,
              amount: f.amount,
              currency: f.currency,
              every: f.every,
              unit: f.unit,
              startDate: f.next,
              subscription: f.subscription,
              autoPost: !f.varies,
              createdOn: today,
            ));
      case 'remind':
        await ReminderForm.open(context,
            draft: Reminder(
              title: f.name,
              amount: f.amount,
              currency: f.currency,
              categoryId: f.categoryId,
              date: f.next,
              every: f.every,
              unit: f.unit,
              createdOn: today,
            ));
      case 'dismiss':
        await ref.read(dismissedFindsProvider.notifier).dismiss(f.key);
    }
  }
}

/// Whether reminders go out, how many days ahead and at what time.
class _SettingsCard extends ConsumerWidget {
  const _SettingsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(reminderSettingsProvider);
    final notifier = ref.read(reminderSettingsProvider.notifier);
    final time = TimeOfDay(hour: s.minuteOfDay ~/ 60, minute: s.minuteOfDay % 60);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('Send reminders'),
            subtitle: Text(s.enabled
                ? '${remindLabel(s.daysBefore)} each due date, at ${time.format(context)}. '
                    'Each payment or reminder can choose its own day.'
                : 'No notifications. Upcoming payments still show here.'),
            value: s.enabled,
            onChanged: (v) => notifier.set(enabled: v),
          ),
          if (s.enabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: s.daysBefore,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'When', border: OutlineInputBorder(), isDense: true),
                      items: [for (final d in remindChoices) DropdownMenuItem(value: d, child: Text(remindLabel(d)))],
                      onChanged: (v) => notifier.set(daysBefore: v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final t = await showTimePicker(context: context, initialTime: time);
                        if (t != null) await notifier.set(minuteOfDay: t.hour * 60 + t.minute);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: 'At', border: OutlineInputBorder(), isDense: true),
                        child: Text(time.format(context)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Picks how many days ahead a payment or reminder reminds: as in the
/// settings (null), a number of days, or not at all ([reminderOff]).
class RemindPicker extends ConsumerWidget {
  const RemindPicker({super.key, required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(reminderSettingsProvider);
    final values = <int?>[null, ...remindChoices, reminderOff];
    if (!values.contains(value)) values.add(value);
    return DropdownButtonFormField<int?>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Remind me',
        border: const OutlineInputBorder(),
        helperText: s.enabled ? null : 'Reminders are off in the Reminders settings.',
      ),
      items: [
        for (final v in values)
          DropdownMenuItem(
            value: v,
            child: Text(switch (v) {
              null => 'Default (${remindLabel(s.daysBefore).toLowerCase()})',
              reminderOff => "Don't remind",
              final d => remindLabel(d),
            }),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Adds or edits a reminder of the user's own.
class ReminderForm extends ConsumerStatefulWidget {
  const ReminderForm({super.key, this.reminder, this.draft});

  /// The reminder being edited, or null for a new one.
  final Reminder? reminder;

  /// Starting values for a new one, such as a payment found in the expenses.
  final Reminder? draft;

  static Future<void> open(BuildContext context, {Reminder? reminder, Reminder? draft}) => Navigator.of(context).push(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => ReminderForm(reminder: reminder, draft: draft)),
      );

  @override
  ConsumerState<ReminderForm> createState() => _ReminderFormState();
}

class _ReminderFormState extends ConsumerState<ReminderForm> {
  final _form = GlobalKey<FormState>();
  late final Reminder? _r = widget.reminder;
  late final Reminder? _init = widget.reminder ?? widget.draft;
  late final _title = TextEditingController(text: _init?.title ?? '');
  late final _amount = TextEditingController(text: _init?.amount == null ? '' : _plain(_init!.amount!));
  late final _every = TextEditingController(text: '${_init?.every ?? 1}');
  late final _note = TextEditingController(text: _init?.note ?? '');
  late String _currency = _init?.currency ?? ref.read(homeCurrencyProvider);
  late int? _categoryId = _init?.categoryId;
  late RepeatUnit? _unit = _init == null ? RepeatUnit.month : _init.unit;
  late var _date = _init?.date ?? _today;
  late int? _remindDays = _init?.remindDays;
  var _saving = false;

  static DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  static String _plain(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _every.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final amount = double.tryParse(_amount.text.replaceAll(',', ''));
    final values = Reminder(
      id: _r?.id,
      title: _title.text.trim(),
      amount: amount,
      currency: amount == null ? null : _currency,
      categoryId: _categoryId,
      date: _date,
      every: int.tryParse(_every.text) ?? 1,
      unit: _unit,
      remindDays: _remindDays,
      note: _note.text.trim(),
      createdOn: _r?.createdOn ?? _today,
    );
    await ref.read(repositoryProvider).saveReminder(values);
    ref.read(dataVersionProvider.notifier).bump();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${_r!.title}?'),
        content: const Text('Its reminders stop.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(repositoryProvider).deleteReminder(_r!.id!);
    ref.read(dataVersionProvider.notifier).bump();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cats = (ref.watch(categoriesProvider).value ?? const <Category>[])
        .where((c) => c.kind == EntryKind.expense && !c.isSystem && (!c.archived || c.id == _categoryId))
        .toList();
    final every = int.tryParse(_every.text) ?? 1;
    final preview = Reminder(
            title: '', date: _date, every: every < 1 ? 1 : every, unit: _unit, createdOn: _today)
        .dueDates(_today, DateTime(_today.year + 3, _today.month, _today.day))
        .take(3);
    return Scaffold(
      appBar: AppBar(
        title: Text(_r == null ? 'New reminder' : 'Edit reminder'),
        actions: [
          if (_r != null) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: _delete),
          TextButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _title,
              autofocus: _init == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'What to pay',
                hintText: 'Credit card bill, Car insurance, Water tanker',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter what it is for' : null,
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _amount,
                    decoration: const InputDecoration(labelText: 'Amount (optional)', border: OutlineInputBorder()),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    validator: (v) {
                      if ((v ?? '').trim().isEmpty) return null;
                      final n = double.tryParse(v!.replaceAll(',', ''));
                      return n == null || n <= 0 ? 'Enter an amount' : null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: _currency,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Currency', border: OutlineInputBorder()),
                    items: [
                      for (final c in currencies) DropdownMenuItem(value: c.code, child: Text(c.code)),
                      if (!currencies.any((c) => c.code == _currency))
                        DropdownMenuItem(value: _currency, child: Text(_currency)),
                    ],
                    onChanged: (v) => setState(() => _currency = v!),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int?>(
              initialValue: cats.any((c) => c.id == _categoryId) ? _categoryId : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Expense type (optional)', border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('None')),
                for (final c in cats) DropdownMenuItem<int?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () async {
                final d = await showDatePicker(
                    context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime(_today.year + 30));
                if (d != null) setState(() => _date = d);
              },
              child: InputDecorator(
                decoration: InputDecoration(
                    labelText: _unit == null ? 'Due date' : 'First due date', border: const OutlineInputBorder()),
                child: Text(DateFormat('EEE, d MMM yyyy').format(_date)),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_unit != null) ...[
                  SizedBox(
                    width: 96,
                    child: TextFormField(
                      controller: _every,
                      decoration: const InputDecoration(labelText: 'Every', border: OutlineInputBorder()),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => setState(() {}),
                      validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? '1 or more' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: DropdownButtonFormField<RepeatUnit?>(
                    initialValue: _unit,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Repeats', border: OutlineInputBorder()),
                    items: [
                      const DropdownMenuItem<RepeatUnit?>(value: null, child: Text("Doesn't repeat")),
                      for (final u in RepeatUnit.values)
                        DropdownMenuItem<RepeatUnit?>(value: u, child: Text(every == 1 ? u.label : '${u.label}s')),
                    ],
                    onChanged: (v) => setState(() => _unit = v),
                  ),
                ),
              ],
            ),
            if (_unit != null && preview.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text('Next: ${preview.map(DateFormat('d MMM yyyy').format).join(', ')}', style: theme.textTheme.bodySmall),
              ),
            const SizedBox(height: 16),
            RemindPicker(value: _remindDays, onChanged: (v) => setState(() => _remindDays = v)),
            const SizedBox(height: 16),
            TextFormField(
              controller: _note,
              decoration: const InputDecoration(
                  labelText: 'Note (optional)', helperText: 'Shown in the notification', border: OutlineInputBorder()),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'A reminder only reminds. To have a payment logged and budgeted for as well, add it as a recurring '
                'payment instead.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
