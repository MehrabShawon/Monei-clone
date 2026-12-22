import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'auto_backup.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';
import 'voice_parse.dart' show inferCategoryCandidates;

const kSchemas = [AccountSchema, CategorySchema, TransactionSchema, TransferSchema, BudgetSchema, UserSchema];

class SeedCat { final String name, type, icon; const SeedCat(this.name, this.type, this.icon); }
const seedCategories = <SeedCat>[
  SeedCat('Adjustment','expense','adjustment'), SeedCat('Allowance','income','allowance'),
  SeedCat('Award','income','award'), SeedCat('Beauty','expense','beauty'),
  SeedCat('Bills','expense','bill'), SeedCat('Bonus','income','bonus'),
  SeedCat('Cashback','income','cashback'), SeedCat('Clothing','expense','shirt'),
  SeedCat('Dividend','income','dividend'), SeedCat('Education','expense','education'),
  SeedCat('Entertainment','expense','entertainment'), SeedCat('Fitness','expense','weight'),
  SeedCat('Food','expense','coffee'), SeedCat('Furniture','expense','home'),
  SeedCat('Gifts','expense','gift'), SeedCat('Groceries','expense','basket'),
  SeedCat('Health','expense','hospital'), SeedCat('Interest','income','percentage-square'),
  SeedCat('Investment','expense','investment'), SeedCat('Others','expense','other'),
  SeedCat('Refund','income','refund'), SeedCat('Salary','income','briefcase'),
  SeedCat('Shopping','expense','shopping-cart'), SeedCat('Transportation','expense','car'),
  SeedCat('Travel','expense','airplane'),
];

/// All-time summary of one account's transactions. Transfer legs (ids in
/// [transferTxIds], from the Transfer collection) are counted separately
/// and excluded from income/expense totals, so
/// initial + totalIncome - totalExpense reconciles with the balance
/// modulo transfers. A normal transaction that merely carries a batchId
/// (the original sets one on every transaction) is NOT a transfer.
({int nInc, int nExp, int nTr, double totInc, double totExp})
    summarizeAccountTxs(List<Transaction> txs, Set<int> transferTxIds) {
  var nInc = 0, nExp = 0, nTr = 0;
  var totInc = 0.0, totExp = 0.0;
  for (final t in txs) {
    if (transferTxIds.contains(t.id)) { nTr++; continue; }
    if (t.type == 'income') { nInc++; totInc += t.amount; }
    else if (t.type == 'expense') { nExp++; totExp += t.amount; }
  }
  return (nInc: nInc, nExp: nExp, nTr: nTr, totInc: totInc, totExp: totExp);
}

/// One-time data fix (Shawon approved): rename misspelled category
/// "Transportaion" to "Transportation". If both exist (same type), merge:
/// move transaction (and budget) links to the correct category and delete
/// the misspelled one. Idempotent; safe to run on every load/restore.
Future<void> fixTransportaionCategory(Isar db) async {
  // Synchronous Isar ops (v1.0.12, like the original app): the write
  // lands immediately instead of a frame+ later. Future signature kept
  // so callers/tests are unchanged.
  final cats = db.categorys.where().findAllSync();
  final bad = cats.where((c) => c.name == 'Transportaion').toList();
  if (bad.isEmpty) return;
  db.writeTxnSync(() {
    for (final b in bad) {
      final good = cats.where((c) =>
          c.name == 'Transportation' && c.type == b.type && c.id != b.id)
          .firstOrNull;
      if (good == null) {
        b.name = 'Transportation';
        db.categorys.putSync(b);
      } else {
        b.transactions.loadSync();
        good.transactions.loadSync();
        good.transactions.addAll(b.transactions);
        good.transactions.saveSync();
        b.transactions.clear();
        b.transactions.saveSync();
        final budgets = db.budgets.where().findAllSync();
        for (final budget in budgets) {
          budget.categories.loadSync();
          if (budget.categories.any((c) => c.id == b.id)) {
            budget.categories.remove(b);
            budget.categories.add(good);
            budget.categories.saveSync();
          }
        }
        db.categorys.deleteSync(b.id);
      }
    }
  });
}

