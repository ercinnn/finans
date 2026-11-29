import 'models.dart';

/// Veritabanı tablo adları (supabase/migrations/0001_init.sql ile aynı).
abstract final class Tables {
  static const settings = 'settings';
  static const accounts = 'accounts';
  static const snapshots = 'balance_snapshots';
  static const banks = 'banks';
  static const cards = 'cards';
  static const statements = 'card_statements';
  static const cardSnapshots = 'card_snapshots';
  static const installments = 'card_installments';
  static const loans = 'loans';
  static const categories = 'categories';
  static const recurring = 'recurring_items';
  static const planned = 'planned_items';
  static const terminals = 'pos_terminals';
  static const posPlans = 'pos_plans';
  static const posSales = 'pos_sales';
  static const posTargets = 'pos_targets';
  static const transactions = 'transactions';

  /// Yükleme sırası (yabancı anahtar bağımlılığına göre).
  static const all = [
    accounts,
    snapshots,
    banks,
    cards,
    statements,
    cardSnapshots,
    installments,
    loans,
    categories,
    recurring,
    planned,
    terminals,
    posPlans,
    posSales,
    posTargets,
    transactions,
  ];
}

FinanceData financeDataFromRows(Map<String, dynamic>? settings, Map<String, List<Map<String, dynamic>>> rows) {
  List<T> parse<T>(String table, T Function(Map<String, dynamic>) f) => [for (final r in rows[table] ?? const []) f(r)];
  return FinanceData(
    settings: settings == null ? const AppSettings() : AppSettings.fromJson(settings),
    accounts: parse(Tables.accounts, Account.fromJson),
    snapshots: parse(Tables.snapshots, BalanceSnapshot.fromJson),
    banks: parse(Tables.banks, Bank.fromJson),
    cards: parse(Tables.cards, CreditCard.fromJson),
    statements: parse(Tables.statements, CardStatement.fromJson),
    cardSnapshots: parse(Tables.cardSnapshots, CardSnapshot.fromJson),
    installments: parse(Tables.installments, CardInstallment.fromJson),
    loans: parse(Tables.loans, Loan.fromJson),
    categories: parse(Tables.categories, Category.fromJson),
    recurring: parse(Tables.recurring, RecurringItem.fromJson),
    planned: parse(Tables.planned, PlannedItem.fromJson),
    terminals: parse(Tables.terminals, PosTerminal.fromJson),
    posPlans: parse(Tables.posPlans, PosPlan.fromJson),
    posSales: parse(Tables.posSales, PosSale.fromJson),
    posTargets: parse(Tables.posTargets, PosTarget.fromJson),
    transactions: parse(Tables.transactions, Txn.fromJson),
  );
}

/// Kalıcılık katmanı. Satırlar modellerin `toJson()` haliyle yazılır.
abstract class FinanceRepository {
  bool get isDemo;

  Future<FinanceData> loadAll();

  Future<void> saveSettings(AppSettings settings);

  /// `id` alanına göre ekle/güncelle.
  Future<void> upsert(String table, List<Map<String, dynamic>> rows);

  Future<void> delete(String table, String id);
}
