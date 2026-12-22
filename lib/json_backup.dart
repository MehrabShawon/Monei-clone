import 'dart:convert';
import 'package:isar_community/isar.dart';
import 'models.dart';

/// Monei JSON full backup (v1.0.0).
/// Format: {"app":"Monei","format":1,"exportedAt":...,
///  "accounts":[...],"categories":[...],"transactions":[...],
///  "transfers":[...],"budgets":[...],"user":{...}|null}
/// IDs and links are preserved exactly. Validation is strict: any
/// malformed record rejects the whole file before data is touched.
class JsonBackup {
  static Map<String, dynamic> encode({
    required List<Account> accounts,
    required List<Category> categories,
    required List<Transaction> transactions,
    required List<Transfer> transfers,
    required List<Budget> budgets,
    User? user,
  }) {
    for (final a in accounts) { a.transactions.loadSync(); }
    for (final c in categories) { c.transactions.loadSync(); }
    for (final b in budgets) { b.categories.loadSync(); }
    for (final t in transfers) { t.expense.loadSync(); t.income.loadSync(); }
    final txAccount = <int, int>{};
    final txCategory = <int, int>{};
    for (final a in accounts) {
      for (final t in a.transactions) { txAccount[t.id] = a.id; }
    }
    for (final c in categories) {
      for (final t in c.transactions) { txCategory[t.id] = c.id; }
    }
    return {
      'app': 'Monei',
      'format': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'accounts': [
        for (final a in accounts)
          {
            'id': a.id, 'name': a.name, 'type': a.type,
            'position': a.position, 'initialBalance': a.initialBalance,
            'ignoreBalance': a.ignoreBalance, 'icon': a.icon,
            'creationDate': a.creationDate.toIso8601String(),
          }
      ],
      'categories': [
        for (final c in categories)
          {
            'id': c.id, 'name': c.name, 'type': c.type, 'icon': c.icon,
            'position': c.position,
            'creationDate': c.creationDate.toIso8601String(),
          }
      ],
      'transactions': [
        for (final t in transactions)
          {
            'id': t.id, 'description': t.description, 'amount': t.amount,
            'type': t.type, 'creationDate': t.creationDate.toIso8601String(),
            'batchId': t.batchId,
            'accountId': txAccount[t.id], 'categoryId': txCategory[t.id],
          }
      ],
      'transfers': [
        for (final t in transfers)
          {
            'id': t.id, 'batchId': t.batchId,
            'expenseId': t.expense.value?.id, 'incomeId': t.income.value?.id,
          }
      ],
      'budgets': [
        for (final b in budgets)
          {
            'id': b.id, 'name': b.name, 'limit': b.limit, 'period': b.period,
            'creationDate': b.creationDate.toIso8601String(),
            'categoryIds': [for (final c in b.categories) c.id],
          }
      ],
      'user': user == null
          ? null
          : {
              'id': user.id, 'theme': user.theme,
              'languageCode': user.languageCode,
              'countryCode': user.countryCode,
              'lastBackup': user.lastBackup?.toIso8601String(),
              'currency': user.currency == null
                  ? null
                  : {
                      'code': user.currency!.code, 'name': user.currency!.name,
                      'symbol': user.currency!.symbol,
                      'flag': user.currency!.flag,
                      'number': user.currency!.number,
                      'decimalDigits': user.currency!.decimalDigits,
                      'namePlural': user.currency!.namePlural,
                      'thousandsSeparator': user.currency!.thousandsSeparator,
                      'decimalSeparator': user.currency!.decimalSeparator,
                      'symbolOnLeft': user.currency!.symbolOnLeft,
                      'spaceBetweenAmountAndSymbol':
                          user.currency!.spaceBetweenAmountAndSymbol,
                      'isFlagImage': user.currency!.isFlagImage,
                    },
            },
    };
  }

  static String encodeToString({
    required List<Account> accounts,
    required List<Category> categories,
    required List<Transaction> transactions,
    required List<Transfer> transfers,
    required List<Budget> budgets,
    User? user,
  }) =>
      const JsonEncoder.withIndent('  ').convert(encode(
        accounts: accounts, categories: categories,
        transactions: transactions, transfers: transfers,
        budgets: budgets, user: user,
      ));