class DescriptionChip {
  final String label;
  final int? categoryId;
  const DescriptionChip(this.label, [this.categoryId]);
  Map<String, dynamic> toJson() => {'label': label, 'categoryId': categoryId};
  factory DescriptionChip.fromJson(Map<String, dynamic> j) =>
      DescriptionChip(j['label'] as String, j['categoryId'] as int?);
  DescriptionChip withCategory(int? id) => DescriptionChip(label, id);
}

class AppState extends ChangeNotifier {
  void refresh() => notifyListeners();
  Isar? isar;
  List<Account> accounts = [];
  List<Category> categories = [];
  List<Transaction> transactions = [];
  List<Budget> budgets = [];
  List<Transfer> transfers = [];
  User? user;
  SharedPreferences? prefs;
  bool loaded = false;
  Map<int, double> _balances = {};
  void _recomputeBalances() {
    _balances = {for (final a in accounts) a.id: a.initialBalance};
    for (final t in transactions) {
      final id = t.account.value?.id;
      if (id == null || !_balances.containsKey(id)) continue;
      _balances[id] = _balances[id]! +
          (t.type == 'income' ? t.amount : t.type == 'expense' ? -t.amount : 0);
    }
  }
  bool get needsSetup => user == null;

  int? get defaultAccountId => prefs?.getInt('defaultAccountId');
  Account? get defaultAccount {
    final id = defaultAccountId;
    if (id == null) return null;
    for (final a in accounts) { if (a.id == id) return a; }
    return null;
  }
  Future<void> setDefaultAccount(int? id) async {
    if (id == null) { await prefs?.remove('defaultAccountId'); }
    else { await prefs?.setInt('defaultAccountId', id); }
    notifyListeners();
  }
  // Quick description chips carry a category (Shawon Dec 14 4:04 PM,
  // v1.0.10): tapping a chip fills Description + Category, type
  // follows the category. Stored in prefs as JSON under
  // 'descriptionChipsV2' ([{label, categoryId}]); the legacy
  // 'descriptionChips' label list is still written for downgrade
  // compatibility and read when V2 is absent. Legacy chips
  // auto-match a category (exact name, else the voice inference
  // dictionary: Rickshaw -> Transportation) until the user edits
  // them, which persists V2 (explicit None stays None). A deleted
  // category resolves to null gracefully. Schema untouched.
  List<DescriptionChip> get descriptionChips {
    final raw = prefs?.getString('descriptionChipsV2');
    if (raw != null) {
      try {
        return [
          for (final e in jsonDecode(raw) as List)
            DescriptionChip.fromJson(e as Map<String, dynamic>)
        ];
      } catch (_) {/* fall through to legacy */}
    }
    final labels = prefs?.getStringList('descriptionChips') ??
        const ['Food', 'Rickshaw', 'Groceries'];
    return [for (final l in labels) DescriptionChip(l, _autoMatchCategory(l)?.id)];
  }

  Category? _autoMatchCategory(String label) {
    final lower = label.trim().toLowerCase();
    for (final c in categories) {
      if (c.name.toLowerCase() == lower) return c;
    }
    for (final cand in inferCategoryCandidates(label)) {
      for (final c in categories) {
        if (c.name.toLowerCase() == cand.toLowerCase()) return c;
      }
    }
    return null;
  }

  /// The chip's category if it still exists, else null.
  Category? categoryForChip(DescriptionChip chip) {
    final id = chip.categoryId;
    if (id == null) return null;
    for (final c in categories) { if (c.id == id) return c; }
    return null;
  }

  Future<void> setDescriptionChips(List<DescriptionChip> v) async {
    await prefs?.setString('descriptionChipsV2',
        jsonEncode([for (final c in v) c.toJson()]));
    await prefs?.setStringList(
        'descriptionChips', [for (final c in v) c.label]);
    notifyListeners();
  }

  List<String> get chips => [for (final c in descriptionChips) c.label];
  Future<void> setChips(List<String> v) async {
    final existing = {for (final c in descriptionChips) c.label: c.categoryId};
    await setDescriptionChips(
        [for (final l in v) DescriptionChip(l, existing[l])]);
  }

