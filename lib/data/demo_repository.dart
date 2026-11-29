import 'dart:math';

import 'package:uuid/uuid.dart';

import '../engine/card_engine.dart';
import '../engine/dates.dart';
import 'models.dart';
import 'repository.dart';

/// Bellekte çalışan, örnek veriyle dolu depo. Sayfa yenilenince sıfırlanır.
/// Satırlar JSON olarak tutulur; böylece Supabase ile aynı dönüşümden geçer.
class DemoFinanceRepository implements FinanceRepository {
  DemoFinanceRepository({DateTime? today}) {
    _seed(today ?? todayDate());
  }

  final Map<String, Map<String, Map<String, dynamic>>> _rows = {for (final t in Tables.all) t: {}};
  Map<String, dynamic>? _settings;

  @override
  bool get isDemo => true;

  @override
  Future<FinanceData> loadAll() async => financeDataFromRows(_settings, {for (final e in _rows.entries) e.key: e.value.values.toList()});

  @override
  Future<void> saveSettings(AppSettings settings) async => _settings = settings.toJson();

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {
    for (final r in rows) {
      _rows[table]![r['id'] as String] = Map.of(r);
    }
  }

  @override
  Future<void> delete(String table, String id) async {
    _rows[table]!.remove(id);
  }

  void _seed(DateTime today) {
    const uuid = Uuid();
    String id() => uuid.v4();
    final rnd = Random(42);
    final thisMonth = YearMonth.of(today);
    final now = DateTime.now().toUtc();
    void put(String table, Map<String, dynamic> row) => _rows[table]![row['id'] as String] = row;
    int tl(num v) => (v * 100).round();

    _settings = const AppSettings(
      firmName: 'Demo Ticaret Ltd. Şti.',
      safetyBuffer: 5000000,
      interestTaxRate: 0.15,
      posPrudence: 0.1,
    ).toJson();

    final mainAcc = Account(id: id(), name: 'Ana ticari hesap');
    final posAcc = Account(id: id(), name: 'POS hesabı');
    for (final a in [mainAcc, posAcc]) {
      put(Tables.accounts, a.toJson());
    }
    final yesterday = addDays(today, -1);
    put(Tables.snapshots, BalanceSnapshot(id: id(), accountId: mainAcc.id, date: yesterday, balance: tl(640000), takenAt: now).toJson());
    put(Tables.snapshots, BalanceSnapshot(id: id(), accountId: posAcc.id, date: yesterday, balance: tl(185000), takenAt: now).toJson());

    final cats = <String, Category>{};
    for (final (name, dir) in [
      ('Kira', Direction.expense),
      ('Maaş', Direction.expense),
      ('SGK', Direction.expense),
      ('Vergi', Direction.expense),
      ('Elektrik / Su / Doğalgaz', Direction.expense),
      ('Tedarikçi', Direction.expense),
      ('Muhasebe', Direction.expense),
      ('Yazılım / Abonelik', Direction.expense),
      ('Diğer gider', Direction.expense),
      ('Havale / EFT tahsilat', Direction.income),
      ('Diğer gelir', Direction.income),
    ]) {
      cats[name] = Category(id: id(), name: name, direction: dir);
      put(Tables.categories, cats[name]!.toJson());
    }

    // 6 banka, 18 kart. İlk üç bankada kartlar ortak limiti paylaşır.
    final banks = [
      Bank(id: id(), name: 'A Bankası', sharedLimit: tl(900000)),
      Bank(id: id(), name: 'B Bankası', sharedLimit: tl(600000)),
      Bank(id: id(), name: 'C Bankası', sharedLimit: tl(450000)),
      Bank(id: id(), name: 'D Bankası'),
      Bank(id: id(), name: 'E Bankası'),
      Bank(id: id(), name: 'F Bankası'),
    ];
    for (final b in banks) {
      put(Tables.banks, b.toJson());
    }
    const holders = ['Merkez', 'Satın alma', 'Lojistik', 'Yönetim', 'Şube', 'Pazarlama'];
    final cards = <CreditCard>[];
    for (var i = 0; i < 18; i++) {
      final bank = banks[i % 6];
      final stmtDay = [2, 5, 8, 11, 14, 17, 20, 23, 26][i % 9];
      final dueDay = (stmtDay + 10 - 1) % 30 + 1;
      final c = CreditCard(
        id: id(),
        bankId: bank.id,
        name: '${bank.name.split(' ').first} ${holders[i ~/ 3]}',
        last4: (1000 + rnd.nextInt(9000)).toString(),
        ownLimit: bank.sharedLimit == null ? tl(150000 + 25000 * (i % 4)) : null,
        statementDay: stmtDay,
        dueDay: dueDay,
        minPaymentRate: i % 4 == 0 ? 0.4 : 0.2,
        monthlyInterestRate: [0.0325, 0.035, 0.0375, 0.04, 0.0425][i % 5],
        lateInterestRate: [0.0355, 0.038, 0.0405, 0.043, 0.0455][i % 5],
        expectedMonthlySpend: tl(15000 + rnd.nextInt(30) * 1000),
        payAccountId: mainAcc.id,
      );
      cards.add(c);
      put(Tables.cards, c.toJson());
    }

    // Taksitli harcamalar
    for (final (ci, desc, total, n, back) in [
      (0, 'Bilgisayar alımı', 96000, 12, 4),
      (3, 'Ofis mobilyası', 42000, 6, 2),
      (7, 'Klima', 54000, 9, 1),
      (12, 'Sunucu', 120000, 12, 6),
    ]) {
      put(
        Tables.installments,
        CardInstallment(
          id: id(),
          cardId: cards[ci].id,
          description: desc,
          totalAmount: tl(total),
          count: n,
          firstPeriod: thisMonth.plus(-back),
        ).toJson(),
      );
    }

    // Ekstreler: son ödemesi geçmiş dönem tam ödenmiş, güncel dönem girilmiş.
    for (final c in cards) {
      for (var back = 3; back >= 0; back--) {
        final p = thisMonth.plus(-back);
        final stmtDate = statementDateOf(c, p);
        if (stmtDate.isAfter(yesterday)) continue;
        final due = dueDateOf(c, p);
        final total = tl(30000 + rnd.nextInt(60) * 1000 + rnd.nextInt(100));
        final s = CardStatement(
          id: id(),
          cardId: c.id,
          period: p,
          statementDate: stmtDate,
          dueDate: due,
          totalAmount: total,
          minAmount: (total * c.minPaymentRate).round(),
        );
        put(Tables.statements, s.toJson());
        if (due.isBefore(today)) {
          put(
            Tables.transactions,
            Txn(
              id: id(),
              date: addDays(due, -1),
              accountId: mainAcc.id,
              direction: Direction.expense,
              amount: total,
              statementId: s.id,
              note: 'Kart ödemesi',
              createdAt: now,
            ).toJson(),
          );
        }
      }
    }

    // Bankadan girilmiş kart durumları (rastgele sayı çekilmez; sonraki örnek veri değişmesin).
    for (final (ci, available, debt, spend, auth, inst) in [
      (0, 610000, 290000, 41500, 2300, 64000),
      (3, 96000, 79000, 18250, 0, 14000),
      (7, 455000, 145000, 27800, 950, 36000),
    ]) {
      put(
        Tables.cardSnapshots,
        CardSnapshot(
          id: id(),
          cardId: cards[ci].id,
          date: today,
          availableLimit: tl(available),
          totalDebt: tl(debt),
          periodSpend: tl(spend),
          pendingAuth: tl(auth),
          pendingInstallments: tl(inst),
          takenAt: now,
        ).toJson(),
      );
    }

    // Kredi: 24 taksit, 7'si programdan önce ödenmiş.
    final loan = Loan(
      id: id(),
      name: 'İşletme kredisi',
      bankName: 'A Bankası',
      monthlyInstallment: tl(85000),
      installmentCount: 24,
      firstDueDate: thisMonth.plus(-8).day(12),
      paidBeforeCount: 7,
      accountId: mainAcc.id,
    );
    put(Tables.loans, loan.toJson());
    for (var no = 8; no <= loan.installmentCount && loan.dueDateOf(no).isBefore(today); no++) {
      put(
        Tables.transactions,
        Txn(
          id: id(),
          date: loan.dueDateOf(no),
          accountId: mainAcc.id,
          direction: Direction.expense,
          amount: loan.monthlyInstallment,
          loanId: loan.id,
          loanInstallmentNo: no,
          createdAt: now,
        ).toJson(),
      );
    }

    // Düzenli kalemler
    final recurring = [
      RecurringItem(
        id: id(),
        name: 'Dükkan kirası',
        direction: Direction.expense,
        amount: tl(65000),
        dayOfMonth: 1,
        startPeriod: thisMonth.plus(-1),
        categoryId: cats['Kira']!.id,
      ),
      RecurringItem(
        id: id(),
        name: 'Maaşlar',
        direction: Direction.expense,
        amount: tl(240000),
        dayOfMonth: 28,
        startPeriod: thisMonth.plus(-1),
        categoryId: cats['Maaş']!.id,
      ),
      RecurringItem(
        id: id(),
        name: 'SGK primi',
        direction: Direction.expense,
        amount: tl(72000),
        dayOfMonth: 26,
        startPeriod: thisMonth.plus(-1),
        categoryId: cats['SGK']!.id,
      ),
      RecurringItem(
        id: id(),
        name: 'Muhasebe ücreti',
        direction: Direction.expense,
        amount: tl(8500),
        dayOfMonth: 10,
        startPeriod: thisMonth.plus(-1),
        categoryId: cats['Muhasebe']!.id,
      ),
      RecurringItem(
        id: id(),
        name: 'Elektrik',
        direction: Direction.expense,
        amount: tl(14000),
        dayOfMonth: 20,
        startPeriod: thisMonth.plus(-3),
        categoryId: cats['Elektrik / Su / Doğalgaz']!.id,
        cardId: cards[1].id,
      ),
      RecurringItem(
        id: id(),
        name: 'Muhasebe yazılımı',
        direction: Direction.expense,
        amount: tl(1900),
        dayOfMonth: 3,
        startPeriod: thisMonth.plus(-3),
        categoryId: cats['Yazılım / Abonelik']!.id,
        cardId: cards[2].id,
      ),
      RecurringItem(
        id: id(),
        name: 'Depo kira geliri',
        direction: Direction.income,
        amount: tl(30000),
        dayOfMonth: 5,
        startPeriod: thisMonth.plus(-1),
        categoryId: cats['Diğer gelir']!.id,
      ),
    ];
    for (final r in recurring) {
      put(Tables.recurring, r.toJson());
      for (final (period, date) in r.occurrences(thisMonth.plus(-1).first, yesterday)) {
        if (r.cardId != null) continue;
        put(
          Tables.transactions,
          Txn(
            id: id(),
            date: date,
            accountId: mainAcc.id,
            direction: r.direction,
            amount: r.amount,
            categoryId: r.categoryId,
            recurringId: r.id,
            recurringPeriod: period,
            createdAt: now,
          ).toJson(),
        );
      }
    }

    // Planlı kalemler
    for (final p in [
      PlannedItem(
        id: id(),
        name: 'KDV ödemesi',
        direction: Direction.expense,
        amount: tl(96000),
        date: thisMonth.plus(1).day(26),
        categoryId: cats['Vergi']!.id,
      ),
      PlannedItem(
        id: id(),
        name: 'Tedarikçi ödemesi (mal alımı)',
        direction: Direction.expense,
        amount: tl(180000),
        date: addDays(today, 18),
        categoryId: cats['Tedarikçi']!.id,
      ),
      PlannedItem(
        id: id(),
        name: 'Toptan müşteri havalesi',
        direction: Direction.income,
        amount: tl(75000),
        date: addDays(today, 9),
        categoryId: cats['Havale / EFT tahsilat']!.id,
      ),
    ]) {
      put(Tables.planned, p.toJson());
    }

    // POS: 2 cihaz, 4 satış türü, son 90 günün gün sonu satışları.
    final t1 = PosTerminal(id: id(), name: 'Mağaza POS', bankName: 'A Bankası', accountId: posAcc.id);
    final t2 = PosTerminal(id: id(), name: 'Sanal POS', bankName: 'B Bankası', accountId: posAcc.id);
    put(Tables.terminals, t1.toJson());
    put(Tables.terminals, t2.toJson());
    final plans = [
      (PosPlan(id: id(), terminalId: t1.id, name: 'Tek çekim', commissionRate: 0.0249, blockDays: 1), 0.55),
      (PosPlan(id: id(), terminalId: t1.id, name: '3 taksit', installments: 3, commissionRate: 0.0599, blockDays: 30), 0.15),
      (
        PosPlan(
          id: id(),
          terminalId: t1.id,
          name: '6 taksit (aylık)',
          installments: 6,
          commissionRate: 0.045,
          blockDays: 30,
          payoutMode: PayoutMode.monthly,
        ),
        0.1,
      ),
      (PosPlan(id: id(), terminalId: t2.id, name: 'Tek çekim', commissionRate: 0.0279, blockDays: 7), 0.2),
    ];
    for (final (p, _) in plans) {
      put(Tables.posPlans, p.toJson());
    }
    for (var back = 90; back >= 1; back--) {
      final d = addDays(today, -back);
      final weekendBoost = d.weekday >= DateTime.saturday ? 1.35 : 1.0;
      final daily = (52000 + rnd.nextInt(20000)) * weekendBoost;
      for (final (p, share) in plans) {
        final gross = tl((daily * share).roundToDouble());
        put(
          Tables.posSales,
          PosSale(
            id: id(),
            planId: p.id,
            saleDate: d,
            grossAmount: gross,
            commissionRate: p.commissionRate,
            blockDays: p.blockDays,
            installments: p.installments,
            payoutMode: p.payoutMode,
          ).toJson(),
        );
      }
    }
  }
}