  /// Strict validation. Throws FormatException on any problem.
  static Map<String, dynamic> decodeAndValidate(String text) {
    final dynamic root;
    try {
      root = jsonDecode(text);
    } catch (_) {
      throw const FormatException('Not a valid JSON backup file.');
    }
    if (root is! Map<String, dynamic>) {
      throw const FormatException('Backup root is not an object.');
    }
    if (root['format'] != 1) {
      throw const FormatException('Unsupported backup format version.');
    }
    for (final key in ['accounts', 'categories', 'transactions', 'transfers', 'budgets']) {
      if (root[key] is! List) {
        throw FormatException('Backup is missing "$key".');
      }
    }
    List<Map<String, dynamic>> rows(String key) => [
          for (final e in root[key] as List)
            if (e is Map<String, dynamic>)
              e
            else
              throw FormatException('Invalid record in "$key".')
        ];
    int reqInt(Map m, String k) {
      final v = m[k];
      if (v is int) return v;
      throw FormatException('Field "$k" must be an integer.');
    }
    double reqNum(Map m, String k) {
      final v = m[k];
      if (v is num) return v.toDouble();
      throw FormatException('Field "$k" must be a number.');
    }
    String reqStr(Map m, String k) {
      final v = m[k];
      if (v is String) return v;
      throw FormatException('Field "$k" must be text.');
    }
    DateTime reqDate(Map m, String k) {
      final v = DateTime.tryParse(reqStr(m, k));
      if (v == null) throw FormatException('Field "$k" is not a date.');
      return v;
    }
    void uniqueIds(List<Map<String, dynamic>> list, String key) {
      final seen = <int>{};
      for (final m in list) {
        if (!seen.add(reqInt(m, 'id'))) {
          throw FormatException('Duplicate id in "$key".');
        }
      }
    }

    final accounts = rows('accounts');
    final categories = rows('categories');
    final transactions = rows('transactions');
    final transfers = rows('transfers');
    final budgets = rows('budgets');
    uniqueIds(accounts, 'accounts');
    uniqueIds(categories, 'categories');
    uniqueIds(transactions, 'transactions');
    uniqueIds(transfers, 'transfers');
    uniqueIds(budgets, 'budgets');
    final accountIds = {for (final a in accounts) reqInt(a, 'id')};
    final categoryIds = {for (final c in categories) reqInt(c, 'id')};
    final txIds = {for (final t in transactions) reqInt(t, 'id')};

    for (final a in accounts) {
      reqStr(a, 'name'); reqStr(a, 'type'); reqInt(a, 'position');
      reqNum(a, 'initialBalance'); reqStr(a, 'icon'); reqDate(a, 'creationDate');
      if (a['ignoreBalance'] is! bool) {
        throw const FormatException('Field "ignoreBalance" must be true/false.');
      }
    }
    for (final c in categories) {
      reqStr(c, 'name'); reqStr(c, 'icon'); reqInt(c, 'position');
      reqDate(c, 'creationDate');
      if (c['type'] != 'income' && c['type'] != 'expense') {
        throw const FormatException('Category type must be income or expense.');
      }
    }
    for (final t in transactions) {
      reqStr(t, 'description'); reqNum(t, 'amount'); reqDate(t, 'creationDate');
      if (t['type'] != 'income' && t['type'] != 'expense') {
        throw const FormatException('Transaction type must be income or expense.');
      }
      if (t['batchId'] != null && t['batchId'] is! String) {
        throw const FormatException('Field "batchId" must be text or null.');
      }
      final aid = t['accountId'];
      if (aid != null && !accountIds.contains(aid)) {
        throw const FormatException('Transaction links to a missing account.');
      }
      final cid = t['categoryId'];
      if (cid != null && !categoryIds.contains(cid)) {
        throw const FormatException('Transaction links to a missing category.');
      }
    }
    for (final t in transfers) {
      reqStr(t, 'batchId');
      for (final k in ['expenseId', 'incomeId']) {
        if (t[k] != null && !txIds.contains(t[k])) {
          throw FormatException('Transfer links to a missing transaction ($k).');
        }
      }
    }
    for (final b in budgets) {
      reqStr(b, 'name'); reqNum(b, 'limit'); reqStr(b, 'period');
      reqDate(b, 'creationDate');
      if (b['categoryIds'] is! List ||
          (b['categoryIds'] as List).any((e) => !categoryIds.contains(e))) {
        throw const FormatException('Budget links to a missing category.');
      }
    }
    return root;
  }