  // ---- Optional features (v1.0.4, Shawon's pick 7) -------------------
  // Hide balances has an on/off switch in Settings -> Features, default
  // ON, persisted in SharedPreferences (schema untouched). Turning it
  // off hides/disables it cleanly. (CSV export, accent colour,
  // description autocomplete and undo delete were removed entirely in
  // v1.0.5 at Shawon's request.)
  bool get featHideBalances => prefs?.getBool('feat_hide_balances') ?? true;

  // Auto backup (v1.0.5): local copy of the DB every day 11:55 PM,
  // every file kept (no auto deletion), on/off in
  // Settings -> Features, default ON.
  bool get featAutoBackup => prefs?.getBool('feat_auto_backup') ?? true;

  // Voice entry (v1.0.8 experiment): mic button on Home, on/off in
  // Settings -> Features, default ON. Recognizer language 'en'|'bn'
  // remembered; Bangla falls back to English if the phone has no
  // Bangla speech service.
  bool get featVoiceEntry => prefs?.getBool('feat_voice_entry') ?? true;

  // Delete confirmation (v1.0.11): Settings -> Features, default ON.
  // OFF deletes a transaction immediately, no dialog. Account and
  // category delete warnings always show regardless.
  bool get featDeleteConfirmation =>
      prefs?.getBool('feat_delete_confirmation') ?? true;
  DateTime? get lastAutoBackup {
    final ms = prefs?.getInt('last_auto_backup_ms');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static const _autoBackupChannel =
      MethodChannel('com.shawon.xpense/auto_backup');

  Future<Directory> autoBackupDir() async {
    final ext = await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    return Directory('${ext.path}/Monei backups');
  }

  /// Persist paths for the native receiver, (re)schedule or cancel the
  /// nightly alarm, and catch up immediately if a slot was missed.
  Future<void> configureAutoBackup() async {
    try {
    final db = await dbDir();
    final dest = await autoBackupDir();
    await prefs?.setString('auto_backup_db_path', '${db.path}/xpense-db.isar');
    await prefs?.setString('auto_backup_dir', dest.path);
    try {
      await _autoBackupChannel
          .invokeMethod(featAutoBackup ? 'schedule' : 'cancel');
      // Native receiver records its runs in the same prefs file; the
      // Dart cache can be stale, so read the authoritative value back.
      final ms = await _autoBackupChannel.invokeMethod<int>('lastBackupMs');
      if (ms != null && ms > 0) {
        await prefs?.setInt('last_auto_backup_ms', ms);
      }
    } catch (_) {/* tests / non-Android: catch-up below still works */}
    if (featAutoBackup && autoBackupDue(lastAutoBackup, DateTime.now())) {
      await runAutoBackupNow();
    }
    } catch (_) {/* never block app start on backup setup */}
  }

  Future<void> setAutoBackup(bool v) async {
    await prefs?.setBool('feat_auto_backup', v);
    notifyListeners();
    await configureAutoBackup();
    notifyListeners();
  }

  Future<void> runAutoBackupNow() async {
    try {
      final db = await dbDir();
      final src = File('${db.path}/xpense-db.isar');
      if (!await src.exists()) return;
      await performAutoBackup(
          dbFile: src, destDir: await autoBackupDir(), now: DateTime.now());
      await prefs?.setInt(
          'last_auto_backup_ms', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {/* never block app start on a backup failure */}
  }

  Future<void> setFeature(String key, bool v) async {
    await prefs?.setBool(key, v);
    notifyListeners();
  }

  /// Drop prefs left behind by removed features (CSV export, accent
  /// colour, description autocomplete, undo delete — removed v1.0.5)
  /// so none of them can resurface.
  Future<void> cleanRemovedFeaturePrefs() async {
    await prefs?.remove('feat_csv');
    await prefs?.remove('feat_accent');
    await prefs?.remove('accent_index');
    await prefs?.remove('feat_autocomplete');
    await prefs?.remove('feat_undo_delete');
  }

  /// Privacy eye state (idea 7). Only effective while the feature is on;
  /// with the feature off balances are always visible.
  bool get balancesHidden =>
      featHideBalances && (prefs?.getBool('balances_hidden') ?? false);
  Future<void> setBalancesHidden(bool v) async {
    await prefs?.setBool('balances_hidden', v);
    notifyListeners();
  }
  /// Mask a formatted balance when hidden: "••••".
  String balanceText(String formatted) => balancesHidden ? '••••' : formatted;

  String get currencySymbol => user?.currency?.symbol ?? r'$';
  String money(double v) {
    final c = user?.currency;
    // No decimals by default (Shawon, Dec 14): "Tk 76", "Tk –4830", "Tk 0".
    // Decimals only when the amount itself has a fractional part
    // (76.5 -> "Tk 76.50"). No settings toggle.
    final dec = c?.decimalDigits ?? 2;
    final fixed = v.abs().toStringAsFixed(dec == 0 ? 2 : dec);
    final showDecimals = double.parse(fixed) % 1 != 0;
    var s = showDecimals ? fixed : fixed.split('.')[0];
    final parts = s.split('.');
    final buf = StringBuffer();
    final digits = parts[0];
    // Comma rule (Shawon, Dec 14 4:07 PM reversal): lakh/Indian
    // grouping from 1,000 up — first group 3 digits from the right,
    // then groups of 2 (1,000 / 4,860 / 10,000 / 1,10,000 /
    // 3,51,605 / 1,19,432). Everywhere, all formatters.
    if (digits.length <= 3) {
      buf.write(digits);
    } else {
      final sep = c?.thousandsSeparator ?? ',';
      final groups = <String>[digits.substring(digits.length - 3)];
      var rest = digits.substring(0, digits.length - 3);
      while (rest.length > 2) {
        groups.insert(0, rest.substring(rest.length - 2));
        rest = rest.substring(0, rest.length - 2);
      }
      if (rest.isNotEmpty) groups.insert(0, rest);
      buf.write(groups.join(sep));
    }
    s = buf.toString() + (parts.length > 1 ? (c?.decimalSeparator ?? '.') + parts[1] : '');
    // Space between symbol and amount everywhere (Shawon, Dec 14 v1.0.3):
    // "Tk 50", "$ 50", "¥ 50" (trailing symbol: "50 ¥"). Stored BDT symbol
    // carries a leading space (" Tk"), trimmed before joining.
    final sym = currencySymbol.trim();
    // Negative: en dash attached to the number, space after symbol
    // (Shawon, Dec 14 v1.0.7): "Tk –4,830", "Tk –663".
    // Trailing symbol: "–50 ¥".
    if (v < 0) {
      return (c?.symbolOnLeft ?? true) ? '$sym –$s' : '–$s $sym';
    }
    return (c?.symbolOnLeft ?? true) ? '$sym $s' : '$s $sym';
  }

  /// Daily net totals (Today/Yesterday right side; Shawon Dec 14
  /// 4:06 PM): amount-first row style "–663 Tk" / "+500 Tk".
  String signedMoneyValue(double v) => rowMoney(v);

  /// Account-detail Categories + category-page header (Shawon,
  /// Dec 14 4:06 PM, replacing the 3:46 PM "Tk +600" style): row
  /// style, number first — "+2,39,519 Tk" / "–1,19,432 Tk".
  String categorySignedMoney(double v) => rowMoney(v);

  /// Transaction-row amount (v1.0.7 item 3): number first, symbol
  /// after — "–76 Tk" expense, "+500 Tk" income (plus kept, attached
  /// like the dash). Comma/decimal rules same as money().
  String rowMoney(double v) {
    final sym = currencySymbol.trim();
    final num = money(v.abs()).replaceAll(sym, '').trim();
    return v < 0 ? '–$num $sym' : '+$num $sym';
  }

  static Future<Directory> dbDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/db');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<void> init() async {
    // Perf (v1.0.11): prefs + db dir in parallel; auto-backup setup
    // and stale-pref cleanup deferred until after first frame data.
    final results = await Future.wait<dynamic>([
      SharedPreferences.getInstance(),
      dbDir(),
    ]);
    prefs = results[0] as SharedPreferences;
    final dir = results[1] as Directory;
    isar = await Isar.open(kSchemas, directory: dir.path, name: 'xpense-db');
    await reload();
    loaded = true;
    notifyListeners();
    // Non-critical: never block startup on these.
    cleanRemovedFeaturePrefs();
    configureAutoBackup();
  }

  Future<void> reload() async {
    final db = isar!;
    // Perf (v1.0.11): all collections queried in parallel; links
    // resolved from the FORWARD side (one load per account/category,
    // ~20 total) instead of two sequential backlink loads per
    // transaction (~1000 awaits for 500 transactions — the main
    // startup/save lag). Backlink values are set in memory only.
    final results = await Future.wait<dynamic>([
      db.accounts.where().findAll(),
      db.categorys.where().findAll(),
      db.transactions.where().findAll(),
      db.budgets.where().findAll(),
      db.transfers.where().findAll(),
      db.users.where().findAll(),
    ]);
    accounts = results[0] as List<Account>;
    categories = results[1] as List<Category>;
    transactions = results[2] as List<Transaction>;
    budgets = results[3] as List<Budget>;
    transfers = results[4] as List<Transfer>;
    final users = results[5] as List<User>;
    accounts.sort((a, b) => a.position != b.position ? a.position.compareTo(b.position) : a.id.compareTo(b.id));
    categories.sort((a, b) => a.position != b.position ? a.position.compareTo(b.position) : a.id.compareTo(b.id));
    transactions.sort((a, b) => b.creationDate.compareTo(a.creationDate));
    user = users.isEmpty ? null : users.first;
    if (categories.any((c) => c.name == 'Transportaion')) {
      await fixTransportaionCategory(db);
      categories = await db.categorys.where().findAll();
      categories.sort((a, b) => a.position != b.position ? a.position.compareTo(b.position) : a.id.compareTo(b.id));
    }
    final byId = {for (final t in transactions) t.id: t};
    await Future.wait([
      for (final a in accounts) a.transactions.load(),
      for (final c in categories) c.transactions.load(),
      for (final b in budgets) b.categories.load(),
      for (final tr in transfers) ...[tr.expense.load(), tr.income.load()],
    ]);
    for (final a in accounts) {
      for (final lt in a.transactions) {
        byId[lt.id]?.account.value = a;
      }
    }
    for (final c in categories) {
      for (final lt in c.transactions) {
        byId[lt.id]?.category.value = c;
      }
    }
    _recomputeBalances();
    notifyListeners();
  }

  /// Ids of transactions that are real transfer legs, per the Transfer
  /// collection (authoritative). NOTE: the original app sets batchId='' (empty) on
  /// EVERY transaction, not just transfers, so batchId presence
  /// must never be used to identify transfer legs.
  Set<int> get transferTxIds => {
        for (final tr in transfers) ...[
          if (tr.expense.value != null) tr.expense.value!.id,
          if (tr.income.value != null) tr.income.value!.id,
        ],
      };

  double balanceOf(Account a) =>
      _balances[a.id] ?? a.initialBalance; // cached, see _recomputeBalances
  double get totalBalance => accounts.where((a) => !a.ignoreBalance).fold(0.0, (s, a) => s + balanceOf(a));
  double get totalIncome => transactions.where((t) => t.type == 'income').fold(0.0, (s, t) => s + t.amount);
  double get totalExpense => transactions.where((t) => t.type == 'expense').fold(0.0, (s, t) => s + t.amount);

  double budgetSpent(Budget b) {
    final now = DateTime.now();
    DateTime start;
    if (b.period == 'Weekly') { start = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1)); }
    else if (b.period == 'Yearly') { start = DateTime(now.year); }
    else { start = DateTime(now.year, now.month); }
    final catIds = b.categories.map((c) => c.id).toSet();
    return transactions.where((t) => t.type == 'expense' && !t.creationDate.isBefore(start) && catIds.contains(t.category.value?.id))
        .fold(0.0, (s, t) => s + t.amount);
  }

