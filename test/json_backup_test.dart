import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:monei/json_backup.dart';
import 'package:monei/models.dart';
import 'package:monei/state.dart';

Future<Map<String, Object>> snapshot(Isar isar) async {
  final accounts = await isar.accounts.where().findAll();
  final categories = await isar.categorys.where().findAll();
  final txs = await isar.transactions.where().findAll();
  final transfers = await isar.transfers.where().findAll();
  final budgets = await isar.budgets.where().findAll();
  double sum(String type) =>
      txs.where((t) => t.type == type).fold(0.0, (s, t) => s + t.amount);
  return {
    'accounts': accounts.length,
    'incomeCategories': categories.where((c) => c.type == 'income').length,
    'expenseCategories': categories.where((c) => c.type == 'expense').length,
    'incomeTx': txs.where((t) => t.type == 'income').length,
    'expenseTx': txs.where((t) => t.type == 'expense').length,
    'transfers': transfers.length,
    'budgets': budgets.length,
    'incomeTotal': sum('income'),
    'expenseTotal': sum('expense'),
    'accountOrder': [for (final a in accounts..sort((x, y) => x.position.compareTo(y.position))) a.id].join(','),
    'categoryOrder': [for (final c in categories..sort((x, y) => x.position.compareTo(y.position))) c.id].join(','),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    await Isar.initializeIsarCore(libraries: {
      Abi.linuxX64: '/home/hatch/workspace/xpense-clone/test_libs/libisar.so'
    });
    tmp = await Directory.systemTemp.createTemp('monei_json_test_');
  });

  test('JSON round-trip on copy of real backup is flawless', () async {
    final src = File('/home/hatch/workspace/your_files/xpense-merged-08_Nov_2026.isar');
    expect(await src.exists(), isTrue);
    final dir1 = Directory('${tmp.path}/src')..createSync(recursive: true);
    await src.copy('${dir1.path}/xpense-db.isar');
    final isar1 = await Isar.open(kSchemas, directory: dir1.path, name: 'xpense-db');
    final before = await snapshot(isar1);
    final users = await isar1.users.where().findAll();
    final json = JsonBackup.encodeToString(
      accounts: await isar1.accounts.where().findAll(),
      categories: await isar1.categorys.where().findAll(),
      transactions: await isar1.transactions.where().findAll(),
      transfers: await isar1.transfers.where().findAll(),
      budgets: await isar1.budgets.where().findAll(),
      user: users.isEmpty ? null : users.first,
    );
    await isar1.close();

    final dir2 = Directory('${tmp.path}/fresh')..createSync(recursive: true);
    final isar2 = await Isar.open(kSchemas, directory: dir2.path, name: 'fresh-db');
    JsonBackup.importInto(isar2, json);
    final after = await snapshot(isar2);
    // ignore: avoid_print
    print('JSON ROUNDTRIP before=$before after=$after');
    expect(after, before);

    // Corrupt JSON rejected, existing data untouched.
    expect(() => JsonBackup.importInto(isar2, '{"format":1,"accounts":['),
        throwsFormatException);
    expect(() => JsonBackup.importInto(isar2, '{"format":99}'),
        throwsFormatException);
    expect(await snapshot(isar2), before);
    await isar2.close();
  });
}
