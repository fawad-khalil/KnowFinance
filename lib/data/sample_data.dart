import 'dart:math';

import '../import/alert_parser.dart';
import '../models/entry.dart';
import '../models/entry_filter.dart';
import '../models/enums.dart';
import '../models/investment.dart';
import '../models/loan.dart';
import '../models/recurring_payment.dart';
import 'finance_repository.dart';

/// Sample bank alerts for the import inbox (masked, as received).
const sampleAlerts = [
  'PKR 25,000.00 received from ABC AC#xxxPYMT PK94SCBL888777 as RAAST payment to your AC# 986987 of XYZ BR LHR on {d1} at 18:11',
  'PKR 4,23,434.00 sent to ABC JAXX-xxCASH from your A/C xxx6373 on {d2} at 19:22 Fee: Rs.15.00 TID:87987987 UAN 02132232333',
  'PKR 4,433.00 charded at Google as internet purchase, from A/C xxx1212 (XYZ BR LHR) on {d1} at 01:19 TID:897983',
  'PKR 4,23,434.00 sent to ABC (MBL AC from your A/C xxx6373 on {d2} at 19:22 TID:87987987 UAN 02132232333',
  'Dear Client, PKR 3,645.00 have been paid at MAJNOON on {d3} using Debit Card no. 326XXXXXXX3479.',
];