  Future<void> seedIfEmpty(Currency currency, String lang, String country) async {
    final db = isar!;
    db.writeTxnSync(() {
      if (db.categorys.countSync() == 0) {
        for (int i = 0; i < seedCategories.length; i++) {
          final s = seedCategories[i];
          db.categorys.putSync(Category()..name = s.name..type = s.type..icon = s.icon..position = i..creationDate = DateTime.now());
        }
      }
      if (db.users.countSync() == 0) {
        db.users.putSync(User()..theme = 'system'..currency = currency..languageCode = lang..countryCode = country);
      }
    });
    await reload();
  }

  // ---- Data layer -------------------------------------------------------
  // Link direction (link ownership): Account.transactions and
  // Category.transactions are the FORWARD links; Transaction.account /
  // Transaction.category are backlinks. All writes must therefore add/remove
  // the transaction on the account/category side and save those links.
  // Budget.categories and Transfer.expense/income are forward links with no
  // backlink on the target side.

  // Synchronous writes (v1.0.12): the synchronous writes are used
  // writeTxnSync/putSync/deleteSync/loadSync throughout, so a tap's
  // write + in-memory update + notifyListeners all land in the same
  // frame instead of after async isolate round-trips. The methods
  // below keep their Future signatures (callers/tests unchanged) but
  // their bodies run to completion synchronously before returning.
  // Async remains only where it genuinely must: Isar.open, reload()
  // (startup/restore full re-read), backup/restore file copies,
  // SharedPreferences, file picker/share.