  /// Replace all data with the validated backup, preserving IDs/links.
  /// Validation runs first, so a corrupt file never touches existing data.
  static void importInto(Isar isar, String text) {
    final root = decodeAndValidate(text);
    List<Map<String, dynamic>> rows(String key) =>
        [for (final e in root[key] as List) e as Map<String, dynamic>];
    isar.writeTxnSync(() {
      isar.accounts.clearSync();
      isar.categorys.clearSync();
      isar.transactions.clearSync();
      isar.transfers.clearSync();
      isar.budgets.clearSync();
      isar.users.clearSync();

      final accounts = <int, Account>{};
      for (final m in rows('accounts')) {
        final a = Account()
          ..id = m['id'] as int
          ..name = m['name'] as String
          ..type = m['type'] as String
          ..position = m['position'] as int
          ..initialBalance = (m['initialBalance'] as num).toDouble()
          ..ignoreBalance = m['ignoreBalance'] as bool
          ..icon = m['icon'] as String
          ..creationDate = DateTime.parse(m['creationDate'] as String);
        accounts[a.id] = a;
      }
      isar.accounts.putAllSync(accounts.values.toList());

      final categories = <int, Category>{};
      for (final m in rows('categories')) {
        final c = Category()
          ..id = m['id'] as int
          ..name = m['name'] as String
          ..type = m['type'] as String
          ..icon = m['icon'] as String
          ..position = m['position'] as int
          ..creationDate = DateTime.parse(m['creationDate'] as String);
        categories[c.id] = c;
      }
      isar.categorys.putAllSync(categories.values.toList());

      final txs = <int, Transaction>{};
      for (final m in rows('transactions')) {
        final t = Transaction()
          ..id = m['id'] as int
          ..description = m['description'] as String
          ..amount = (m['amount'] as num).toDouble()
          ..type = m['type'] as String
          ..creationDate = DateTime.parse(m['creationDate'] as String)
          ..batchId = m['batchId'] as String?;
        txs[t.id] = t;
      }
      isar.transactions.putAllSync(txs.values.toList());

      for (final m in rows('transactions')) {
        final t = txs[m['id'] as int]!;
        final a = accounts[m['accountId']];
        if (a != null) { a.transactions.add(t); }
        final c = categories[m['categoryId']];
        if (c != null) { c.transactions.add(t); }
      }
      for (final a in accounts.values) { a.transactions.saveSync(); }
      for (final c in categories.values) { c.transactions.saveSync(); }

      for (final m in rows('transfers')) {
        final tr = Transfer()
          ..id = m['id'] as int
          ..batchId = m['batchId'] as String;
        isar.transfers.putSync(tr);
        if (m['expenseId'] != null) tr.expense.value = txs[m['expenseId']];
        if (m['incomeId'] != null) tr.income.value = txs[m['incomeId']];
        tr.expense.saveSync();
        tr.income.saveSync();
      }

      for (final m in rows('budgets')) {
        final b = Budget()
          ..id = m['id'] as int
          ..name = m['name'] as String
          ..limit = (m['limit'] as num).toDouble()
          ..period = m['period'] as String
          ..creationDate = DateTime.parse(m['creationDate'] as String);
        isar.budgets.putSync(b);
        b.categories.addAll([
          for (final id in m['categoryIds'] as List) categories[id]!
        ]);
        b.categories.saveSync();
      }

      final um = root['user'];
      if (um is Map<String, dynamic>) {
        final u = User()
          ..id = (um['id'] as int?) ?? Isar.autoIncrement
          ..theme = (um['theme'] as String?) ?? 'system'
          ..languageCode = (um['languageCode'] as String?) ?? 'en'
          ..countryCode = (um['countryCode'] as String?) ?? 'US'
          ..lastBackup = um['lastBackup'] == null
              ? null
              : DateTime.tryParse(um['lastBackup'] as String);
        final cm = um['currency'];
        if (cm is Map<String, dynamic>) {
          u.currency = Currency()
            ..code = cm['code'] as String
            ..name = cm['name'] as String
            ..symbol = cm['symbol'] as String
            ..flag = cm['flag'] as String?
            ..number = cm['number'] as int
            ..decimalDigits = cm['decimalDigits'] as int
            ..namePlural = cm['namePlural'] as String
            ..thousandsSeparator = cm['thousandsSeparator'] as String
            ..decimalSeparator = cm['decimalSeparator'] as String
            ..symbolOnLeft = cm['symbolOnLeft'] as bool
            ..spaceBetweenAmountAndSymbol =
                cm['spaceBetweenAmountAndSymbol'] as bool
            ..isFlagImage = cm['isFlagImage'] as bool;
        }
        isar.users.putSync(u);
      }
    });
  }
}
