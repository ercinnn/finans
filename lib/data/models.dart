/// Veri modelleri. SAF DART (Flutter import edilmez) — hesap motoru
/// (`lib/engine`) bunları doğrudan kullanır ve `dart test` ile test edilir.
///
/// Para alanları her zaman KURUŞ cinsinden `int`'tir (1 ₺ = 100).
/// Oranlar ondalık kesirdir: %4,25 => 0.0425.
library;

import '../engine/dates.dart';

enum Direction {
  income('in', 'Gelir'),
  expense('out', 'Gider');

  const Direction(this.db, this.label);
  final String db;
  final String label;

  static Direction fromDb(String v) => values.firstWhere((e) => e.db == v);
}

enum AccountKind {
  bank('bank', 'Banka'),
  cash('cash', 'Kasa');

  const AccountKind(this.db, this.label);
  final String db;
  final String label;

  static AccountKind fromDb(String v) => values.firstWhere((e) => e.db == v);
}

enum PayoutMode {
  lump('lump', 'Toplu (bloke sonunda)'),
  monthly('monthly', 'Taksit taksit (aylık)');

  const PayoutMode(this.db, this.label);
  final String db;
  final String label;

  static PayoutMode fromDb(String v) => values.firstWhere((e) => e.db == v);
}

int _int(Object? v) => v == null ? 0 : (v as num).toInt();
int? _intOrNull(Object? v) => v == null ? null : (v as num).toInt();
double _dbl(Object? v) => v == null ? 0 : (v as num).toDouble();
DateTime _date(Object? v) => parseYmd(v as String);
DateTime _ts(Object? v) => v == null ? DateTime.now().toUtc() : DateTime.parse(v as String).toUtc();

class AppSettings {
  const AppSettings({
    this.firmName = '',
    this.safetyBuffer = 0,
    this.interestTaxRate = 0,
    this.posPrudence = 0.1,
    this.reminderDaysBefore = 3,
    this.reminderHour = 9,
  });

  final String firmName;

  /// Kasada her zaman kalması istenen en düşük tutar (kuruş).
  final int safetyBuffer;

  /// Kart faizine eklenen vergi oranı (BSMV/KKDF vb. toplamı). Kullanıcı girer.
  final double interestTaxRate;

  /// Gelecek POS satış tahmininden düşülen ihtiyat payı (0.1 = %10).
  final double posPrudence;
  final int reminderDaysBefore;
  final int reminderHour;

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
    firmName: (j['firm_name'] as String?) ?? '',
    safetyBuffer: _int(j['safety_buffer']),
    interestTaxRate: _dbl(j['interest_tax_rate']),
    posPrudence: _dbl(j['pos_prudence']),
    reminderDaysBefore: _int(j['reminder_days_before']),
    reminderHour: _int(j['reminder_hour']),
  );

  Map<String, dynamic> toJson() => {
    'firm_name': firmName,
    'safety_buffer': safetyBuffer,
    'interest_tax_rate': interestTaxRate,
    'pos_prudence': posPrudence,
    'reminder_days_before': reminderDaysBefore,
    'reminder_hour': reminderHour,
  };

  AppSettings copyWith({
    String? firmName,
    int? safetyBuffer,
    double? interestTaxRate,
    double? posPrudence,
    int? reminderDaysBefore,
    int? reminderHour,
  }) => AppSettings(
    firmName: firmName ?? this.firmName,
    safetyBuffer: safetyBuffer ?? this.safetyBuffer,
    interestTaxRate: interestTaxRate ?? this.interestTaxRate,
    posPrudence: posPrudence ?? this.posPrudence,
    reminderDaysBefore: reminderDaysBefore ?? this.reminderDaysBefore,
    reminderHour: reminderHour ?? this.reminderHour,
  );
}

class Account {
  const Account({required this.id, required this.name, this.kind = AccountKind.bank, this.active = true});

  final String id;
  final String name;
  final AccountKind kind;
  final bool active;