  /// Put [t] and (re)link it to [account]/[category], moving the link away
  /// from any previous account/category. Must be called inside a writeTxnSync.
  void _putTxLinked(Transaction t, Account? account, Category? category) {
    final db = isar!;
    Account? oldAccount;
    Category? oldCategory;
    if (t.id != Isar.autoIncrement) {
      t.account.loadSync();
      t.category.loadSync();
      oldAccount = t.account.value;
      oldCategory = t.category.value;
    }
    db.transactions.putSync(t);
    if (oldAccount != null && oldAccount.id != account?.id) {
      oldAccount.transactions.loadSync();
      oldAccount.transactions.remove(t);
      oldAccount.transactions.saveSync();
    }
    if (account != null) {
      account.transactions.add(t);
      account.transactions.saveSync();
    }
    if (oldCategory != null && oldCategory.id != category?.id) {
      oldCategory.transactions.loadSync();
      oldCategory.transactions.remove(t);
      oldCategory.transactions.saveSync();
    }
    if (category != null) {
      category.transactions.add(t);
      category.transactions.saveSync();
    }
  }

  /// Create or update a transaction, linking it from the account/category side.
  Future<void> saveTransaction(Transaction t, {Account? account, Category? category}) async {
    final db = isar!;
    db.writeTxnSync(() => _putTxLinked(t, account, category));
    // Incremental in-memory update (v1.0.11): no full DB reload.
    t.account.value = account;
    t.category.value = category;
    transactions.removeWhere((x) => x.id == t.id);
    transactions.add(t);
    transactions.sort((a, b) => b.creationDate.compareTo(a.creationDate));
    _recomputeBalances();
    notifyListeners();
  }

