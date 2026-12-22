import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monei/currencies.dart';
import 'package:monei/models.dart';
import 'package:monei/pages_accounts.dart';
import 'package:monei/pages_home.dart';
import 'package:monei/pages_settings.dart';
import 'package:monei/state.dart';
import 'package:monei/widgets.dart';

void main() {
  test('statistics month filter counts Dec vs Nov separately', () {
    final dec = DateTime(2026, 12);
    final txDates = [
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 31, 23, 59),
      DateTime(2026, 11, 30),
      DateTime(2026, 11, 1),
      DateTime(2025, 12, 15),
      DateTime(2027, 1, 1),
    ];
    expect(txDates.where((d) => inStatsMonth(d, dec)).length, 2);
    expect(txDates.where((d) => inStatsMonth(d, DateTime(2026, 11))).length, 2);
    expect(txDates.where((d) => inStatsMonth(d, DateTime(2026, 10))).length, 0);
  });

  test('earliest month is month of earliest transaction', () {
    expect(statsEarliestMonth(const []), isNull);
    expect(
      statsEarliestMonth([
        DateTime(2026, 12, 13),
        DateTime(2024, 10, 4, 15, 55),
        DateTime(2025, 6, 1),
      ]),
      DateTime(2024, 10),
    );
  });

  test('clamp keeps month inside earliest..current range', () {
    final current = DateTime(2026, 12);
    final earliest = DateTime(2024, 10);
    // Before data starts (the reported bug: Sep-2024, Mar-2023).
    expect(clampStatsMonth(DateTime(2024, 9), earliest, current), earliest);
    expect(clampStatsMonth(DateTime(2023, 3), earliest, current), earliest);
    // Inside range, including an empty month, is untouched.
    expect(clampStatsMonth(DateTime(2025, 1), earliest, current),
        DateTime(2025, 1));
    expect(clampStatsMonth(earliest, earliest, current), earliest);
    expect(clampStatsMonth(current, earliest, current), current);
    // Future months clamp back to current.
    expect(clampStatsMonth(DateTime(2027, 2), earliest, current), current);
    // Day/time components are normalised away.
    expect(clampStatsMonth(DateTime(2026, 12, 14, 3, 41), earliest, current),
        current);
  });

  test('clamp with no transactions stays on current month', () {
    final current = DateTime(2026, 12);
    expect(clampStatsMonth(DateTime(2023, 3), null, current), current);
    expect(clampStatsMonth(DateTime(2027, 1), null, current), current);
    expect(clampStatsMonth(current, null, current), current);
  });

  test('clamp when earliest transaction is in the future', () {
    final current = DateTime(2026, 12);
    expect(clampStatsMonth(DateTime(2026, 6), DateTime(2027, 3), current),
        current);
    expect(clampStatsMonth(current, DateTime(2027, 3), current), current);
  });

  test('money shows decimals only for fractional amounts', () {
    final state = AppState()
      ..user = (User()
        ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT'));
    expect(state.money(76), 'Tk 76');
    expect(state.money(4830), 'Tk 4,830');
    expect(state.money(76.5), 'Tk 76.50');
    expect(state.money(0), 'Tk 0');
    expect(state.money(-4830), 'Tk –4,830');
    expect(state.money(-76.5), 'Tk –76.50');
    expect(state.money(11355), 'Tk 11,355');
    // Comma rule (Dec 14 4:07 PM): lakh grouping from 1,000 up —
    // first group 3 from right, then groups of 2.
    expect(state.money(999), 'Tk 999');
    expect(state.money(1000), 'Tk 1,000');
    expect(state.money(9764), 'Tk 9,764');
    expect(state.money(9999), 'Tk 9,999');
    expect(state.money(10000), 'Tk 10,000');
    expect(state.money(20000), 'Tk 20,000');
    expect(state.money(99999), 'Tk 99,999');
    expect(state.money(100000), 'Tk 1,00,000');
    expect(state.money(110000), 'Tk 1,10,000');
    expect(state.money(351605), 'Tk 3,51,605');
    expect(state.money(123456), 'Tk 1,23,456');
    expect(state.money(336605), 'Tk 3,36,605');
    expect(state.money(1234567), 'Tk 12,34,567');
    expect(state.money(1000.50), 'Tk 1,000.50');
    expect(state.money(123456.50), 'Tk 1,23,456.50');
    expect(state.money(-10000), 'Tk –10,000');
    expect(state.money(-9764), 'Tk –9,764');
    expect(state.money(-123456), 'Tk –1,23,456');
    // Space between symbol and amount for USD/JPY too (v1.0.3).
    state.user = User()
      ..currency = allCurrencies().firstWhere((c) => c.code == 'USD');
    expect(state.money(50), r'$ 50');
    expect(state.money(-50), r'$ –50');
    state.user = User()
      ..currency = allCurrencies().firstWhere((c) => c.code == 'JPY');
    expect(state.money(50), '¥ 50');
    expect(state.money(-50), '¥ –50');
    // Daily net totals: amount-first "–663 Tk" / "+500 Tk".
    state.user = User()
      ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT');
    expect(state.signedMoneyValue(-76), '–76 Tk');
    expect(state.signedMoneyValue(-663), '–663 Tk');
    expect(state.signedMoneyValue(500), '+500 Tk');
    expect(state.signedMoneyValue(0), '+0 Tk');
    // Account-detail Categories / category header: row style
    // "+23 Tk" / "–30 Tk" (Shawon Dec 14 4:06 PM).
    expect(state.categorySignedMoney(23), '+23 Tk');
    expect(state.categorySignedMoney(-30), '–30 Tk');
    expect(state.categorySignedMoney(239519), '+2,39,519 Tk');
    expect(state.categorySignedMoney(-119432), '–1,19,432 Tk');
    expect(state.categorySignedMoney(0), '+0 Tk');
    // Transaction rows (v1.0.7 item 3): number first, symbol after.
    expect(state.rowMoney(-76), '–76 Tk');
    expect(state.rowMoney(500), '+500 Tk');
    expect(state.rowMoney(-11355), '–11,355 Tk');
    expect(state.rowMoney(-3289), '–3,289 Tk');
    // Statistics/account total cards: both positive, label says expense.
    expect(state.money(10289), 'Tk 10,289');
    expect(state.rowMoney(-4830), '–4,830 Tk');
    expect(state.rowMoney(76.5), '+76.50 Tk');
  });

  test('donut labels clear the ring, in bounds, no overlap', () {
    const size = Size(192, 176);
    // Exact distributions from Shawon's Dec 14 screenshots, in legend
    // (category position) order: Dec-2026 6 slices incl. 2.3%
    // Transportation; Nov-2026 7 slices incl. 2.7%.
    for (final values in [
      [20.3, 2.3, 43.5, 18.9, 3.6, 11.4],
      [38.4, 2.7, 5.1, 13.7, 9.4, 21.5, 9.2],
      [5814.0, 7239.0, 3129.0, 250.0, 62.0, 213.0, 1260.0],
      [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0],
      [100.0],
      [99.7, 0.3],
    ]) {
      final layout = donutLabelLayout(values, size);
      expect(layout.labels.length, values.length);
      final outer = layout.radius + layout.stroke / 2;
      for (final l in layout.labels) {
        // Fully inside chart column (never over the legend).
        expect(l.rect.left, greaterThanOrEqualTo(0));
        expect(l.rect.right, lessThanOrEqualTo(size.width));
        expect(l.rect.top, greaterThanOrEqualTo(0));
        expect(l.rect.bottom, lessThanOrEqualTo(size.height));
        // Full rect completely outside the outer circle with >= 4dp
        // gap: distance from centre to the rect's closest point.
        final closest = Offset(
          min(max(layout.center.dx, l.rect.left), l.rect.right),
          min(max(layout.center.dy, l.rect.top), l.rect.bottom),
        );
        expect((closest - layout.center).distance,
            greaterThanOrEqualTo(outer + 4 - 0.001),
            reason: 'label ${l.index} (${l.pct.toStringAsFixed(1)}%) '
                'rect ${l.rect} touches ring (outer $outer)');
      }
      // No two label rects overlap each other at all.
      for (int i = 0; i < layout.labels.length; i++) {
        for (int j = i + 1; j < layout.labels.length; j++) {
          expect(layout.labels[i].rect.overlaps(layout.labels[j].rect),
              isFalse,
              reason: 'labels $i and $j overlap');
        }
      }
      // No two labels on the same side overlap vertically.
      for (final right in [true, false]) {
        final side = layout.labels.where((l) => l.right == right).toList()
          ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
        for (int i = 1; i < side.length; i++) {
          expect(side[i].rect.top - side[i - 1].rect.top,
              greaterThanOrEqualTo(15.9),
              reason: 'labels $i on right=$right too close');
        }
      }
    }
  });

  testWidgets('category page filters by category, type and month',
      (tester) async {
    final food = Category()
      ..id = 1
      ..name = 'Food'
      ..type = 'expense'
      ..icon = 'coffee';
    final bills = Category()
      ..id = 2
      ..name = 'Bills'
      ..type = 'expense'
      ..icon = 'bill';
    Transaction tx(int id, Category c, double amt, DateTime d,
            [String type = 'expense', String desc = 'x']) =>
        Transaction()
          ..id = id
          ..amount = amt
          ..type = type
          ..description = desc
          ..creationDate = d
          ..category.value = c;
    final leg =
        tx(9, food, 999, DateTime(2024, 10, 5), 'expense', 'transfer-leg');
    final state = AppState()
      ..user = (User()
        ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT'))
      ..categories = [food, bills]
      ..transactions = [
        tx(1, food, 4101, DateTime(2024, 10, 4), 'expense', 'oct-food'),
        tx(2, food, 50, DateTime(2024, 11, 2), 'expense', 'nov-food'),
        tx(3, bills, 1789, DateTime(2024, 10, 6), 'expense', 'oct-bills'),
        leg,
      ]
      ..transfers = [
        Transfer()
          ..id = 1
          ..expense.value = leg
      ];
    await tester.pumpWidget(MaterialApp(
        home: CategoryTransactionsPage(state,
            category: food, type: 'expense', month: DateTime(2024, 10))));
    expect(find.text('oct-food'), findsOneWidget);
    expect(find.text('nov-food'), findsNothing);
    expect(find.text('oct-bills'), findsNothing);
    expect(find.text('transfer-leg'), findsNothing);
    expect(find.text('Oct-2024 · 1 transaction'), findsOneWidget);
    expect(find.text('–4,101 Tk'), findsWidgets);
    // All-time variant includes November, still excludes transfer leg.
    await tester.pumpWidget(MaterialApp(
        home:
            CategoryTransactionsPage(state, category: food, type: 'expense')));
    expect(find.text('nov-food'), findsOneWidget);
    expect(find.text('transfer-leg'), findsNothing);
    expect(find.text('All time · 2 transactions'), findsOneWidget);
  });

  testWidgets('account detail category row opens account-filtered txs',
      (tester) async {
    final shan = Account()
      ..id = 1
      ..name = 'Shan'
      ..type = 'Cash'
      ..icon = 'cash';
    final bkash = Account()
      ..id = 2
      ..name = 'Bkash'
      ..type = 'Cash'
      ..icon = 'cash';
    final food = Category()
      ..id = 1
      ..name = 'Food'
      ..type = 'expense'
      ..icon = 'coffee';
    Transaction tx(int id, Account a, double amt, String desc) => Transaction()
      ..id = id
      ..amount = amt
      ..type = 'expense'
      ..description = desc
      ..creationDate = DateTime(2026, 12, id)
      ..category.value = food
      ..account.value = a;
    final state = AppState()
      ..user = (User()
        ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT'))
      ..accounts = [shan, bkash]
      ..categories = [food]
      ..transactions = [
        tx(1, shan, 76, 'shan-food-1'),
        tx(2, shan, 24, 'shan-food-2'),
        tx(3, bkash, 50, 'bkash-food'),
      ];
    await tester.pumpWidget(MaterialApp(home: AccountDetailPage(state, shan)));
    await tester.scrollUntilVisible(find.text('Food'), 200);
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    expect(find.text('shan-food-1'), findsOneWidget);
    expect(find.text('shan-food-2'), findsOneWidget);
    expect(find.text('bkash-food'), findsNothing);
    expect(find.text('Shan · 2 transactions'), findsOneWidget);
    expect(find.text('–100 Tk'), findsWidgets);
    // Back, then "All transactions >" opens every tx for the account.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('All transactions >'), 200);
    await tester.tap(find.text('All transactions >'));
    await tester.pumpAndSettle();
    expect(find.text('shan-food-1'), findsOneWidget);
    expect(find.text('bkash-food'), findsNothing);
  });

  testWidgets('select account sheet: tight title, account cards, tap returns',
      (tester) async {
    final shan = Account()
      ..id = 1
      ..name = 'Shan'
      ..type = 'Cash'
      ..icon = 'cash'
      ..initialBalance = -4830;
    final batch = Account()
      ..id = 2
      ..name = 'Batch Fund (12081) - 3800 cash - coin 30'
      ..type = 'Cash'
      ..icon = 'cash'
      ..initialBalance = 8251;
    final state = AppState()
      ..user = (User()
        ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT'))
      ..accounts = [shan, batch];
    Account? picked;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async => picked = await selectAccountModal(
                        context, state,
                        selectedId: shan.id),
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Select account'), findsOneWidget);
    expect(find.text('Shan'), findsOneWidget);
    expect(find.text('Tk –4,830'), findsOneWidget);
    expect(find.text('Tk 8,251'), findsOneWidget);
    // Item 9: first card starts right below the title (no 40dp void).
    final titleBottom = tester.getBottomLeft(find.text('Select account')).dy;
    final firstCardTop = tester.getTopLeft(find.text('Shan')).dy;
    expect(firstCardTop - titleBottom, lessThan(40));
    // Item 10: each account on its own card surface, gaps, no overlap.
    final cards = find
        .byType(Material)
        .evaluate()
        .map((e) => e.widget as Material)
        .where((m) => m.borderRadius == BorderRadius.circular(16))
        .toList();
    expect(cards.length, 2);
    final shanRect = tester.getRect(find.text('Shan'));
    final batchRect =
        tester.getRect(find.text('Batch Fund (12081) - 3800 cash - coin 30'));
    expect(batchRect.top, greaterThan(shanRect.bottom));
    await tester.tap(find.text('Batch Fund (12081) - 3800 cash - coin 30'));
    await tester.pumpAndSettle();
    expect(picked?.id, 2);
  });

  testWidgets('select category sheet: compact, title close above grid',
      (tester) async {
    Category cat(int id, String name) =>
        Category()..id = id..name = name..type = 'expense'..icon = 'coffee';
    final state = AppState()
      ..categories = [cat(1, 'Food'), cat(2, 'Bills'), cat(3, 'Health')];
    Category? picked;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async => picked =
                        await selectCategoryModal(context, state, 'expense'),
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Select category'), findsOneWidget);
    final titleBottom =
        tester.getBottomLeft(find.text('Select category')).dy;
    final gridTop = tester.getTopLeft(find.byType(GridView)).dy;
    expect(gridTop - titleBottom, lessThan(20));
    // Sheet sits low: title well below screen top (fits content).
    expect(tester.getTopLeft(find.text('Select category')).dy,
        greaterThan(200));
    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    expect(picked?.name, 'Bills');
  });

  testWidgets('settings rows each have a leading icon circle (item 12)',
      (tester) async {
    final state = AppState()
      ..user = (User()..theme = 'dark'
        ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT'));
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(state)));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    for (final t in ['Manage categories', 'Manage accounts',
        'Default account', 'Quick description chips', 'App theme',
        'Currency', 'Backup & restore', 'Features']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('GitHub'), findsNothing);
    // 5 SVG rows via IconAvatar + 3 Material rows in matching circles.
    expect(find.byType(IconAvatar), findsNWidgets(5));
    expect(find.byIcon(Icons.star_border), findsOneWidget);
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
    expect(find.byIcon(Icons.toggle_on_outlined), findsOneWidget);
    expect(find.byIcon(Icons.code), findsNothing);
    // 8 rows (GitHub row removed v1.0.5 item 6).
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(10));
    // Icon sits left of its title, aligned across rows.
    final iconX = tester.getTopLeft(find.byType(IconAvatar).first).dx;
    final titleX = tester.getTopLeft(find.text('Manage categories')).dx;
    expect(iconX, lessThan(titleX));
  });
}