  factory Account.fromJson(Map<String, dynamic> j) => Account(
    id: j['id'] as String,
    name: j['name'] as String,
    kind: AccountKind.fromDb(j['kind'] as String),
    active: j['active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'kind': kind.db, 'active': active};
}

/// Kullanıcının bankadan baktığı gerçek bakiye. Gün sonu bakiyesi kabul edilir:
/// o güne kadar olan her şey bu tutarın içindedir.
class BalanceSnapshot {
  const BalanceSnapshot({required this.id, required this.accountId, required this.date, required this.balance, required this.takenAt});

  final String id;
  final String accountId;
  final DateTime date;
  final int balance;
  final DateTime takenAt;

  factory BalanceSnapshot.fromJson(Map<String, dynamic> j) => BalanceSnapshot(
    id: j['id'] as String,
    accountId: j['account_id'] as String,
    date: _date(j['date']),
    balance: _int(j['balance']),
    takenAt: _ts(j['taken_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'account_id': accountId,
    'date': fmtYmd(date),
    'balance': balance,
    'taken_at': takenAt.toUtc().toIso8601String(),
  };
}

class Bank {
  const Bank({required this.id, required this.name, this.sharedLimit});

  final String id;
  final String name;

  /// Bankadaki ortak firma limiti. Kendi limiti olmayan kartlar bunu paylaşır.
  final int? sharedLimit;

  factory Bank.fromJson(Map<String, dynamic> j) =>
      Bank(id: j['id'] as String, name: j['name'] as String, sharedLimit: _intOrNull(j['shared_limit']));

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'shared_limit': sharedLimit};
}

class CreditCard {
  const CreditCard({
    required this.id,
    required this.bankId,
    required this.name,
    this.last4 = '',
    this.ownLimit,
    required this.statementDay,
    required this.dueDay,
    this.minPaymentRate = 0.2,
    this.monthlyInterestRate = 0,
    this.lateInterestRate = 0,
    this.expectedMonthlySpend = 0,
    this.payAccountId,
    this.active = true,
  });

  final String id;
  final String bankId;
  final String name;

  /// Yalnızca son 4 hane. Tam kart numarası asla saklanmaz.
  final String last4;

  /// Kartın kendi limiti; `null` ise bankanın ortak limitini kullanır.
  final int? ownLimit;

  /// Hesap kesim günü (1-31; kısa aylarda son güne kırpılır).
  final int statementDay;

  /// Son ödeme günü. Kesim gününden küçük/eşitse bir sonraki aya düşer.
  final int dueDay;
  final double minPaymentRate;

  /// Aylık akdi faiz (0.0425 = %4,25).
  final double monthlyInterestRate;
  final double lateInterestRate;

  /// Taksit ve kartla ödenen düzenli giderler DIŞINDA beklenen aylık harcama.
  final int expectedMonthlySpend;

  /// Kart borcunun ödendiği hesap (boşsa ilk hesap).
  final String? payAccountId;
  final bool active;

  String get label => last4.isEmpty ? name : '$name •$last4';

  factory CreditCard.fromJson(Map<String, dynamic> j) => CreditCard(
    id: j['id'] as String,
    bankId: j['bank_id'] as String,
    name: j['name'] as String,
    last4: (j['last4'] as String?) ?? '',
    ownLimit: _intOrNull(j['own_limit']),
    statementDay: _int(j['statement_day']),
    dueDay: _int(j['due_day']),
    minPaymentRate: _dbl(j['min_payment_rate']),
    monthlyInterestRate: _dbl(j['monthly_interest_rate']),
    lateInterestRate: _dbl(j['late_interest_rate']),
    expectedMonthlySpend: _int(j['expected_monthly_spend']),
    payAccountId: j['pay_account_id'] as String?,
    active: j['active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'bank_id': bankId,
    'name': name,
    'last4': last4.isEmpty ? null : last4,
    'own_limit': ownLimit,
    'statement_day': statementDay,
    'due_day': dueDay,
    'min_payment_rate': minPaymentRate,
    'monthly_interest_rate': monthlyInterestRate,
    'late_interest_rate': lateInterestRate,
    'expected_monthly_spend': expectedMonthlySpend,
    'pay_account_id': payAccountId,
    'active': active,
  };
}

class CardStatement {
  const CardStatement({
    required this.id,
    required this.cardId,
    required this.period,
    required this.statementDate,
    required this.dueDate,
    required this.totalAmount,
    required this.minAmount,
  });

  final String id;
  final String cardId;

  /// Kesim tarihinin düştüğü ay.
  final YearMonth period;
  final DateTime statementDate;
  final DateTime dueDate;
  final int totalAmount;
  final int minAmount;

  factory CardStatement.fromJson(Map<String, dynamic> j) => CardStatement(
    id: j['id'] as String,
    cardId: j['card_id'] as String,
    period: YearMonth.parse(j['period'] as String),
    statementDate: _date(j['statement_date']),
    dueDate: _date(j['due_date']),
    totalAmount: _int(j['total_amount']),
    minAmount: _int(j['min_amount']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'card_id': cardId,
    'period': period.toDb(),
    'statement_date': fmtYmd(statementDate),
    'due_date': fmtYmd(dueDate),
    'total_amount': totalAmount,
    'min_amount': minAmount,
  };
}

/// Kartın banka uygulamasında görünen anlık durumu. Alanlar isteğe bağlıdır;
/// kart başına günde bir kayıt tutulur.
class CardSnapshot {
  const CardSnapshot({
    required this.id,
    required this.cardId,
    required this.date,
    this.availableLimit,
    this.totalDebt,
    this.periodSpend,
    this.pendingAuth,
    this.pendingInstallments,
    required this.takenAt,
  });

  final String id;
  final String cardId;
  final DateTime date;

  /// Kullanılabilir limit (ortak limitli kartta bankanın ortak kalanı).
  final int? availableLimit;

  /// Toplam kalan borç: ekstre + dönem içi + gelecek taksitler.
  final int? totalDebt;

  /// Son kesimden bu yana yapılan, henüz ekstreye girmemiş işlemler.
  final int? periodSpend;

  /// Onayda bekleyen (provizyon) tutar.
  final int? pendingAuth;

  /// Gelecek ekstrelere yansıyacak tüm taksitlerin toplamı.
  final int? pendingInstallments;
  final DateTime takenAt;

  bool get hasSpending => periodSpend != null || pendingAuth != null;

  factory CardSnapshot.fromJson(Map<String, dynamic> j) => CardSnapshot(
    id: j['id'] as String,
    cardId: j['card_id'] as String,
    date: _date(j['date']),
    availableLimit: _intOrNull(j['available_limit']),
    totalDebt: _intOrNull(j['total_debt']),
    periodSpend: _intOrNull(j['period_spend']),
    pendingAuth: _intOrNull(j['pending_auth']),
    pendingInstallments: _intOrNull(j['pending_installments']),
    takenAt: _ts(j['taken_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'card_id': cardId,
    'date': fmtYmd(date),
    'available_limit': availableLimit,
    'total_debt': totalDebt,
    'period_spend': periodSpend,
    'pending_auth': pendingAuth,
    'pending_installments': pendingInstallments,
    'taken_at': takenAt.toUtc().toIso8601String(),
  };
}

/// Karttan yapılmış taksitli harcama. Aylık paylar hesaplanır, saklanmaz.
class CardInstallment {
  const CardInstallment({
    required this.id,
    required this.cardId,
    required this.description,
    required this.totalAmount,
    required this.count,
    required this.firstPeriod,
  });

  final String id;
  final String cardId;
  final String description;
  final int totalAmount;
  final int count;

  /// İlk taksitin yansıdığı ekstre dönemi.
  final YearMonth firstPeriod;

  YearMonth get lastPeriod => firstPeriod.plus(count - 1);

  factory CardInstallment.fromJson(Map<String, dynamic> j) => CardInstallment(
    id: j['id'] as String,
    cardId: j['card_id'] as String,
    description: j['description'] as String,
    totalAmount: _int(j['total_amount']),
    count: _int(j['installment_count']),
    firstPeriod: YearMonth.parse(j['first_period'] as String),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'card_id': cardId,
    'description': description,
    'total_amount': totalAmount,
    'installment_count': count,
    'first_period': firstPeriod.toDb(),
  };
}

class Loan {
  const Loan({
    required this.id,
    required this.name,
    this.bankName = '',
    required this.monthlyInstallment,
    required this.installmentCount,
    required this.firstDueDate,
    this.paidBeforeCount = 0,
    this.accountId,
    this.active = true,
  });

  final String id;
  final String name;
  final String bankName;
  final int monthlyInstallment;
  final int installmentCount;
  final DateTime firstDueDate;

  /// Programa girilmeden önce ödenmiş taksit sayısı (1..n arası ilk taksitler).
  final int paidBeforeCount;
  final String? accountId;
  final bool active;

  /// [no]. taksitin (1'den başlar) vade tarihi.
  DateTime dueDateOf(int no) => addMonthsClamped(firstDueDate, no - 1, day: firstDueDate.day);

  factory Loan.fromJson(Map<String, dynamic> j) => Loan(
    id: j['id'] as String,
    name: j['name'] as String,
    bankName: (j['bank_name'] as String?) ?? '',
    monthlyInstallment: _int(j['monthly_installment']),
    installmentCount: _int(j['installment_count']),
    firstDueDate: _date(j['first_due_date']),
    paidBeforeCount: _int(j['paid_before_count']),
    accountId: j['account_id'] as String?,
    active: j['active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'bank_name': bankName,
    'monthly_installment': monthlyInstallment,
    'installment_count': installmentCount,
    'first_due_date': fmtYmd(firstDueDate),
    'paid_before_count': paidBeforeCount,
    'account_id': accountId,
    'active': active,
  };
}

class Category {
  const Category({required this.id, required this.name, required this.direction});

  final String id;
  final String name;
  final Direction direction;

  factory Category.fromJson(Map<String, dynamic> j) =>
      Category(id: j['id'] as String, name: j['name'] as String, direction: Direction.fromDb(j['direction'] as String));

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'direction': direction.db};
}

/// Kira, maaş, SGK gibi tekrar eden kalem.
class RecurringItem {
  const RecurringItem({
    required this.id,
    required this.name,
    required this.direction,
    required this.amount,
    required this.dayOfMonth,
    this.everyMonths = 1,
    required this.startPeriod,
    this.endPeriod,
    this.categoryId,
    this.cardId,
    this.accountId,
    this.active = true,
  });

  final String id;
  final String name;
  final Direction direction;
  final int amount;
  final int dayOfMonth;

  /// 1 = her ay, 3 = üç ayda bir, 12 = yılda bir.
  final int everyMonths;
  final YearMonth startPeriod;
  final YearMonth? endPeriod;
  final String? categoryId;

  /// Doluysa gider bu karttan çekilir: kasadan değil kartın ekstresinden geçer.
  final String? cardId;
  final String? accountId;
  final bool active;

  /// [from]-[to] aralığındaki (dahil) gerçekleşme dönemleri ve tarihleri.
  Iterable<(YearMonth, DateTime)> occurrences(DateTime from, DateTime to) sync* {
    if (!active || everyMonths < 1) return;
    var p = startPeriod;
    final lastAllowed = YearMonth.of(to);
    while (p <= lastAllowed) {
      if (endPeriod != null && p > endPeriod!) return;
      final d = p.day(dayOfMonth);
      if (!d.isBefore(from) && !d.isAfter(to)) yield (p, d);
      p = p.plus(everyMonths);
    }
  }

  factory RecurringItem.fromJson(Map<String, dynamic> j) => RecurringItem(
    id: j['id'] as String,
    name: j['name'] as String,
    direction: Direction.fromDb(j['direction'] as String),
    amount: _int(j['amount']),
    dayOfMonth: _int(j['day_of_month']),
    everyMonths: _int(j['every_months']),
    startPeriod: YearMonth.parse(j['start_period'] as String),
    endPeriod: j['end_period'] == null ? null : YearMonth.parse(j['end_period'] as String),
    categoryId: j['category_id'] as String?,
    cardId: j['card_id'] as String?,
    accountId: j['account_id'] as String?,
    active: j['active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'direction': direction.db,
    'amount': amount,
    'day_of_month': dayOfMonth,
    'every_months': everyMonths,
    'start_period': startPeriod.toDb(),
    'end_period': endPeriod?.toDb(),
    'category_id': categoryId,
    'card_id': cardId,
    'account_id': accountId,
    'active': active,
  };
}

/// Tek seferlik, ileri tarihli beklenen giriş/çıkış.
class PlannedItem {
  const PlannedItem({
    required this.id,
    required this.name,
    required this.direction,
    required this.amount,
    required this.date,
    this.categoryId,
    this.accountId,
  });

  final String id;
  final String name;
  final Direction direction;
  final int amount;
  final DateTime date;
  final String? categoryId;
  final String? accountId;

  factory PlannedItem.fromJson(Map<String, dynamic> j) => PlannedItem(
    id: j['id'] as String,
    name: j['name'] as String,
    direction: Direction.fromDb(j['direction'] as String),
    amount: _int(j['amount']),
    date: _date(j['date']),
    categoryId: j['category_id'] as String?,
    accountId: j['account_id'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'direction': direction.db,
    'amount': amount,
    'date': fmtYmd(date),
    'category_id': categoryId,
    'account_id': accountId,
  };
}

class PosTerminal {
  const PosTerminal({required this.id, required this.name, this.bankName = '', required this.accountId, this.active = true});

  final String id;
  final String name;
  final String bankName;

  /// Tahsilatın geçtiği hesap.
  final String accountId;
  final bool active;

  factory PosTerminal.fromJson(Map<String, dynamic> j) => PosTerminal(
    id: j['id'] as String,
    name: j['name'] as String,
    bankName: (j['bank_name'] as String?) ?? '',
    accountId: j['account_id'] as String,
    active: j['active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'bank_name': bankName, 'account_id': accountId, 'active': active};
}

/// Bir POS'taki satış türü: tek çekim, 3 taksit vb.
class PosPlan {
  const PosPlan({
    required this.id,
    required this.terminalId,
    required this.name,
    this.installments = 1,
    required this.commissionRate,
    required this.blockDays,
    this.payoutMode = PayoutMode.lump,
  });

  final String id;
  final String terminalId;
  final String name;
  final int installments;
  final double commissionRate;

  /// Satıştan sonra paranın hesaba geçmesi için geçen takvim günü.
  final int blockDays;
  final PayoutMode payoutMode;

  factory PosPlan.fromJson(Map<String, dynamic> j) => PosPlan(
    id: j['id'] as String,
    terminalId: j['terminal_id'] as String,
    name: j['name'] as String,
    installments: _int(j['installments']),
    commissionRate: _dbl(j['commission_rate']),
    blockDays: _int(j['block_days']),
    payoutMode: PayoutMode.fromDb(j['payout_mode'] as String),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'terminal_id': terminalId,
    'name': name,
    'installments': installments,
    'commission_rate': commissionRate,
    'block_days': blockDays,
    'payout_mode': payoutMode.db,
  };
}

/// Gün sonu POS satışı. Komisyon/bloke/taksit, satış günündeki plan
/// değerlerinin kopyasıdır; plan sonradan değişse de geçmiş satış değişmez.
class PosSale {
  const PosSale({
    required this.id,
    required this.planId,
    required this.saleDate,
    required this.grossAmount,
    required this.commissionRate,
    required this.blockDays,
    required this.installments,
    required this.payoutMode,
  });

  final String id;
  final String planId;
  final DateTime saleDate;
  final int grossAmount;
  final double commissionRate;
  final int blockDays;
  final int installments;
  final PayoutMode payoutMode;

  factory PosSale.fromJson(Map<String, dynamic> j) => PosSale(
    id: j['id'] as String,
    planId: j['plan_id'] as String,
    saleDate: _date(j['sale_date']),
    grossAmount: _int(j['gross_amount']),
    commissionRate: _dbl(j['commission_rate']),
    blockDays: _int(j['block_days']),
    installments: _int(j['installments']),
    payoutMode: PayoutMode.fromDb(j['payout_mode'] as String),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'plan_id': planId,
    'sale_date': fmtYmd(saleDate),
    'gross_amount': grossAmount,
    'commission_rate': commissionRate,
    'block_days': blockDays,
    'installments': installments,
    'payout_mode': payoutMode.db,
  };
}

/// Bir ay için elle girilen toplam brüt POS satış tahmini.
class PosTarget {
  const PosTarget({required this.id, required this.period, required this.grossAmount});

  final String id;
  final YearMonth period;
  final int grossAmount;

  factory PosTarget.fromJson(Map<String, dynamic> j) =>
      PosTarget(id: j['id'] as String, period: YearMonth.parse(j['period'] as String), grossAmount: _int(j['gross_amount']));

  Map<String, dynamic> toJson() => {'id': id, 'period': period.toDb(), 'gross_amount': grossAmount};
}

/// Gerçekleşmiş nakit hareketi. En çok bir kaynağa bağlıdır.
class Txn {
  const Txn({
    required this.id,
    required this.date,
    required this.accountId,
    required this.direction,
    required this.amount,
    this.categoryId,
    this.note = '',
    this.statementId,
    this.loanId,
    this.loanInstallmentNo,
    this.recurringId,
    this.recurringPeriod,
    this.plannedId,
    this.skipped = false,
    required this.createdAt,
  });

  final String id;
  final DateTime date;
  final String accountId;
  final Direction direction;
  final int amount;
  final String? categoryId;
  final String note;
  final String? statementId;
  final String? loanId;
  final int? loanInstallmentNo;
  final String? recurringId;
  final YearMonth? recurringPeriod;
  final String? plannedId;

  /// "Bu dönem olmayacak" işareti: kaynağı kapatır, nakde etkisi yoktur.
  final bool skipped;
  final DateTime createdAt;

  /// Kasaya işaretli etkisi (+ giriş, - çıkış).
  int get signed => skipped ? 0 : (direction == Direction.income ? amount : -amount);

  factory Txn.fromJson(Map<String, dynamic> j) => Txn(
    id: j['id'] as String,
    date: _date(j['date']),
    accountId: j['account_id'] as String,
    direction: Direction.fromDb(j['direction'] as String),
    amount: _int(j['amount']),
    categoryId: j['category_id'] as String?,
    note: (j['note'] as String?) ?? '',
    statementId: j['statement_id'] as String?,
    loanId: j['loan_id'] as String?,
    loanInstallmentNo: _intOrNull(j['loan_installment_no']),
    recurringId: j['recurring_id'] as String?,
    recurringPeriod: j['recurring_period'] == null ? null : YearMonth.parse(j['recurring_period'] as String),
    plannedId: j['planned_id'] as String?,
    skipped: j['skipped'] as bool? ?? false,
    createdAt: _ts(j['created_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': fmtYmd(date),
    'account_id': accountId,
    'direction': direction.db,
    'amount': amount,
    'category_id': categoryId,
    'note': note,
    'statement_id': statementId,
    'loan_id': loanId,
    'loan_installment_no': loanInstallmentNo,
    'recurring_id': recurringId,
    'recurring_period': recurringPeriod?.toDb(),
    'planned_id': plannedId,
    'skipped': skipped,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

/// Tüm verinin tek seferde yüklenmiş hali. Veri küçük (birkaç bin satır),
/// hesaplar her değişiklikte baştan yapılır.
class FinanceData {
  const FinanceData({
    this.settings = const AppSettings(),
    this.accounts = const [],
    this.snapshots = const [],
    this.banks = const [],
    this.cards = const [],
    this.statements = const [],
    this.cardSnapshots = const [],
    this.installments = const [],
    this.loans = const [],
    this.categories = const [],
    this.recurring = const [],
    this.planned = const [],
    this.terminals = const [],
    this.posPlans = const [],
    this.posSales = const [],
    this.posTargets = const [],
    this.transactions = const [],
  });

  final AppSettings settings;
  final List<Account> accounts;
  final List<BalanceSnapshot> snapshots;
  final List<Bank> banks;
  final List<CreditCard> cards;
  final List<CardStatement> statements;
  final List<CardSnapshot> cardSnapshots;
  final List<CardInstallment> installments;
  final List<Loan> loans;
  final List<Category> categories;
  final List<RecurringItem> recurring;
  final List<PlannedItem> planned;
  final List<PosTerminal> terminals;
  final List<PosPlan> posPlans;
  final List<PosSale> posSales;
  final List<PosTarget> posTargets;
  final List<Txn> transactions;

  String? get defaultAccountId {
    for (final a in accounts) {
      if (a.active) return a.id;
    }
    return accounts.isEmpty ? null : accounts.first.id;
  }

  CreditCard? card(String id) => _find(cards, (c) => c.id == id);
  Bank? bank(String id) => _find(banks, (b) => b.id == id);
  Account? account(String id) => _find(accounts, (a) => a.id == id);
  Category? category(String? id) => id == null ? null : _find(categories, (c) => c.id == id);
  PosPlan? posPlan(String id) => _find(posPlans, (p) => p.id == id);
  PosTerminal? terminal(String id) => _find(terminals, (t) => t.id == id);
  Loan? loan(String id) => _find(loans, (l) => l.id == id);
  RecurringItem? recurringItem(String id) => _find(recurring, (r) => r.id == id);
  PlannedItem? plannedItem(String id) => _find(planned, (p) => p.id == id);
  CardStatement? statement(String id) => _find(statements, (s) => s.id == id);

  static T? _find<T>(List<T> list, bool Function(T) test) {
    for (final e in list) {
      if (test(e)) return e;
    }
    return null;
  }
}