  /// Create a transfer: paired expense/income transactions linked to their
  /// accounts, plus the Transfer record linking the pair (forward links).
  Future<void> saveTransfer({
    required Transaction expense,
    required Transaction income,
    required Account from,
    required Account to,
    required Transfer transfer,
  }) async {
    final db = isar!;
    db.writeTxnSync(() {
      _putTxLinked(expense, from, null);
      _putTxLinked(income, to, null);
      transfer.expense.value = expense;
      transfer.income.value = income;
      db.transfers.putSync(transfer);
      transfer.expense.saveSync();
      transfer.income.saveSync();
    });
    expense.account.value = from;
    income.account.value = to;
    transactions
      ..removeWhere((x) => x.id == expense.id || x.id == income.id)
      ..addAll([expense, income])
      ..sort((a, b) => b.creationDate.compareTo(a.creationDate));
    transfers.removeWhere((x) => x.id == transfer.id);
    transfers.add(transfer);
    _recomputeBalances();
    notifyListeners();
  }

  /// Unlink [t] from its account/category. Inside a writeTxnSync.
  void _unlinkTx(Transaction t) {
    t.account.loadSync();
    t.category.loadSync();
    final a = t.account.value;
    if (a != null) {
      a.transactions.loadSync();
      a.transactions.remove(t);
      a.transactions.saveSync();
    }
    final c = t.category.value;
    if (c != null) {
      c.transactions.loadSync();
      c.transactions.remove(t);
      c.transactions.saveSync();
    }
  }


