import 'package:isar_community/isar.dart';
part 'models.g.dart';

@collection
class Account {
  Id id = Isar.autoIncrement;
  String name = '';
  String type = 'Cash';
  int position = 0;
  double initialBalance = 0;
  bool ignoreBalance = false;
  String icon = 'wallet';
  DateTime creationDate = DateTime.now();
  // Forward link: Account owns the link table (link ownership).
  final transactions = IsarLinks<Transaction>();
}

@collection
class Category {
  Id id = Isar.autoIncrement;
  String name = '';
  String type = 'expense';
  String icon = 'other';
  int position = 0;
  DateTime creationDate = DateTime.now();
  // Forward link: Category owns the link table (link ownership).
  final transactions = IsarLinks<Transaction>();
}

@collection
class Transaction {
  Id id = Isar.autoIncrement;
  String description = '';
  double amount = 0;
  String type = 'expense';
  DateTime creationDate = DateTime.now();
  String? batchId;
  // Backlinks: resolved from Account.transactions / Category.transactions.
  @Backlink(to: 'transactions')
  final account = IsarLink<Account>();
  @Backlink(to: 'transactions')
  final category = IsarLink<Category>();
}

@collection
class Transfer {
  Id id = Isar.autoIncrement;
  String batchId = '';
  final expense = IsarLink<Transaction>();
  final income = IsarLink<Transaction>();
}

@collection
class Budget {
  Id id = Isar.autoIncrement;
  String name = '';
  double limit = 0;
  String period = 'Monthly';
  DateTime creationDate = DateTime.now();
  final categories = IsarLinks<Category>();
}

@embedded
class Currency {
  String code = 'USD';
  String name = 'US Dollar';
  String symbol = r'$';
  String? flag;
  int number = 840;
  int decimalDigits = 2;
  String namePlural = 'US dollars';
  String thousandsSeparator = ',';
  String decimalSeparator = '.';
  bool symbolOnLeft = true;
  bool spaceBetweenAmountAndSymbol = false;
  bool isFlagImage = false;
}

@collection
class User {
  Id id = Isar.autoIncrement;
  String theme = 'system';
  Currency? currency;
  DateTime? lastBackup;
  String languageCode = 'en';
  String countryCode = 'US';
}
