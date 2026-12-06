import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../models/category.dart';
import '../../models/currency.dart';
import '../../models/enums.dart';
import '../../models/recurring_payment.dart';
import '../../services/subscriptions.dart';
import '../../state/budget_providers.dart';
import '../../state/providers.dart';
import 'investments_screen.dart' show StatTile;
import 'recurring_screen.dart';

/// Every service subscribed to, what each costs, and what they add up to
/// per month and per year.
class SubscriptionsScreen extends ConsumerWidget {
  const SubscriptionsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SubscriptionsScreen()));

  /// A new subscription, under the Subscriptions type when there is one.
  static RecurringPayment _blank(List<Category> cats, String home) {
    final type = cats.where((c) => c.kind == EntryKind.expense && !c.isSystem && c.name == 'Subscriptions').firstOrNull;
    final n = DateTime.now();
    return RecurringPayment(
      name: '',
      categoryId: type?.id ?? -1,
      amount: 0,
      currency: home,
      startDate: DateTime(n.year, n.month, n.day),
      subscription: true,
      createdOn: DateTime(n.year, n.month, n.day),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Subscriptions')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-subscription',
        onPressed: () {
          RecurringForm.open(context,
              draft: _blank(ref.read(categoriesProvider).value ?? const [], ref.read(homeCurrencyProvider)));
        },
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: ref.watch(subscriptionsProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Could not load: $e')),
            data: (s) => s.isEmpty ? const _Empty() : _List(s: s),
          ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.subscriptions_outlined, size: 48, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Keep track of what you subscribe to', style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Add streaming, cloud storage, software and other plans to see what each costs and what they add up to '
              'each month and year. Like other recurring payments, they are logged when due and budgeted for.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _List extends ConsumerWidget {
  const _List({required this.s});

  final SubscriptionsOverview s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        if (s.lines.isNotEmpty)
          Card(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  StatTile(label: 'Per month', value: formatMoney(s.monthlyTotal.roundToDouble(), s.home)),
                  StatTile(label: 'Per year', value: formatMoney(s.yearlyTotal.roundToDouble(), s.home)),
                  StatTile(label: 'Active', value: '${s.activeCount}', width: 80),
                ],
              ),
            ),
          ),
        if (s.missingRates > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '${s.missingRates} ${s.missingRates == 1 ? 'subscription has' : 'subscriptions have'} no exchange rate yet '
              'and ${s.missingRates == 1 ? "isn't" : "aren't"} in the totals.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        for (final l in s.lines)
          ListTile(
            enabled: l.active,
            leading: const Icon(Icons.subscriptions_outlined),
            title: Text(l.payment.name),
            subtitle: Text([
              l.payment.scheduleLabel,
              if (l.payment.paused)
                'paused'
              else if (l.next case final next?)
                'next ${dueLabel(next, today)}'
              else
                'ended',
            ].join(' · ')),
            // Plans not charged monthly in the home currency also show what
            // they come to per month, under the amount.
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(formatMoney(l.payment.amount, l.payment.currency), style: theme.textTheme.titleSmall),
                if (l.payment.unit != RepeatUnit.month || l.payment.every != 1 || l.payment.currency != s.home)
                  if (l.monthly case final m?) Text('${formatMoney(m.roundToDouble(), s.home)}/mo', style: muted),
              ],
            ),
            onTap: () => RecurringForm.open(context, payment: l.payment),
          ),
        if (s.untracked.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: Text('Found in your expenses', style: theme.textTheme.titleSmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              'Paid under Subscriptions in the last $untrackedLookbackDays days but not set up yet. '
              'Add one to see its cost here and have it logged when due.',
              style: muted,
            ),
          ),
          for (final u in s.untracked)
            ListTile(
              leading: const Icon(Icons.help_outline),
              title: Text(u.name),
              subtitle: Text('Last paid ${DateFormat('d MMM').format(u.lastPaid)}'
                  '${u.times > 1 ? ' · ${u.times} times' : ''}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatMoney(u.amount, u.currency), style: theme.textTheme.titleSmall),
                  IconButton(
                    tooltip: 'Add ${u.name}',
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => _track(context, u),
                  ),
                ],
              ),
              onTap: () => _track(context, u),
            ),
        ],
      ],
    );
  }

  /// Opens the form filled in from the latest payment, due monthly from it;
  /// the payment itself counts as logged already.
  static Future<void> _track(BuildContext context, UntrackedSubscription u) {
    final n = DateTime.now();
    return RecurringForm.open(
      context,
      draft: RecurringPayment(
        name: u.name,
        categoryId: u.categoryId,
        amount: u.amount,
        currency: u.currency,
        startDate: u.lastPaid,
        subscription: true,
        createdOn: DateTime(n.year, n.month, n.day),
      ),
    );
  }
}