  /// Resolve the transfer pair for [t], if it really is a transfer leg.
  /// Authoritative source is the Transfer collection ONLY.
  /// CRITICAL (Dec 14 data-loss bug): in real original-app data every
  /// normal transaction carries batchId == '' (empty string, verified on
  /// the 496-transaction merged backup: 1 distinct batchId, the empty
  /// string, shared by all). The previous ">=2 share a batchId = pair"
  /// fallback therefore matched ALL transactions and deleting one wiped
  /// everything. Never infer a pair from a shared batchId again: empty
  /// batchId is a normal transaction, and a pair exists only when a
  /// Transfer record links this transaction. Pair size is hard-capped
  /// at the record's two legs.
  /// Must be called inside a writeTxnSync.
  ({List<Transaction> pair, List<Transfer> records}) _transferPair(
      Transaction t) {
    final db = isar!;
    final batch = t.batchId;
    if (batch == null || batch.isEmpty) {
      return (pair: [t], records: <Transfer>[]);
    }
    final records =
        db.transfers.where().filter().batchIdEqualTo(batch).findAllSync();
    if (records.isEmpty) return (pair: [t], records: <Transfer>[]);
    final legs = <int, Transaction>{t.id: t};
    for (final tr in records) {
      tr.expense.loadSync();
      tr.income.loadSync();
      if (tr.expense.value != null) legs[tr.expense.value!.id] = tr.expense.value!;
      if (tr.income.value != null) legs[tr.income.value!.id] = tr.income.value!;
    }
    // Only treat as a pair if this transaction is actually a linked leg.
    if (legs.length < 2) return (pair: [t], records: <Transfer>[]);
    return (pair: legs.values.take(2).toList(), records: records);
  }

  /// Delete a transaction; transfer legs are deleted as a pair together
  /// with their Transfer record.
  Future<void> deleteTransaction(Transaction t) async {
    final db = isar!;
    final (:pair, :records) = db.writeTxnSync(() {
      final result = _transferPair(t);
      for (final p in result.pair) {
        _unlinkTx(p);
        db.transactions.deleteSync(p.id);
      }
      for (final tr in result.records) { db.transfers.deleteSync(tr.id); }
      return result;
    });
    final pairIds = pair.map((e) => e.id).toSet();
    transactions.removeWhere((x) => pairIds.contains(x.id));
    final recIds = records.map((e) => e.id).toSet();
    transfers.removeWhere((x) => recIds.contains(x.id));
    _recomputeBalances();
    notifyListeners();
  }

  /// Create or update an account (sync write + incremental list update,
  /// no reload). Caller sets position/creationDate for a new account.
  Future<void> saveAccount(Account a) async {
    final db = isar!;
    db.writeTxnSync(() => db.accounts.putSync(a));
    accounts.removeWhere((x) => x.id == a.id);
    accounts.add(a);
    accounts.sort((x, y) => x.position != y.position
        ? x.position.compareTo(y.position) : x.id.compareTo(y.id));
    _recomputeBalances();
    notifyListeners();
  }

  /// Create or update a category (sync write + incremental list update,
  /// no reload). Caller sets position/creationDate for a new category.
  Future<void> saveCategory(Category c) async {
    final db = isar!;
    db.writeTxnSync(() => db.categorys.putSync(c));
    categories.removeWhere((x) => x.id == c.id);
    categories.add(c);
    categories.sort((x, y) => x.position != y.position
        ? x.position.compareTo(y.position) : x.id.compareTo(y.id));
    notifyListeners();
  }

  /// Persist the user record (theme/currency/lastBackup) synchronously.
  Future<void> saveUser(User u) async {
    final db = isar!;
    db.writeTxnSync(() => db.users.putSync(u));
    user = u;
    notifyListeners();
  }

