import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:monei/icons.dart';
import 'package:monei/models.dart';
import 'package:monei/state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    await Isar.initializeIsarCore(libraries: {Abi.linuxX64: '/home/hatch/workspace/xpense-clone/test_libs/libisar.so'});
    tmp = await Directory.systemTemp.createTemp('xpense_test_');
  });

  test('import real merged backup', () async {
    final src = File('/home/hatch/workspace/your_files/xpense-merged-08_Nov_2026.isar');
    expect(await src.exists(), isTrue);
    final dir = Directory('${tmp.path}/import')..createSync(recursive: true);
    await src.copy('${dir.path}/xpense-db.isar');
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    final accounts = await isar.accounts.count();
    final categories = await isar.categorys.count();
    final transactions = await isar.transactions.count();
    final transfers = await isar.transfers.count();
    final budgets = await isar.budgets.count();
    final users = await isar.users.count();
    // ignore: avoid_print
    print('IMPORT COUNTS accounts=$accounts categories=$categories transactions=$transactions transfers=$transfers budgets=$budgets users=$users');
    expect(transactions, greaterThan(400));
    expect(accounts, greaterThan(0));
    final txs = await isar.transactions.where().findAll();
    int withAccount = 0, withCategory = 0;
    for (final t in txs) {
      await t.account.load(); await t.category.load();
      if (t.account.value != null) withAccount++;
      if (t.category.value != null) withCategory++;
    }
    // ignore: avoid_print
    print('LINKS withAccount=$withAccount withCategory=$withCategory of ${txs.length}');
    // Link direction: Account/Category own the forward `transactions` links,
    // Transaction.account/category are backlinks. Every transaction in the
    // real merged backup must resolve both.
    expect(withAccount, txs.length);
    expect(withCategory, txs.length);
    print('SAMPLE TX ${txs.take(5).map((t) => '${t.id}/${t.description}/${t.amount}/${t.type}/${t.creationDate}/batch=${t.batchId}').join(' | ')}');
    int accountLinkTotal = 0;
    for (final a in await isar.accounts.where().findAll()) { await a.transactions.load(); accountLinkTotal += a.transactions.length; print('FORWARD account ${a.name} txCount=${a.transactions.length}'); }
    expect(accountLinkTotal, txs.length);
    int categoryLinkTotal = 0;
    final catCounts = <String, int>{};
    for (final c in await isar.categorys.where().findAll()) { await c.transactions.load(); categoryLinkTotal += c.transactions.length; catCounts[c.name] = (catCounts[c.name] ?? 0) + c.transactions.length; print('FORWARD category ${c.name} txCount=${c.transactions.length}'); }
    expect(categoryLinkTotal, txs.length);
    // Spot-check known categories; only the two Adjustment categories are empty.
    expect(catCounts['Bills'], 93);
    expect(catCounts['Food'], 30);
    expect(catCounts.values.where((n) => n > 0).length, greaterThanOrEqualTo(11));
    final accs = await isar.accounts.where().findAll();
    for (final a in accs) {
      double bal = a.initialBalance;
      for (final t in txs.where((t) => t.account.value?.id == a.id)) {
        bal += t.type == 'income' ? t.amount : (t.type == 'expense' ? -t.amount : 0);
      }
      // ignore: avoid_print
      print('ACCOUNT ${a.name} type=${a.type} icon=${a.icon} position=${a.position} balance=$bal');
    }
    // Regression (Dec 14): the original sets a batchId on EVERY
    // transaction, so batchId must not be treated as "transfer leg".
    // Merged file has 0 Transfer records, so transfer count must be 0 and
    // account totals must be non-zero and reconcile with the balance.
    final withBatch = txs.where((t) => t.batchId != null).length;
    print('BATCHID withBatchId=$withBatch of ${txs.length} transfers=$transfers');
    expect(transfers, 0);
    final shan = accs.reduce((a, b) =>
        txs.where((t) => t.account.value?.id == a.id).length >=
                txs.where((t) => t.account.value?.id == b.id).length ? a : b);
    final shanTxs = txs.where((t) => t.account.value?.id == shan.id).toList();
    final summary = summarizeAccountTxs(shanTxs, const {});
    final shanBal = shan.initialBalance + summary.totInc - summary.totExp;
    print('ACCOUNT SUMMARY ${shan.name} nInc=${summary.nInc} nExp=${summary.nExp} '
        'nTr=${summary.nTr} totInc=${summary.totInc} totExp=${summary.totExp} '
        'initial=${shan.initialBalance} reconciledBalance=$shanBal');
    expect(summary.nTr, 0);
    expect(summary.totInc, greaterThan(0));
    expect(summary.totExp, greaterThan(0));
    expect(summary.nInc + summary.nExp, shanTxs.length);
    final cats = await isar.categorys.where().findAll();
    // ignore: avoid_print
    print('CATEGORIES ${cats.map((c) => '${c.name}/${c.type}/${c.icon}/pos${c.position}').join(' | ')}');
    final us = await isar.users.where().findAll();
    if (us.isNotEmpty) {
      // ignore: avoid_print
      print('USER theme=${us.first.theme} currency=${us.first.currency?.code} ${us.first.currency?.symbol} lang=${us.first.languageCode}/${us.first.countryCode} lastBackup=${us.first.lastBackup}');
    }
    await isar.close();
  });

  test('reorder persistence across close/reopen', () async {
    final dir = Directory('${tmp.path}/reorder')..createSync(recursive: true);
    var isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    final state = AppState(); state.isar = isar;
    await isar.writeTxn(() async {
      for (int i = 0; i < 3; i++) {
        await isar.accounts.put(Account()..name = 'A$i'..position = i);
        await isar.categorys.put(Category()..name = 'C$i'..position = i);
      }
    });
    await state.reload();
    await state.reorderAccounts([state.accounts[2], state.accounts[0], state.accounts[1]]);
    await state.reorderCategories([state.categories[1], state.categories[2], state.categories[0]]);
    await isar.close();
    isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    final state2 = AppState(); state2.isar = isar;
    await state2.reload();
    expect(state2.accounts.map((a) => a.name).toList(), ['A2', 'A0', 'A1']);
    expect(state2.categories.map((c) => c.name).toList(), ['C1', 'C2', 'C0']);
    // ignore: avoid_print
    print('REORDER OK accounts=${state2.accounts.map((a) => a.name)} categories=${state2.categories.map((c) => c.name)}');
    await isar.close();
  });

  test('write path via data layer keeps links (clone-written backup)', () async {
    final dir = Directory('${tmp.path}/links')..createSync(recursive: true);
    var isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    var state = AppState(); state.isar = isar;
    late Account main, other;
    late Category food, bills;
    await isar.writeTxn(() async {
      main = Account()..name = 'Main'..initialBalance = 100;
      other = Account()..name = 'Other';
      food = Category()..name = 'Food'..type = 'expense';
      bills = Category()..name = 'Bills'..type = 'expense';
      await isar.accounts.putAll([main, other]);
      await isar.categorys.putAll([food, bills]);
    });
    final t = Transaction()..description = 'Food'..amount = 50..type = 'expense';
    await state.saveTransaction(t, account: main, category: food);
    // Budget forward link + explicit unlink of a deselected category.
    final budget = Budget()..name = 'Monthly'..limit = 1000;
    await state.saveBudget(budget, [food, bills]);
    await state.saveBudget(budget, [food]);
    await isar.close();

    isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    state = AppState(); state.isar = isar;
    var tx = (await isar.transactions.where().findAll()).single;
    await tx.account.load(); await tx.category.load();
    print('WRITE-PATH account=${tx.account.value?.name} category=${tx.category.value?.name}');
    expect(tx.account.value?.name, 'Main');
    expect(tx.category.value?.name, 'Food');
    final b = (await isar.budgets.where().findAll()).single;
    await b.categories.load();
    expect(b.categories.map((c) => c.name).toList(), ['Food']);

    // Edit: move the transaction to another account/category.
    final otherAcc = (await isar.accounts.where().filter().nameEqualTo('Other').findAll()).single;
    final billsCat = (await isar.categorys.where().filter().nameEqualTo('Bills').findAll()).single;
    await state.saveTransaction(tx, account: otherAcc, category: billsCat);
    await isar.close();

    isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    state = AppState(); state.isar = isar;
    tx = (await isar.transactions.where().findAll()).single;
    await tx.account.load(); await tx.category.load();
    print('WRITE-PATH MOVED account=${tx.account.value?.name} category=${tx.category.value?.name}');
    expect(tx.account.value?.name, 'Other');
    expect(tx.category.value?.name, 'Bills');
    var mainAcc = (await isar.accounts.where().filter().nameEqualTo('Main').findAll()).single;
    await mainAcc.transactions.load();
    expect(mainAcc.transactions.length, 0);
    final otherAcc2 = (await isar.accounts.where().filter().nameEqualTo('Other').findAll()).single;

    // Transfer pair through the data layer.
    final batch = 'batch1';
    final exp = Transaction()..description = 'Transfer'..amount = 20..type = 'expense'..batchId = batch;
    final inc = Transaction()..description = 'Transfer'..amount = 20..type = 'income'..batchId = batch;
    await state.saveTransfer(expense: exp, income: inc, from: mainAcc, to: otherAcc2,
        transfer: Transfer()..batchId = batch);
    await isar.close();

    isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    state = AppState(); state.isar = isar;
    final legs = await isar.transactions.where().filter().batchIdEqualTo(batch).findAll();
    expect(legs.length, 2);
    for (final leg in legs) {
      await leg.account.load();
      expect(leg.account.value?.name, leg.type == 'expense' ? 'Main' : 'Other');
    }
    final tr = (await isar.transfers.where().findAll()).single;
    await tr.expense.load(); await tr.income.load();
    expect(tr.expense.value?.type, 'expense');
    expect(tr.income.value?.type, 'income');

    // Deleting one leg removes the pair and the Transfer record.
    await state.deleteTransaction(legs.first);
    expect(await isar.transactions.where().filter().batchIdEqualTo(batch).count(), 0);
    expect(await isar.transfers.count(), 0);

    // Deleting a category unlinks it but keeps the transaction.
    final bills2 = (await isar.categorys.where().filter().nameEqualTo('Bills').findAll()).single;
    await state.deleteCategory(bills2);
    await isar.close();

    isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    state = AppState(); state.isar = isar;
    tx = (await isar.transactions.where().findAll()).single;
    await tx.account.load(); await tx.category.load();
    expect(tx.category.value, isNull);
    expect(tx.account.value?.name, 'Other');

    // Deleting the account removes its transactions, leaves others intact.
    final other2 = (await isar.accounts.where().filter().nameEqualTo('Other').findAll()).single;
    await state.deleteAccount(other2);
    await isar.close();

    isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    expect(await isar.transactions.count(), 0);
    final remaining = await isar.accounts.where().findAll();
    expect(remaining.map((a) => a.name).toList(), ['Main']);
    print('WRITE-PATH OK create/move/transfer/delete/category/account');
    await isar.close();
  });

  test('batchId on normal tx is not a transfer; real pair excluded', () {
    Transaction tx(int id, String type, double amount, String? batch) =>
        Transaction()..id = id..type = type..amount = amount..batchId = batch;
    final txs = [
      tx(1, 'income', 1000, 'uuid-normal-1'),
      tx(2, 'expense', 300, 'uuid-normal-2'),
      tx(3, 'expense', 200, 'uuid-transfer'), // transfer leg out
      tx(4, 'income', 200, 'uuid-transfer'), // transfer leg in
    ];
    final s = summarizeAccountTxs(txs, {3, 4});
    expect(s.nInc, 1);
    expect(s.nExp, 1);
    expect(s.nTr, 2);
    expect(s.totInc, 1000);
    expect(s.totExp, 300);
  });

  test('default account + chips prefs', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    state.prefs = await SharedPreferences.getInstance();
    expect(state.chips, ['Food', 'Rickshaw', 'Groceries']);
    await state.setChips(['Food', 'Rickshaw', 'Groceries', 'Tea']);
    expect(state.chips.last, 'Tea');
    state.accounts = [Account()..id = 7..name = 'Main', Account()..id = 9..name = 'Other'];
    await state.setDefaultAccount(7);
    expect(state.defaultAccount?.name, 'Main');
    await state.setDefaultAccount(999); // deleted account fallback
    expect(state.defaultAccount, isNull);
    // ignore: avoid_print
    print('PREFS OK chips=${state.chips} defaultFallback=null');
  });

  test('Transportaion rename migration on merged copy + merge case', () async {
    final src = File('/home/hatch/workspace/your_files/xpense-merged-08_Nov_2026.isar');
    final dir = Directory('${tmp.path}/rename')..createSync(recursive: true);
    await src.copy('${dir.path}/xpense-db.isar');
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    var cats = await isar.categorys.where().findAll();
    final bad = cats.where((c) => c.name == 'Transportaion').toList();
    expect(bad.length, 1, reason: 'merged data has misspelled category');
    await bad.first.transactions.load();
    final linkedBefore = bad.first.transactions.length;
    final catCountBefore = cats.length;
    await fixTransportaionCategory(isar);
    cats = await isar.categorys.where().findAll();
    expect(cats.any((c) => c.name == 'Transportaion'), isFalse);
    final good = cats.where((c) => c.name == 'Transportation').toList();
    expect(good.length, 1);
    expect(cats.length, catCountBefore);
    await good.first.transactions.load();
    expect(good.first.transactions.length, linkedBefore);
    // idempotent
    await fixTransportaionCategory(isar);
    cats = await isar.categorys.where().findAll();
    expect(cats.where((c) => c.name == 'Transportation').length, 1);
    // ignore: avoid_print
    print('RENAME linkedTx=$linkedBefore categories=$catCountBefore');
    await isar.close();

    // merge case: both exist
    final dir2 = Directory('${tmp.path}/merge')..createSync(recursive: true);
    final db2 = await Isar.open(kSchemas, directory: dir2.path, name: 'xpense-db');
    final badC = Category()..name = 'Transportaion'..type = 'expense'
      ..icon = 'car'..position = 0..creationDate = DateTime(2024);
    final goodC = Category()..name = 'Transportation'..type = 'expense'
      ..icon = 'car'..position = 1..creationDate = DateTime(2024);
    final tx = Transaction()..description = 'bus'..amount = 50
      ..type = 'expense'..creationDate = DateTime(2026);
    await db2.writeTxn(() async {
      await db2.categorys.putAll([badC, goodC]);
      await db2.transactions.put(tx);
      badC.transactions.add(tx);
      await badC.transactions.save();
    });
    await fixTransportaionCategory(db2);
    final cats2 = await db2.categorys.where().findAll();
    expect(cats2.length, 1);
    expect(cats2.first.name, 'Transportation');
    await cats2.first.transactions.load();
    expect(cats2.first.transactions.length, 1);
    await db2.close();
  });

  test('SVG icon coverage: merged DB values + seeds resolve', () async {
    expect(allIconNames.length, 81);
    for (final sc in seedCategories) {
      expect(svgIconName(sc.icon), isNotNull, reason: 'seed ${sc.name} icon ${sc.icon}');
    }
    final src = File('/home/hatch/workspace/your_files/xpense-merged-08_Nov_2026.isar');
    final dir = Directory('${tmp.path}/icons')..createSync(recursive: true);
    await src.copy('${dir.path}/xpense-db.isar');
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    final values = <String>{};
    for (final c in await isar.categorys.where().findAll()) values.add(c.icon);
    for (final a in await isar.accounts.where().findAll()) values.add(a.icon);
    // ignore: avoid_print
    print('ICON VALUES ${values.toList()..sort()}');
    for (final v in values) {
      expect(svgIconName(v), isNotNull, reason: 'unmapped DB icon: $v');
    }
    await isar.close();
  });

  testWidgets('XIcon renders SVG asset tinted', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
        body: XIcon('wallet', size: 24, color: Colors.blue))));
    await tester.pump();
    expect(find.byType(SvgPicture), findsOneWidget);
  });
}
