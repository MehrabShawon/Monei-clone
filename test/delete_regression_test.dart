import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:monei/models.dart';
import 'package:monei/state.dart';

// Regression for the Dec 14 2026 data-loss bug: deleting ONE transaction
// wiped ALL transactions. Root cause: real original-app data carries
// batchId == '' on every normal transaction (verified: 496/496 in the
// merged backup share that one empty batchId), and _transferPair treated
// ">=2 transactions share a batchId" as a transfer pair, so the pair was
// the whole database. A pair now exists only via a Transfer record.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    await Isar.initializeIsarCore(libraries: {
      Abi.linuxX64: '/home/hatch/workspace/xpense-clone/test_libs/libisar.so'
    });
    tmp = await Directory.systemTemp.createTemp('xpense_delete_');
  });

  Transaction mk(String desc, double amt, String type, DateTime d,
          {String? batch = ''}) =>
      Transaction()
        ..description = desc
        ..amount = amt
        ..type = type
        ..creationDate = d
        ..batchId = batch;

  test('delete one of many empty-batchId txs removes exactly one', () async {
    final dir = Directory('${tmp.path}/many')..createSync(recursive: true);
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'db');
    final state = AppState()..isar = isar;
    final cash = Account()..name = 'Cash'..type = 'Cash'..icon = 'cash';
    final bkash = Account()..name = 'Bkash'..type = 'Bank'..icon = 'wallet';
    final food = Category()..name = 'Food'..type = 'expense'..icon = 'coffee';
    final bills = Category()..name = 'Bills'..type = 'expense'..icon = 'bill';
    final salary = Category()..name = 'Salary'..type = 'income'..icon = 'cash';
    await isar.writeTxn(() async {
      await isar.accounts.putAll([cash, bkash]);
      await isar.categorys.putAll([food, bills, salary]);
    });
    // 30 transactions, all batchId '' like real data, across
    // accounts/categories/months.
    final saved = <Transaction>[];
    for (int i = 0; i < 30; i++) {
      final t = mk('tx$i', 10.0 + i, i % 5 == 0 ? 'income' : 'expense',
          DateTime(2026, 1 + (i % 12), 1 + (i % 27)));
      await state.saveTransaction(t,
          account: i.isEven ? cash : bkash,
          category: i % 5 == 0 ? salary : (i.isEven ? food : bills));
      saved.add(t);
    }
    expect(await isar.transactions.count(), 30);

    await state.deleteTransaction(saved[7]);
    expect(await isar.transactions.count(), 29);
    final remaining = await isar.transactions.where().findAll();
    expect(remaining.map((t) => t.id).toSet(),
        saved.where((t) => t.id != saved[7].id).map((t) => t.id).toSet());
    // Links of survivors intact.
    for (final t in remaining) {
      await t.account.load();
      await t.category.load();
      expect(t.account.value, isNotNull, reason: t.description);
      expect(t.category.value, isNotNull, reason: t.description);
    }
    // Delete another, still exactly one at a time.
    await state.deleteTransaction(saved[0]);
    expect(await isar.transactions.count(), 28);
    await isar.close();
  });

  test('delete one from real merged backup copy: 496 -> 495', () async {
    final src =
        File('/home/hatch/workspace/your_files/xpense-merged-08_Nov_2026.isar');
    expect(await src.exists(), isTrue);
    final dir = Directory('${tmp.path}/real')..createSync(recursive: true);
    await src.copy('${dir.path}/xpense-db.isar');
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    final state = AppState()..isar = isar;
    final txs = await isar.transactions.where().findAll();
    expect(txs.length, 496);
    // The fact that caused the bug, pinned forever:
    expect(txs.map((t) => t.batchId).toSet(), {''});
    final victim = txs.firstWhere((t) => t.description == 'food',
        orElse: () => txs.first);
    await state.deleteTransaction(victim);
    expect(await isar.transactions.count(), 495);
    expect(await isar.accounts.count(), 8);
    expect(await isar.categorys.count(), 13);
    await isar.close();
  });

  test('transfer pair delete removes exactly 2 legs + record', () async {
    final dir = Directory('${tmp.path}/pair')..createSync(recursive: true);
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'db');
    final state = AppState()..isar = isar;
    final cash = Account()..name = 'Cash'..type = 'Cash'..icon = 'cash';
    final bkash = Account()..name = 'Bkash'..type = 'Bank'..icon = 'wallet';
    final food = Category()..name = 'Food'..type = 'expense'..icon = 'coffee';
    await isar.writeTxn(() async {
      await isar.accounts.putAll([cash, bkash]);
      await isar.categorys.put(food);
    });
    for (int i = 0; i < 5; i++) {
      await state.saveTransaction(
          mk('keep$i', 20, 'expense', DateTime(2026, 12, i + 1)),
          account: cash, category: food);
    }
    final exp = mk('Transfer', 500, 'expense', DateTime(2026, 12, 14),
        batch: 'batch-xyz');
    final inc = mk('Transfer', 500, 'income', DateTime(2026, 12, 14),
        batch: 'batch-xyz');
    await state.saveTransfer(
        expense: exp, income: inc, from: cash, to: bkash,
        transfer: Transfer()..batchId = 'batch-xyz');
    expect(await isar.transactions.count(), 7);
    await state.deleteTransaction(inc);
    expect(await isar.transactions.count(), 5);
    expect(await isar.transfers.count(), 0);
    final left = await isar.transactions.where().findAll();
    expect(left.every((t) => t.description.startsWith('keep')), isTrue);
    await isar.close();
  });

  test('deleteAccount removes only its txs; deleteCategory keeps txs',
      () async {
    final dir = Directory('${tmp.path}/acc')..createSync(recursive: true);
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'db');
    final state = AppState()..isar = isar;
    final cash = Account()..name = 'Cash'..type = 'Cash'..icon = 'cash';
    final bkash = Account()..name = 'Bkash'..type = 'Bank'..icon = 'wallet';
    final food = Category()..name = 'Food'..type = 'expense'..icon = 'coffee';
    await isar.writeTxn(() async {
      await isar.accounts.putAll([cash, bkash]);
      await isar.categorys.put(food);
    });
    for (int i = 0; i < 4; i++) {
      await state.saveTransaction(
          mk('cash$i', 10, 'expense', DateTime(2026, 12, i + 1)),
          account: cash, category: food);
      await state.saveTransaction(
          mk('bkash$i', 10, 'expense', DateTime(2026, 12, i + 1)),
          account: bkash, category: food);
    }
    await state.deleteCategory(food);
    expect(await isar.transactions.count(), 8); // txs survive, unlinked
    expect(await isar.categorys.count(), 0);
    await state.deleteAccount(cash);
    expect(await isar.transactions.count(), 4);
    final left = await isar.transactions.where().findAll();
    expect(left.every((t) => t.description.startsWith('bkash')), isTrue);
    expect(await isar.accounts.count(), 1);
    await isar.close();
  });
}