  /// Delete an account and its transactions (transfer pairs and their
  /// Transfer records included, so no orphan leg is left behind).
  Future<void> deleteAccount(Account account) async {
    final db = isar!;
    final (:deletedTxIds, :deletedRecordIds) = db.writeTxnSync(() {
      account.transactions.loadSync();
      final mine = account.transactions.toList();
      final done = <int>{};
      final recordIds = <int>{};
      for (final t in mine) {
        if (done.contains(t.id)) continue;
        final (:pair, :records) = _transferPair(t);
        for (final p in pair) {
          done.add(p.id);
          _unlinkTx(p);
          db.transactions.deleteSync(p.id);
        }
        for (final tr in records) {
          recordIds.add(tr.id);
          db.transfers.deleteSync(tr.id);
        }
      }
      db.accounts.deleteSync(account.id);
      return (deletedTxIds: done, deletedRecordIds: recordIds);
    });
    // Incremental in-memory update (v1.0.12): no full DB reload.
    accounts.removeWhere((x) => x.id == account.id);
    transactions.removeWhere((x) => deletedTxIds.contains(x.id));
    transfers.removeWhere((x) => deletedRecordIds.contains(x.id));
    _recomputeBalances();
    notifyListeners();
    if (defaultAccountId == account.id) await setDefaultAccount(null);
  }

  /// Delete a category. Its transactions keep their data but lose the
  /// category link; budgets lose the category from their forward link.
  Future<void> deleteCategory(Category category) async {
    final db = isar!;
    db.writeTxnSync(() {
      category.transactions.loadSync();
      for (final t in category.transactions.toList()) {
        category.transactions.remove(t);
      }
      category.transactions.saveSync();
      for (final b in db.budgets.where().findAllSync()) {
        b.categories.loadSync();
        if (b.categories.any((c) => c.id == category.id)) {
          b.categories.remove(category);
          b.categories.saveSync();
        }
      }
      db.categorys.deleteSync(category.id);
    });
    // Incremental in-memory update (v1.0.12): no full DB reload.
    categories.removeWhere((x) => x.id == category.id);
    for (final t in transactions) {
      if (t.category.value?.id == category.id) t.category.value = null;
    }
    for (final b in budgets) { b.categories.remove(category); }
    notifyListeners();
  }

  /// Create or update a budget with exactly [cats] linked (forward link;
  /// deselected categories are explicitly unlinked).
  Future<void> saveBudget(Budget b, List<Category> cats) async {
    final db = isar!;
    db.writeTxnSync(() {
      db.budgets.putSync(b);
      b.categories.loadSync();
      final keep = cats.map((c) => c.id).toSet();
      for (final c in b.categories.toList()) {
        if (!keep.contains(c.id)) b.categories.remove(c);
      }
      b.categories.addAll(cats);
      b.categories.saveSync();
    });
    budgets.removeWhere((x) => x.id == b.id);
    budgets.add(b);
    notifyListeners();
  }

  /// Delete a budget (sync write + incremental list update, no reload).
  Future<void> deleteBudget(Budget b) async {
    final db = isar!;
    db.writeTxnSync(() => db.budgets.deleteSync(b.id));
    budgets.removeWhere((x) => x.id == b.id);
    notifyListeners();
  }

  // Reorder: persist positions transactionally (bug fix #3), sync (v1.0.12)
  Future<void> reorderAccounts(List<Account> ordered) async {
    final db = isar!;
    db.writeTxnSync(() {
      for (int i = 0; i < ordered.length; i++) {
        ordered[i].position = i;
        db.accounts.putSync(ordered[i]);
      }
    });
    accounts = List.of(ordered);
    notifyListeners();
  }
  Future<void> reorderCategories(List<Category> ordered) async {
    final db = isar!;
    db.writeTxnSync(() {
      for (int i = 0; i < ordered.length; i++) {
        ordered[i].position = i;
        db.categorys.putSync(ordered[i]);
      }
    });
    categories = List.of(ordered);
    notifyListeners();
  }

}
