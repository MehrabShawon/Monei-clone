import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:monei/currencies.dart';
import 'package:monei/models.dart';
import 'package:monei/pages_home.dart';
import 'package:monei/pages_settings.dart';
import 'package:monei/state.dart';
import 'package:monei/widgets.dart';

Transaction tx(String desc, double amt, String type, DateTime d,
        {Category? cat, Account? acc, String? batch}) =>
    Transaction()
      ..description = desc
      ..amount = amt
      ..type = type
      ..creationDate = d
      ..batchId = batch
      ..category.value = cat
      ..account.value = acc;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    await Isar.initializeIsarCore(libraries: {
      Abi.linuxX64: '/home/hatch/workspace/xpense-clone/test_libs/libisar.so'
    });
    tmp = await Directory.systemTemp.createTemp('xpense_feat_');
  });

  Future<AppState> stateWithPrefs(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    final s = AppState();
    s.prefs = await SharedPreferences.getInstance();
    return s;
  }

  test('feature toggle defaults ON and persists', () async {
    final s = await stateWithPrefs({});
    expect(s.featHideBalances, isTrue);
    await s.setFeature('feat_hide_balances', false);
    expect(s.featHideBalances, isFalse);
    // Fresh state reading the same prefs sees the persisted value.
    final s2 = AppState()..prefs = s.prefs;
    expect(s2.featHideBalances, isFalse);
  });

  test('stale removed-feature prefs are cleaned (v1.0.5)', () async {
    final s = await stateWithPrefs({
      'feat_csv': false, 'feat_accent': true, 'accent_index': 3,
      'feat_autocomplete': true, 'feat_undo_delete': false,
    });
    await s.cleanRemovedFeaturePrefs();
    for (final k in ['feat_csv', 'feat_accent', 'accent_index',
        'feat_autocomplete', 'feat_undo_delete']) {
      expect(s.prefs!.containsKey(k), isFalse, reason: k);
    }
  });

  test('hide balances mask + feature-off override', () async {
    final s = await stateWithPrefs({});
    expect(s.balancesHidden, isFalse);
    expect(s.balanceText('Tk 500'), 'Tk 500');
    await s.setBalancesHidden(true);
    expect(s.balancesHidden, isTrue);
    expect(s.balanceText('Tk 500'), '••••');
    // Feature off: balances always visible even if eye state is hidden.
    await s.setFeature('feat_hide_balances', false);
    expect(s.balancesHidden, isFalse);
    expect(s.balanceText('Tk 500'), 'Tk 500');
  });

  test('delete: single transaction and transfer pair', () async {
    final dir = Directory('${tmp.path}/delete')..createSync(recursive: true);
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'db');
    final state = AppState()..isar = isar;
    final cash = Account()..name = 'Cash'..type = 'Cash'..icon = 'cash';
    final bkash = Account()..name = 'Bkash'..type = 'Wallet'..icon = 'wallet';
    final food = Category()..name = 'Food'..type = 'expense'..icon = 'coffee';
    await isar.writeTxn(() async {
      await isar.accounts.putAll([cash, bkash]);
      await isar.categorys.put(food);
    });
    // Single transaction with batchId (original stamps every tx):
    // deleting it must not touch anything else.
    final t = tx('Lunch', 76, 'expense', DateTime(2026, 12, 14, 13),
        batch: 'uuid-1');
    await state.saveTransaction(t, account: cash, category: food);
    final keep = tx('Tea', 20, 'expense', DateTime(2026, 12, 14, 14),
        batch: 'uuid-2');
    await state.saveTransaction(keep, account: cash, category: food);
    await state.deleteTransaction(t);
    expect(await isar.transactions.count(), 1);
    expect((await isar.transactions.where().findAll()).single.description,
        'Tea');

    // Transfer pair + record are deleted together.
    final exp = tx('Transfer', 500, 'expense', DateTime(2026, 12, 14),
        batch: 'batch-9');
    final inc = tx('Transfer', 500, 'income', DateTime(2026, 12, 14),
        batch: 'batch-9');
    await state.saveTransfer(
        expense: exp, income: inc, from: cash, to: bkash,
        transfer: Transfer()..batchId = 'batch-9');
    expect(await isar.transactions.count(), 3);
    expect(await isar.transfers.count(), 1);
    await state.deleteTransaction(exp);
    expect(await isar.transactions.count(), 1);
    expect(await isar.transfers.count(), 0);
    await isar.close();
  });

  test('incremental save/delete without reload (v1.0.11 perf)', () async {
    final dir = await Directory.systemTemp.createTemp('xpense_perf_');
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'perf');
    final s = AppState()..isar = isar;
    final acc = Account()..name = 'Shan'..initialBalance = 1000;
    final cat = Category()..name = 'Food'..type = 'expense';
    await isar.writeTxn(() async {
      await isar.accounts.put(acc);
      await isar.categorys.put(cat);
    });
    await s.reload();
    final sw = Stopwatch()..start();
    await s.saveTransaction(
        tx('lunch', 50, 'expense', DateTime.now()),
        account: s.accounts.first, category: s.categories.first);
    // In-memory list + cached balance updated, no reload() call.
    expect(s.transactions.length, 1);
    expect(s.balanceOf(s.accounts.first), 950);
    expect(s.transactions.first.account.value?.name, 'Shan');
    await s.deleteTransaction(s.transactions.first);
    expect(s.transactions, isEmpty);
    expect(s.balanceOf(s.accounts.first), 1000);
    sw.stop();
    // ignore: avoid_print
    print('incremental save+delete: ${sw.elapsedMilliseconds}ms');
    await isar.close();
  });

  testWidgets('features page has 4 switches; removed features absent',
      (tester) async {
    final s = await stateWithPrefs({});
    s.user = User()..theme = 'dark'
      ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT');
    await tester.pumpWidget(MaterialApp(home: FeaturesPage(s)));
    await tester.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNWidgets(4));
    expect(find.text('Voice entry'), findsOneWidget);
    expect(s.featVoiceEntry, isTrue);
    expect(find.text('Hide balances'), findsOneWidget);
    expect(find.text('Auto backup'), findsOneWidget);
    expect(find.text('Delete confirmation'), findsOneWidget);
    expect(s.featDeleteConfirmation, isTrue); // default ON
    // Auto backup default ON; toggling persists.
    expect(s.featAutoBackup, isTrue);
    await tester.tap(find.text('Auto backup'));
    await tester.pumpAndSettle();
    expect(s.featAutoBackup, isFalse);
    await tester.tap(find.text('Auto backup'));
    await tester.pumpAndSettle();
    expect(s.featAutoBackup, isTrue);
    for (final t in ['Description autocomplete', 'Undo delete',
        'CSV export', 'Accent colour']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(s)));
    await tester.pumpAndSettle();
    expect(find.text('Export CSV'), findsNothing);
    expect(find.text('Accent colour'), findsNothing);
    expect(find.text('GitHub'), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Profile & settings'), findsNothing);
    expect(find.text('Features'), findsOneWidget);
    // Serial order by title length small->big, Backup forced last
    // (v1.0.6 item 3).
    const order = ['Fonts', 'Currency', 'Features', 'App theme', 'Default account',
        'Manage accounts', 'Manage categories', 'Quick description chips',
        'Backup & restore'];
    final ys = [for (final t in order) tester.getTopLeft(find.text(t)).dy];
    expect(ys, orderedEquals([...ys]..sort()));
  });

  testWidgets('home eye toggle masks total balance', (tester) async {
    final s = await stateWithPrefs({});
    s.user = User()..theme = 'dark'
      ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT');
    s.accounts = [
      Account()..id = 1..name = 'Cash'..type = 'Cash'
        ..icon = 'cash'..initialBalance = 1234,
      // Credit card: Limit line must still fit the compact card.
      Account()..id = 2..name = 'Shan'..type = 'Credit card'
        ..icon = 'card'..initialBalance = 50000,
    ];
    // Phone-sized surface (393dp wide, like Shawon's) so the
    // two-cards-fully-visible home layout is measured for real.
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: DashboardPage(s)));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    expect(find.textContaining('1,234'), findsWidgets);
    // Layout must not jump: balance block, account cards and the
    // Transactions heading sit at identical Y hidden vs visible.
    final balanceBox = find.byKey(const Key('home-balance-amount'));
    final cardsBox = find.byKey(const Key('home-account-cards'));
    final visibleBalanceSize = tester.getSize(balanceBox);
    // Bigger amount, tighter label gap (v1.0.6 item 4): 58dp block.
    expect(visibleBalanceSize.height, 58);
    final visibleCardsTop = tester.getTopLeft(cardsBox).dy;
    final visibleTxTop = tester.getTopLeft(find.text('Transactions')).dy;
    // Two cards fill the width (v1.0.7 item 4, v1.0.9 no-peek):
    // (393 - 18 left - 14 gap - 14 right) / 2 = 173.5, height 120.
    expect(tester.getSize(cardsBox).height, 120);
    final cardSize = tester.getSize(find.byType(AccountCardView).first);
    expect(cardSize.width, 173.5);
    expect(cardSize.height, 120);
    final firstCard = tester.getRect(find.byType(AccountCardView).at(0));
    final secondCard = tester.getRect(find.byType(AccountCardView).at(1));
    expect(firstCard.left, 18);
    expect(secondCard.right, closeTo(393 - 14, 0.5));
    expect(secondCard.right, lessThanOrEqualTo(393));
    // Equal gaps (v1.0.7 item 1): label->amount == amount->cards,
    // amount centred between them, in both visible and hidden states.
    void expectEqualGaps() {
      final label = tester.getRect(find.byKey(const Key('home-balance-label')));
      final amount = tester.getRect(find.byKey(const Key('home-balance-text')));
      final cards = tester.getRect(cardsBox);
      final gapAbove = amount.top - label.bottom;
      final gapBelow = cards.top - amount.bottom;
      expect(gapAbove, closeTo(gapBelow, 1.0),
          reason: 'gapAbove=$gapAbove gapBelow=$gapBelow');
    }
    expectEqualGaps();
    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    expect(find.text('••••'), findsWidgets);
    expect(find.textContaining('1,234'), findsNothing);
    expect(tester.getSize(balanceBox), visibleBalanceSize);
    expectEqualGaps();
    expect(tester.getTopLeft(cardsBox).dy, visibleCardsTop);
    expect(tester.getTopLeft(find.text('Transactions')).dy, visibleTxTop);
    // Feature off: eye gone, balance visible again.
    await s.setFeature('feat_hide_balances', false);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: DashboardPage(s)));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    expect(find.textContaining('1,234'), findsWidgets);
  });

  testWidgets('home cards: two fill width, third off-screen, any width '
      '(v1.0.9)', (tester) async {
    final s = await stateWithPrefs({});
    s.user = User()..theme = 'dark'
      ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT');
    s.accounts = [
      for (var i = 1; i <= 3; i++)
        Account()..id = i..name = 'Acc$i'..type = 'Cash'
          ..icon = 'cash'..initialBalance = i * 100,
    ];
    addTearDown(tester.view.reset);
    for (final w in [360.0, 393.0, 430.0]) {
      tester.view.physicalSize = Size(w, 852);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark(), home: DashboardPage(s)));
      await tester.pumpAndSettle();
      final cards = find.byType(AccountCardView);
      // Only two cards exist at rest: the third is not built, let
      // alone peeking, on every width.
      expect(cards, findsNWidgets(2), reason: 'width $w');
      final first = tester.getRect(cards.at(0));
      final second = tester.getRect(cards.at(1));
      expect(first.left, 18, reason: 'width $w');
      expect(first.width, (w - 46) / 2, reason: 'width $w');
      expect(second.right, closeTo(w - 14, 0.5), reason: 'width $w');
      // Where the third card would start: at/beyond the screen edge.
      expect(second.right + AccountCardView.homeGap,
          greaterThanOrEqualTo(w), reason: 'width $w');
    }
    // Scrolling right-to-left reveals the third card.
    tester.view.physicalSize = const Size(393, 852);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: DashboardPage(s)));
    await tester.pumpAndSettle();
    await tester.fling(find.byKey(const Key('home-account-cards')),
        const Offset(-300, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Acc3'), findsOneWidget);
    final third = tester.getRect(find.byType(AccountCardView).last);
    expect(third.left, lessThan(393));
    expect(third.right, lessThanOrEqualTo(393));
  });

  testWidgets('currency selected code black in light theme (v1.0.7 item 5)',
      (tester) async {
    final s = await stateWithPrefs({});
    s.user = User()..theme = 'light'
      ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT');
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.light(),
        home: SetupPage(s, editOnly: true)));
    await tester.pumpAndSettle();
    final bdt = tester.widget<Text>(find.text('BDT'));
    final usd = tester.widget<Text>(find.text('USD'));
    // Same primary colour as unselected codes (no blue accent)...
    expect(bdt.style!.color, usd.style!.color);
    expect(bdt.style!.color, isNull);
    // ...selection still visible via bolder weight.
    expect(bdt.style!.fontWeight, FontWeight.w600);
    expect(usd.style!.fontWeight, FontWeight.w500);
  });

  testWidgets('light theme dark-blue cards + pale header (v1.0.7 item 6)',
      (tester) async {
    final s = await stateWithPrefs({});
    s.user = User()..theme = 'light'
      ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT');
    s.accounts = [
      Account()..id = 1..name = 'Shan'..type = 'Cash'
        ..icon = 'cash'..initialBalance = -4830,
      Account()..id = 2..name = 'Bkash'..type = 'Cash'
        ..icon = 'cash'..initialBalance = -37,
    ];
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.light(), home: DashboardPage(s)));
    await tester.pumpAndSettle();
    // Sampled original colours.
    expect(XColors.lightCardBlue, const Color(0xFF3A5CA4));
    expect(XColors.lightHeader, const Color(0xFFF0F2FF));
    // Account card: dark blue fill, white amount, our format kept.
    final card = tester.widget<Container>(find
        .descendant(
            of: find.byType(AccountCardView).first,
            matching: find.byType(Container))
        .first);
    expect((card.decoration! as BoxDecoration).color,
        XColors.lightCardBlue);
    final amount = tester.widget<Text>(find.text('Tk –4,830'));
    expect(amount.style!.color, Colors.white);
    // Header pale lavender, balance dark navy.
    final header = tester.widget<Container>(find
        .ancestor(
            of: find.byKey(const Key('home-account-cards')),
            matching: find.byType(Container))
        .first);
    expect(header.color, XColors.lightHeader);
    final label = tester.widget<Text>(
        find.byKey(const Key('home-balance-label')));
    expect(label.style!.color, XColors.headerNavy);
    // FAB pale lavender.
    final fab = tester.widget<FloatingActionButton>(
        find.byType(FloatingActionButton).last);
    expect(fab.backgroundColor, XColors.lightFab);
    expect(fab.foregroundColor, XColors.onPeriwinkle);
  });

  test('light accent contrast ratios (v1.0.6 item 5)', () {
    double lum(Color c) {
      double f(double x) =>
          x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
      return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
    }
    double ratio(Color a, Color b) {
      final l = [lum(a), lum(b)]..sort((x, y) => y.compareTo(x));
      return (l[0] + 0.05) / (l[1] + 0.05);
    }
    // Periwinkle/labelBlue on white were 1.70/1.87 (unreadable).
    expect(ratio(XColors.periwinkle, Colors.white), lessThan(2));
    for (final bg in [Colors.white, const Color(0xFFF0F2F8),
        const Color(0xFFDCE6FF)]) {
      expect(ratio(XColors.lightAccent, bg), greaterThan(7),
          reason: 'lightAccent on $bg');
    }
    // White on sampled card blue #3A5CA4 is 6.47:1 (AA).
    expect(ratio(Colors.white, XColors.lightCardBlue),
        closeTo(6.47, 0.05));
  });

  testWidgets('light theme Statistics title uses dark accent', (tester) async {
    final s = await stateWithPrefs({});
    s.user = User()..theme = 'light'
      ..currency = allCurrencies().firstWhere((c) => c.code == 'BDT');
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.light(), home: ReportsPage(s)));
    await tester.pumpAndSettle();
    final title = tester.widget<Text>(find.text('Statistics'));
    expect(title.style!.color, XColors.lightAccent);
  });
}