/// Fills the database with about 18 months of realistic data ending today:
/// salary and side income, Needs/Wants/Savings spending with daily small
/// purchases, investments and priced assets, loans each way, and a few
/// alerts waiting in the import inbox. Used by the debug "Reset to sample
/// data" setting and the screenshot tests.
Future<void> seedSampleData(FinanceRepository repo, {DateTime? now, bool withImports = true}) async {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final rnd = Random(42);
  // Its own generator, so the bank details don't shift the amounts above.
  final when = Random(7);
  final cats = {for (final c in await repo.categories()) c.name: c.id!};

  DateTime monthsAgo(int m, int day) {
    final first = DateTime(today.year, today.month - m);
    final last = DateTime(first.year, first.month + 1, 0).day;
    final d = DateTime(first.year, first.month, day.clamp(1, last));
    return d.isAfter(today) ? today : d;
  }

  double vary(double base, double spread) => (base * (1 + (rnd.nextDouble() * 2 - 1) * spread)).roundToDouble();

  /// How each regular payee is paid: bank, channel, who the alert names,
  /// their bank and the hour it usually happens.
  const paidBy = <String, (String, PayChannel, String, String?, int)>{
    'Xorlogics': ('Meezan', PayChannel.transfer, 'XORLOGICS PVT LTD', 'Standard Chartered', 10),
    'Upwork': ('Meezan', PayChannel.transfer, 'PAYONEER', null, 15),
    'Brother (UAE)': ('Meezan', PayChannel.raast, 'Usman Khalil', 'UBL', 20),
    'DHA plot rent': ('Meezan', PayChannel.raast, 'Kamran Ahmed', 'Bank Alfalah', 12),
    'House rent': ('HBL', PayChannel.raast, 'Tariq Mehmood', 'MCB', 11),
    'K-Electric': ('HBL', PayChannel.transfer, 'K-ELECTRIC', null, 13),
    'SSGC gas': ('HBL', PayChannel.transfer, 'SSGC', null, 13),
    'PTCL Flash fiber': ('HBL', PayChannel.transfer, 'PTCL', null, 9),
    'School fee': ('HBL', PayChannel.transfer, 'BEACONHOUSE', null, 10),
    'Imtiaz': ('HBL', PayChannel.card, 'IMTIAZ SUPER MARKET', null, 19),
    'imtiaz': ('HBL', PayChannel.card, 'IMTIAZ SUPER MARKET', null, 20),
    'Netflix': ('HBL', PayChannel.card, 'NETFLIX.COM', null, 2),
    'Daraz': ('HBL', PayChannel.card, 'DARAZ', null, 22),
    'Pharmacy': ('HBL', PayChannel.card, 'SERVAID PHARMACY', null, 18),
    'Meezan savings': ('HBL', PayChannel.transfer, '', 'Meezan', 10),
    'BC': ('HBL', PayChannel.raast, 'Asma Bano', 'Easypaisa', 21),
    'KFC': ('HBL', PayChannel.card, 'KFC', null, 21),
    'Careem': ('HBL', PayChannel.card, 'CAREEM', null, 9),
    'PSO petrol': ('HBL', PayChannel.cash, '', null, 17),
    'Kolachi': ('HBL', PayChannel.card, 'KOLACHI', null, 22),
    'Ali': ('HBL', PayChannel.raast, 'Ali Raza', 'Meezan', 20),
    'Car loan instalment': ('Meezan', PayChannel.transfer, 'MEEZAN AUTO', 'Meezan', 9),
  };

  Future<void> add(String cat, double amt, DateTime d, String note, EntryKind k,
      {int? inv, InvestmentFlow? flow, double? qty, int? loan, (String, PayChannel, String, String?, int)? via}) async {
    if (d.isAfter(today)) return;
    final how = via ?? paidBy[note];
    await repo.saveEntry(Entry(
      kind: k,
      amount: amt,
      currency: 'PKR',
      homeCurrency: 'PKR',
      fxRate: 1,
      categoryId: loan != null ? await repo.loanCategoryId(k) : cats[cat]!,
      date: d,
      note: note,
      investmentId: inv,
      investmentFlow: flow,
      quantity: qty,
      loanId: loan,
      bank: how?.$1,
      channel: how?.$2,
      counterparty: how?.$3 ?? '',
      counterpartyBank: how?.$4,
      minuteOfDay: how == null ? null : (how.$5 + when.nextInt(3) - 1).clamp(0, 23) * 60 + when.nextInt(60),
    ));
  }

  const months = 18;

  // Everyday income and spending, month by month up to today.
  for (var m = months - 1; m >= 0; m--) {
    final raise = m < 6 ? 1.08 : 1.0;
    await add('Salary', 250000 * raise, monthsAgo(m, 1), 'Xorlogics', EntryKind.income);
    if (m % 2 == 0) await add('Freelance', vary(65000, 0.3), monthsAgo(m, 15), 'Upwork', EntryKind.income);
    if (m % 5 == 2) await add('Remittance', 50000, monthsAgo(m, 18), 'Brother (UAE)', EntryKind.income);
    await add('Rent', 70000, monthsAgo(m, 2), 'House rent', EntryKind.expense);
    await add('Utilities', vary(m % 12 < 4 ? 26000 : 17000, 0.15), monthsAgo(m, 10), 'K-Electric', EntryKind.expense);
    await add('Utilities', vary(4500, 0.2), monthsAgo(m, 11), 'SSGC gas', EntryKind.expense);
    await add('Mobile & internet', 4999, monthsAgo(m, 4), 'PTCL Flash fiber', EntryKind.expense);
    await add('Education', 18000, monthsAgo(m, 8), 'School fee', EntryKind.expense);
    await add('Groceries', vary(28000, 0.15), monthsAgo(m, 6), 'Imtiaz', EntryKind.expense);
    await add('Groceries', vary(9000, 0.25), monthsAgo(m, 20), 'imtiaz', EntryKind.expense);
    await add('Subscriptions', 1500, monthsAgo(m, 3), 'Netflix', EntryKind.expense);
    await add('Shopping', vary(14000, 0.5), monthsAgo(m, 22), 'Daraz', EntryKind.expense);
    if (m % 3 == 0) await add('Health', vary(7000, 0.4), monthsAgo(m, 14), 'Pharmacy', EntryKind.expense);
    await add('Savings deposit', 25000, monthsAgo(m, 3), 'Meezan savings', EntryKind.expense);
    await add('Committee (BC)', 20000, monthsAgo(m, 5), 'BC', EntryKind.expense);

    // Small purchases on random days for the activity heatmap.
    for (var i = 0; i < 9 + rnd.nextInt(6); i++) {
      final day = monthsAgo(m, 1 + rnd.nextInt(28));
      final pick = rnd.nextInt(4);
      final (cat, note, base) = switch (pick) {
        0 => ('Dining out', 'KFC', 2500.0),
        1 => ('Fuel & transport', 'Careem', 900.0),
        2 => ('Fuel & transport', 'PSO petrol', 6000.0),
        _ => ('Dining out', 'Kolachi', 7000.0),
      };
      await add(cat, vary(base, 0.3), day, note, EntryKind.expense);
    }
  }
  // Splitting bills with friends over Raast, mostly in the evenings and at
  // weekends, with some paying their share back.
  const friends = [('Ali Raza', 'Meezan'), ('Sara Iqbal', 'HBL'), ('Bilal Shah', 'SadaPay'), ('Hina Malik', 'UBL')];
  for (var day = 0; day < 120; day++) {
    final d = today.subtract(Duration(days: day));
    final weekend = d.weekday >= DateTime.friday;
    if (when.nextInt(weekend ? 3 : 7) != 0) continue;
    // A new friend joins the circle in the last month.
    final pool = day < 20 ? friends.length : friends.length - 1;
    final (name, bank) = friends[when.nextInt(pool)];
    final hour = 18 + when.nextInt(5);
    final amount = (500 + when.nextInt(50) * 100).toDouble();
    if (when.nextInt(3) == 0) {
      await add('Other income', amount, d, name.split(' ').first, EntryKind.income,
          via: ('HBL', PayChannel.raast, name, bank, hour));
    } else {
      await add('Dining out', amount * 1.5, d, name.split(' ').first, EntryKind.expense,
          via: ('HBL', PayChannel.raast, name, bank, hour));
    }
  }

  await add('Dining out', 4200, today.subtract(const Duration(days: 4)), 'Hina', EntryKind.expense,
      via: ('HBL', PayChannel.raast, 'Hina Malik', 'UBL', 20));

  // An expensive month two months back, so the savings history has a dip.
  await add('Travel', 260000, monthsAgo(2, 24), 'Hunza trip', EntryKind.expense);

  // Investments and priced assets.
  final fund = await repo.saveInvestment(Investment(
      name: 'Meezan fund', type: AssetType.fund, currentValue: 395000, valueCurrency: 'PKR', valuedOn: today));
  final plot = await repo.saveInvestment(Investment(
      name: 'DHA plot', type: AssetType.property, currentValue: 5600000, valueCurrency: 'PKR', valuedOn: today));
  final shares = await repo.saveInvestment(const Investment(name: 'PSO shares', type: AssetType.stocks, closed: true));
  final gold = await repo.saveInvestment(Investment(
      name: 'Gold', type: AssetType.gold, unit: QuantityUnit.tola, priceSymbol: 'XAU',
      marketPrice: 435000, marketCurrency: 'PKR', marketPriceOn: today.subtract(const Duration(days: 1))));
  final silver = await repo.saveInvestment(Investment(
      name: 'Silver', type: AssetType.silver, unit: QuantityUnit.tola, priceSymbol: 'XAG',
      marketPrice: 6000, marketCurrency: 'PKR', marketPriceOn: today.subtract(const Duration(days: 1))));
  for (var m = 12; m >= 0; m--) {
    await add('Investments', 20000, monthsAgo(m, 25), 'Meezan fund', EntryKind.expense,
        inv: fund, flow: InvestmentFlow.buy);
  }
  await add('Investments', 5000000, monthsAgo(17, 3), 'DHA plot', EntryKind.expense, inv: plot, flow: InvestmentFlow.buy);
  await add('Investments', 150000, monthsAgo(17, 4), 'DHA plot transfer fee', EntryKind.expense,
      inv: plot, flow: InvestmentFlow.cost);
  for (var m = 14; m >= 0; m--) {
    await add('Rental', 45000, monthsAgo(m, 7), 'DHA plot rent', EntryKind.income, inv: plot, flow: InvestmentFlow.income);
  }
  await add('Investments', 300000, monthsAgo(16, 10), 'PSO shares', EntryKind.expense, inv: shares, flow: InvestmentFlow.buy);
  await add('Profit & dividends', 12000, monthsAgo(13, 20), 'PSO dividend', EntryKind.income,
      inv: shares, flow: InvestmentFlow.income);
  await add('Business', 340000, monthsAgo(7, 15), 'PSO shares sold', EntryKind.income, inv: shares, flow: InvestmentFlow.sale);
  await add('Investments', 355000, monthsAgo(16, 2), 'Gold 1 tola', EntryKind.expense, inv: gold, flow: InvestmentFlow.buy, qty: 1);
  await add('Investments', 262000, monthsAgo(8, 8), 'Gold 0.5 tola', EntryKind.expense,
      inv: gold, flow: InvestmentFlow.buy, qty: 0.5);
  await add('Investments', 42000, monthsAgo(14, 9), 'Silver 10 tola', EntryKind.expense,
      inv: silver, flow: InvestmentFlow.buy, qty: 10);

  // Loans: a car loan being paid off, money lent to a friend, one settled.
  final car = await repo.saveLoan(Loan(
      name: 'Car loan (Meezan)', direction: LoanDirection.payable, dueDate: DateTime(today.year + 2, 6, 1)));
  final ali = await repo.saveLoan(const Loan(name: 'Ali', direction: LoanDirection.receivable, note: 'For his wedding'));
  final sara = await repo.saveLoan(const Loan(name: 'Sara', direction: LoanDirection.receivable));
  await add('', 1200000, monthsAgo(16, 1), 'Car loan', EntryKind.income, loan: car);
  for (var m = 15; m >= 0; m--) {
    await add('', 40000, monthsAgo(m, 5), 'Car loan instalment', EntryKind.expense, loan: car);
  }
  await add('', 50000, monthsAgo(5, 10), 'Ali', EntryKind.expense, loan: ali);
  await add('', 20000, monthsAgo(1, 12), 'Ali', EntryKind.income, loan: ali);
  await add('', 15000, monthsAgo(8, 1), 'Sara', EntryKind.expense, loan: sara);
  await add('', 15000, monthsAgo(7, 1), 'Sara', EntryKind.income, loan: sara);

  await _seedBudgets(repo, cats, monthsAgo);

  if (withImports) await seedSampleImports(repo, now: today);
}

