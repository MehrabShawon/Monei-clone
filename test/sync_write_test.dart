import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:monei/models.dart';
import 'package:monei/state.dart';

// v1.0.12: mutations use synchronous Isar writes (writeTxnSync/putSync/
// deleteSync/loadSync, like original Xpense 1.4.7). The data-layer
// methods keep Future signatures, but the DB write, in-memory update
// and notify must already be visible BEFORE the returned Future is
// awaited — that is what removes the frame+ lag after a tap.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    await Isar.initializeIsarCore(libraries: {
      Abi.linuxX64: '/home/hatch/workspace/xpense-clone/test_libs/libisar.so'
    });
    tmp = await Directory.systemTemp.createTemp('xpense_sync_');
  });

  test('save/delete/reorder land synchronously, before await', () async {
    final dir = Directory('${tmp.path}/sync')..createSync(recursive: true);
    final isar = await Isar.open(kSchemas, directory: dir.path, name: 'db');
    final state = AppState()..isar = isar;
    var notified = 0;
    state.addListener(() => notified++);

    final cash = Account()..name = 'Cash'..type = 'Cash'..icon = 'cash'
      ..position = 0..creationDate = DateTime.now();
    final bkash = Account()..name = 'Bkash'..type = 'Bank'..icon = 'wallet'
      ..position = 1..creationDate = DateTime.now();
    var f = state.saveAccount(cash);
    expect(isar.accounts.countSync(), 1);
    expect(state.accounts.map((a) => a.name), ['Cash']);
    expect(notified, 1);
    await f;
    await state.saveAccount(bkash);

    final food = Category()..name = 'Food'..type = 'expense'..icon = 'coffee'
      ..position = 0..creationDate = DateTime.now();
    f = state.saveCategory(food);
    expect(isar.categorys.countSync(), 1);
    expect(state.categories.single.name, 'Food');
    await f;

    final t = Transaction()..description = 'Tea'..amount = 10
      ..type = 'expense'..creationDate = DateTime(2026, 12, 14)..batchId = '';
    f = state.saveTransaction(t, account: cash, category: food);
    // Not awaited yet: write + list + balance + notify already done.
    expect(isar.transactions.countSync(), 1);
    expect(state.transactions.single.description, 'Tea');
    expect(state.balanceOf(cash), -10);
    await f;

    // Edit/move to another account, also synchronous.
    t.amount = 25;
    f = state.saveTransaction(t, account: bkash, category: food);
    expect(state.balanceOf(cash), 0);
    expect(state.balanceOf(bkash), -25);
    await f;
    final moved = isar.transactions.getSync(t.id)!;
    moved.account.loadSync();
    expect(moved.account.value?.name, 'Bkash');

    // Transfer pair, synchronous.
    final exp = Transaction()..description = 'Transfer'..amount = 100
      ..type = 'expense'..creationDate = DateTime(2026, 12, 14)
      ..batchId = 'sync-batch';
    final inc = Transaction()..description = 'Transfer'..amount = 100
      ..type = 'income'..creationDate = DateTime(2026, 12, 14)
      ..batchId = 'sync-batch';
    f = state.saveTransfer(expense: exp, income: inc, from: cash, to: bkash,
        transfer: Transfer()..batchId = 'sync-batch');
    expect(isar.transactions.countSync(), 3);
    expect(isar.transfers.countSync(), 1);
    expect(state.transactions.length, 3);
    await f;

    // Reorder, synchronous.
    f = state.reorderAccounts([bkash, cash]);
    expect(state.accounts.map((a) => a.name), ['Bkash', 'Cash']);
    expect(isar.accounts.getSync(bkash.id)!.position, 0);
    await f;

    // Delete transfer leg: pair + record gone synchronously.
    f = state.deleteTransaction(inc);
    expect(isar.transactions.countSync(), 1);
    expect(isar.transfers.countSync(), 0);
    expect(state.transactions.single.description, 'Tea');
    await f;

    // Delete category: tx survives unlinked, lists updated, no reload.
    f = state.deleteCategory(food);
    expect(isar.categorys.countSync(), 0);
    expect(state.categories, isEmpty);
    expect(state.transactions.single.category.value, isNull);
    await f;

    // Delete account: its txs gone, other account untouched.
    f = state.deleteAccount(bkash);
    expect(isar.accounts.countSync(), 1);
    expect(isar.transactions.countSync(), 0);
    expect(state.accounts.single.name, 'Cash');
    expect(state.transactions, isEmpty);
    await f;

    await isar.close();
  });
}