/// Monthly budgets, and the regular bills above as recurring payments set
/// up three months ago, with the entries already logged counted as paid.
Future<void> _seedBudgets(FinanceRepository repo, Map<String, int> cats, DateTime Function(int, int) monthsAgo) async {
  await repo.setBudget(null, 300000);
  for (final (cat, amount) in [
    ('Groceries', 40000.0),
    ('Dining out', 15000.0),
    ('Fuel & transport', 15000.0),
    ('Shopping', 15000.0),
    ('Savings deposit', 25000.0),
    ('Committee (BC)', 20000.0),
  ]) {
    await repo.setBudget(cats[cat], amount);
  }
  final setUp = monthsAgo(3, 1);
  for (final (name, cat, amount, day, auto) in [
    ('House rent', 'Rent', 70000.0, 2, true),
    ('Netflix', 'Subscriptions', 1500.0, 3, true),
    ('PTCL Flash fiber', 'Mobile & internet', 4999.0, 4, true),
    ('School fee', 'Education', 18000.0, 8, false),
    ('K-Electric', 'Utilities', 17000.0, 10, false),
  ]) {
    final r = RecurringPayment(
        name: name, categoryId: cats[cat]!, amount: amount, currency: 'PKR', startDate: monthsAgo(17, day),
        autoPost: auto, subscription: cat == 'Subscriptions', createdOn: setUp);
    final id = await repo.saveRecurring(r);
    final logged = await repo.entries(EntryFilter(preset: DatePreset.custom, range: DateRange(setUp, monthsAgo(0, 31))));
    for (final due in r.dueDates(setUp, monthsAgo(0, 31))) {
      final paid = logged.where((e) => e.note == name && e.date.year == due.year && e.date.month == due.month).firstOrNull;
      if (paid != null) await repo.linkRecurringPost(id, due, paid.id!);
    }
  }
}

/// Puts the sample bank alerts into the import inbox, dated around today,
/// without touching anything else. Earlier inbox records of the same alerts
/// are cleared first so they show up again; entries made from them stay.
Future<int> seedSampleImports(FinanceRepository repo, {DateTime? now}) async {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  String fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}-${d.year}';
  String num(DateTime d) => '${d.day}-${d.month}-${d.year % 100}';
  final d1 = today, d2 = today.subtract(const Duration(days: 1)), d3 = today.subtract(const Duration(days: 2));
  const parser = AlertParser();
  final parsed = [
    for (final a in sampleAlerts)
      ?parser.parse(
        a.replaceAll('{d1}', fmt(d1)).replaceAll('{d2}', fmt(d2)).replaceAll('{d3}', num(d3)),
        receivedAt: today.add(const Duration(hours: 23)),
      ),
  ];
  await repo.forgetImports(parsed.map((t) => t.fingerprint));
  return repo.addImports(parsed);
}
