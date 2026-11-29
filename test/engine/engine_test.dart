import 'package:finans/data/models.dart';
import 'package:finans/engine/card_engine.dart';
import 'package:finans/engine/dates.dart';
import 'package:finans/engine/forecast.dart';
import 'package:finans/engine/month_report.dart';
import 'package:finans/engine/obligations.dart';
import 'package:finans/engine/payment_planner.dart';
import 'package:finans/engine/pos_engine.dart';
import 'package:flutter_test/flutter_test.dart';

// 2026-11-10 bir salı.
final today = ymd(2026, 11, 10);
final t0 = DateTime.utc(2026, 11, 10, 8);

const acc = Account(id: 'acc', name: 'Ana hesap');
const bankA = Bank(id: 'bA', name: 'A Bankası', sharedLimit: 100000000);

CreditCard card(String id, {int stmt = 5, int due = 15, double rate = 0.04, int spend = 0, int? limit}) => CreditCard(
  id: id,
  bankId: 'bA',
  name: 'Kart $id',
  statementDay: stmt,
  dueDay: due,
  minPaymentRate: 0.2,
  monthlyInterestRate: rate,
  expectedMonthlySpend: spend,
  ownLimit: limit,
);

BalanceSnapshot snap(int balance, {DateTime? date, DateTime? takenAt}) => BalanceSnapshot(
  id: 'snap',
  accountId: 'acc',
  date: date ?? addDays(today, -1),
  balance: balance,
  takenAt: takenAt ?? DateTime.utc(2026, 11, 9, 20),
);

Txn txn(
  int amount, {
  Direction dir = Direction.expense,
  DateTime? date,
  DateTime? createdAt,
  String? statementId,
  String? loanId,
  int? loanNo,
  String? recurringId,
  YearMonth? period,
}) => Txn(
  id: 'tx${amount}_${date ?? today}',
  date: date ?? today,
  accountId: 'acc',
  direction: dir,
  amount: amount,
  statementId: statementId,
  loanId: loanId,
  loanInstallmentNo: loanNo,
  recurringId: recurringId,
  recurringPeriod: period,
  createdAt: createdAt ?? t0,
);

FinanceData data({
  AppSettings settings = const AppSettings(posPrudence: 0),
  List<BalanceSnapshot> snapshots = const [],
  List<CreditCard> cards = const [],
  List<CardStatement> statements = const [],
  List<CardSnapshot> cardSnapshots = const [],
  List<CardInstallment> installments = const [],
  List<Loan> loans = const [],
  List<RecurringItem> recurring = const [],
  List<PlannedItem> planned = const [],
  List<PosPlan> plans = const [],
  List<PosSale> sales = const [],
  List<PosTarget> targets = const [],
  List<Txn> transactions = const [],
}) => FinanceData(
  settings: settings,
  accounts: const [acc],
  snapshots: snapshots,
  banks: const [bankA],
  cards: cards,
  statements: statements,
  cardSnapshots: cardSnapshots,
  installments: installments,
  loans: loans,
  recurring: recurring,
  planned: planned,
  terminals: const [PosTerminal(id: 'pos', name: 'POS', accountId: 'acc')],
  posPlans: plans,
  posSales: sales,
  posTargets: targets,
  transactions: transactions,
);

void main() {
  group('tarihler', () {
    test('ay sonu kırpılır, artık yıl dahil', () {
      expect(addMonthsClamped(ymd(2027, 1, 31), 1), ymd(2027, 2, 28));
      expect(addMonthsClamped(ymd(2028, 1, 31), 1), ymd(2028, 2, 29));
      expect(addMonthsClamped(ymd(2026, 12, 15), 1), ymd(2027, 1, 15));
    });

    test('YearMonth yıl geçişi', () {
      expect(const YearMonth(2026, 12).plus(1), const YearMonth(2027, 1));
      expect(const YearMonth(2027, 1).plus(-1), const YearMonth(2026, 12));
      expect(const YearMonth(2027, 2).diff(const YearMonth(2026, 11)), 3);
    });

    test('kredi taksitleri 31 çeken aylarda kaymaz', () {
      final loan = Loan(id: 'l', name: 'K', monthlyInstallment: 1, installmentCount: 4, firstDueDate: ymd(2027, 1, 31));
      expect(loan.dueDateOf(2), ymd(2027, 2, 28));
      expect(loan.dueDateOf(3), ymd(2027, 3, 31));
    });
  });

  group('kart', () {
    test('son ödeme günü kesimden küçükse sonraki aya, hafta sonu pazartesiye', () {
      final c = card('c', stmt: 25, due: 5);
      // 2026-12-05 cumartesi -> 2026-12-07 pazartesi
      expect(dueDateOf(c, const YearMonth(2026, 11)), ymd(2026, 12, 7));
      expect(dueDateOf(card('d', stmt: 5, due: 17), const YearMonth(2026, 11)), ymd(2026, 11, 17));
    });

    test('taksit kuruş artığı son taksitte', () {
      const inst = CardInstallment(id: 'i', cardId: 'c', description: '', totalAmount: 1000, count: 3, firstPeriod: YearMonth(2026, 11));
      expect([for (var k = 0; k < 4; k++) installmentShare(inst, const YearMonth(2026, 11).plus(k))], [333, 333, 334, 0]);
      expect(installmentShare(inst, const YearMonth(2026, 10)), 0);
    });

    test('girilmiş ekstre kısmi ödenmiş; tam senaryoda kalan, asgari senaryoda kalan asgari', () {
      final c = card('c');
      final s = CardStatement(
        id: 's',
        cardId: 'c',
        period: const YearMonth(2026, 11),
        statementDate: ymd(2026, 11, 5),
        dueDate: ymd(2026, 11, 16),
        totalAmount: 100000,
        minAmount: 20000,
      );
      final d = data(
        cards: [c],
        statements: [s],
        transactions: [txn(5000, statementId: 's')],
      );
      final full = projectCard(c, d, today, ymd(2026, 11, 30), Scenario.full);
      expect(full.single.plannedPayment, 95000);
      final min = projectCard(c, d, today, ymd(2026, 11, 30), Scenario.minimum);
      expect(min.single.plannedPayment, 15000);
    });

    test('asgari senaryoda devreden borca faiz biner, sonraki ay tahmin edilir', () {
      final c = card('c', rate: 0.05, spend: 10000);
      final s = CardStatement(
        id: 's',
        cardId: 'c',
        period: const YearMonth(2026, 11),
        statementDate: ymd(2026, 11, 5),
        dueDate: ymd(2026, 11, 16),
        totalAmount: 100000,
        minAmount: 20000,
      );
      final d = data(cards: [c], statements: [s], settings: const AppSettings(interestTaxRate: 0.3));
      final periods = projectCard(c, d, today, ymd(2026, 12, 31), Scenario.minimum);
      expect(periods.length, 2);
      final dec = periods[1];
      expect(dec.isEstimate, isTrue);
      expect(dec.carryIn, 80000);
      expect(dec.interest, 5200); // 80.000 * 0.05 * 1.3
      expect(dec.total, 80000 + 5200 + 10000);
      final fullDec = projectCard(c, d, today, ymd(2026, 12, 31), Scenario.full)[1];
      expect(fullDec.carryIn, 0);
      expect(fullDec.total, 10000);
    });

    test('karttan çekilen düzenli gider ekstreye girer, kasadan ayrıca düşmez', () {
      final c = card('c');
      final r = RecurringItem(
        id: 'r',
        name: 'Yazılım aboneliği',
        direction: Direction.expense,
        amount: 3000,
        dayOfMonth: 20,
        startPeriod: const YearMonth(2026, 1),
        cardId: 'c',
      );
      final d = data(cards: [c], recurring: [r]);
      final periods = projectCard(c, d, today, ymd(2026, 12, 31), Scenario.full);
      // Kasım dönemi (kesim 5 Kas) 20 Ekim'i, Aralık dönemi 20 Kasım'ı içerir.
      expect(periods.map((p) => p.recurringPart), [3000, 3000]);
      final events = buildEvents(d, today: today, until: ymd(2026, 12, 31), scenario: Scenario.full);
      expect(events.where((e) => e.kind == EventKind.recurring), isEmpty);
      expect(events.where((e) => e.kind == EventKind.card).map((e) => e.amount), [-3000, -3000]);
    });

    test('ortak limit havuzu kendi limiti olmayan kartları toplar', () {
      final s1 = CardStatement(
        id: 's1',
        cardId: 'c1',
        period: const YearMonth(2026, 11),
        statementDate: ymd(2026, 11, 5),
        dueDate: ymd(2026, 11, 16),
        totalAmount: 30000,
        minAmount: 6000,
      );
      final d = data(
        cards: [card('c1'), card('c2'), card('c3', limit: 50000)],
        statements: [s1],
        installments: const [
          CardInstallment(id: 'i', cardId: 'c2', description: '', totalAmount: 12000, count: 3, firstPeriod: YearMonth(2026, 12)),
        ],
      );
      final pools = limitPools(d);
      expect(pools.length, 2);
      expect(pools.first.used, 30000 + 12000);
      expect(pools.first.limit, 100000000);
      expect(pools.last.limit, 50000);
    });

    test('kart durumu: kullanılabilir limit girildiyse havuz bankanın değerini kullanır', () {
      final d = data(
        cards: [card('c1'), card('c2'), card('c3', limit: 50000)],
        cardSnapshots: [
          CardSnapshot(id: 'k1', cardId: 'c1', date: ymd(2026, 11, 1), availableLimit: 99000000, takenAt: t0),
          CardSnapshot(id: 'k2', cardId: 'c2', date: ymd(2026, 11, 8), availableLimit: 98500000, takenAt: t0),
          // Kullanılabilir limit girilmemiş daha yeni kayıt havuzu etkilemez.
          CardSnapshot(id: 'k3', cardId: 'c1', date: ymd(2026, 11, 9), totalDebt: 5000, takenAt: t0),
        ],
      );
      final pools = limitPools(d);
      expect(pools.first.used, 100000000 - 98500000);
      expect(pools.first.asOf, ymd(2026, 11, 8));
      expect(pools.last.asOf, isNull);
      expect(latestCardSnapshot('c1', d)!.id, 'k3');
    });

    test('kart durumu: dönem içi harcama sıradaki tahmini ekstrenin alt sınırı olur', () {
      final c = card('c', spend: 10000);
      final r = RecurringItem(
        id: 'r',
        name: 'Abonelik',
        direction: Direction.expense,
        amount: 3000,
        dayOfMonth: 20,
        startPeriod: const YearMonth(2026, 1),
        cardId: 'c',
      );
      const inst = CardInstallment(id: 'i', cardId: 'c', description: '', totalAmount: 6000, count: 3, firstPeriod: YearMonth(2026, 12));
      final s = CardStatement(
        id: 's',
        cardId: 'c',
        period: const YearMonth(2026, 11),
        statementDate: ymd(2026, 11, 5),
        dueDate: ymd(2026, 11, 16),
        totalAmount: 0,
        minAmount: 0,
      );
      // Aralık dönemi: 5 Kas - 5 Ara. Durum 9 Kas'ta: 25.000 dönem içi + 2.000 onayda.
      final snapIn = CardSnapshot(id: 'k', cardId: 'c', date: ymd(2026, 11, 9), periodSpend: 25000, pendingAuth: 2000, takenAt: t0);
      final d = data(cards: [c], statements: [s], recurring: [r], installments: const [inst], cardSnapshots: [snapIn]);
      final periods = projectCard(c, d, today, ymd(2027, 1, 31), Scenario.full);
      final dec = periods[1], jan = periods[2];
      expect(dec.installmentPart, 2000);
      expect(dec.recurringPart, 3000);
      // Dönem içi tutar taksit payını ve düzenli gideri içerir: yeni borç = 27.000, diğer = 27.000 - 2.000 - 3.000.
      expect(dec.otherPart, 25000 + 2000 - 2000 - 3000); // beklenen 10.000'den büyük
      expect(dec.total, 25000 + 2000);
      expect(jan.otherPart, 10000); // sonraki dönem yine beklenen harcama

      // Küçük tutar beklenen harcamanın altına indirmez; önceki döneme ait durum sayılmaz.
      final small = CardSnapshot(id: 'k', cardId: 'c', date: ymd(2026, 11, 9), periodSpend: 4000, takenAt: t0);
      final old = CardSnapshot(id: 'k', cardId: 'c', date: ymd(2026, 11, 4), periodSpend: 90000, takenAt: t0);
      for (final x in [small, old]) {
        final p = projectCard(
          c,
          data(cards: [c], statements: [s], recurring: [r], cardSnapshots: [x]),
          today,
          ymd(2026, 12, 31),
          Scenario.full,
        );
        expect(p[1].otherPart, 10000);
      }
    });

    test('kart durumu JSON gidiş-dönüş, boş alanlar null kalır', () {
      final k = CardSnapshot(id: 'k', cardId: 'c', date: ymd(2026, 11, 9), availableLimit: 12345, pendingAuth: 0, takenAt: t0);
      final back = CardSnapshot.fromJson(k.toJson());
      expect(back.availableLimit, 12345);
      expect(back.pendingAuth, 0);
      expect(back.totalDebt, isNull);
      expect(back.date, ymd(2026, 11, 9));
      expect(back.hasSpending, isTrue);
    });

    test('ödenmemiş asgari gecikmiş olarak bugüne yazılır', () {
      final s = CardStatement(
        id: 's',
        cardId: 'c',
        period: const YearMonth(2026, 10),
        statementDate: ymd(2026, 10, 5),
        dueDate: ymd(2026, 10, 15),
        totalAmount: 50000,
        minAmount: 10000,
      );
      final d = data(
        cards: [card('c')],
        statements: [s],
        transactions: [txn(4000, statementId: 's', date: ymd(2026, 10, 14))],
      );
      final events = buildEvents(d, today: today, until: ymd(2026, 11, 30), scenario: Scenario.full);
      final overdue = events.where((e) => e.overdue).single;
      expect(overdue.amount, -6000);
      expect(overdue.date, today);
      // Kasım tahmini: devreden 50.000 - 10.000 (asgari ayrıca ödenecek)
      final nov = events.where((e) => e.kind == EventKind.card && !e.overdue).single;
      expect(nov.cardPeriod!.carryIn, 40000);
    });
  });

  group('POS', () {
    test('toplu geçiş: satış + bloke, net = brüt - komisyon', () {
      final s = payoutSchedule(saleDate: today, gross: 100000, commissionRate: 0.025, blockDays: 1, installments: 1, mode: PayoutMode.lump);
      expect(s, [(ymd(2026, 11, 11), 97500)]);
    });

    test('aylık geçiş: parçalar 30 gün arayla, artık son parçada', () {
      final s = payoutSchedule(saleDate: today, gross: 10000, commissionRate: 0, blockDays: 30, installments: 3, mode: PayoutMode.monthly);
      expect(s.map((e) => e.$2), [3333, 3333, 3334]);
      expect(s.map((e) => e.$1), [ymd(2026, 12, 10), ymd(2027, 1, 9), ymd(2027, 2, 8)]);
    });

    const plan = PosPlan(id: 'p1', terminalId: 'pos', name: 'Tek çekim', commissionRate: 0.02, blockDays: 1);

    PosSale sale(DateTime d, int gross) => PosSale(
      id: 'sale$d',
      planId: 'p1',
      saleDate: d,
      grossAmount: gross,
      commissionRate: 0.02,
      blockDays: 1,
      installments: 1,
      payoutMode: PayoutMode.lump,
    );

    test('ortalama ilk satıştan itibaren hesaplanır, 7 günden azı güvenilmez', () {
      final few = data(plans: const [plan], sales: [sale(addDays(today, -3), 30000)]);
      expect(posRunRate(few, today).reliable, isFalse);
      expect(estimatedPayouts(few, today, addDays(today, 10)), isEmpty);

      final d = data(plans: const [plan], sales: [for (var k = 1; k <= 10; k++) sale(addDays(today, -k), 10000)]);
      final rate = posRunRate(d, today);
      expect(rate.observedDays, 10);
      expect(rate.daily, 10000);
    });

    test('aylık hedef varsa kalan hedef kalan günlere bölünür; ihtiyat düşülür', () {
      final d = data(
        settings: const AppSettings(posPrudence: 0.5),
        plans: const [plan],
        sales: [sale(ymd(2026, 11, 1), 90000)],
        targets: const [PosTarget(id: 't', period: YearMonth(2026, 11), grossAmount: 300000)],
      );
      // bugün satış yok: 10-30 Kasım = 21 gün; (300.000 - 90.000)/21 = 10.000/gün; %50 ihtiyat => 5.000
      final est = estimatedPayouts(d, today, ymd(2026, 11, 30));
      expect(est.first.date, ymd(2026, 11, 11));
      expect(est.first.amount, posNet(5000, 0.02));
      expect(est.length, 20); // 30 Kasım satışı 1 Aralık'ta geçer
    });
  });

  group('açılış nakdi', () {
    test('bakiye görüntüsü sınırı: önceki hareket sayılmaz, sonra kaydedilen sayılır', () {
      final s = snap(100000, date: today, takenAt: DateTime.utc(2026, 11, 10, 9));
      final d = data(
        snapshots: [s],
        transactions: [
          txn(1000, date: today, createdAt: DateTime.utc(2026, 11, 10, 8)), // görüntüden önce: zaten bakiyede
          txn(2000, date: today, createdAt: DateTime.utc(2026, 11, 10, 10)), // sonra: düşülür
          txn(4000, date: addDays(today, -2), createdAt: DateTime.utc(2026, 11, 10, 11)), // geriye dönük: bakiyede
        ],
      );
      expect(openingCash(d, today).total, 98000);
    });

    test('görüntüden sonra, bugünden önce geçen POS tutarları eklenir', () {
      const plan = PosPlan(id: 'p1', terminalId: 'pos', name: 'T', commissionRate: 0, blockDays: 1);
      final d = data(
        snapshots: [snap(0, date: ymd(2026, 11, 7))],
        plans: const [plan],
        sales: [
          for (final day in [6, 7, 8, 9])
            PosSale(
              id: 's$day',
              planId: 'p1',
              saleDate: ymd(2026, 11, day),
              grossAmount: 100,
              commissionRate: 0,
              blockDays: 1,
              installments: 1,
              payoutMode: PayoutMode.lump,
            ),
        ],
      );
      // Geçişler 7 (bakiyede), 8, 9 (açılışa), 10 (bugünün olayı)
      expect(openingCash(d, today).total, 200);
      final events = buildEvents(d, today: today, until: addDays(today, 5), scenario: Scenario.full, includeEstimatedPos: false);
      expect(events.single.amount, 100);
    });
  });

  group('olaylar ve tahmin', () {
    test('kredi: ödenen taksit düşer, ödenmeyen geçmiş taksit gecikmiş', () {
      final loan = Loan(
        id: 'l',
        name: 'Kredi',
        monthlyInstallment: 50000,
        installmentCount: 12,
        firstDueDate: ymd(2026, 8, 1),
        paidBeforeCount: 2,
      );
      final d = data(
        loans: [loan],
        transactions: [txn(50000, loanId: 'l', loanNo: 4, date: ymd(2026, 11, 1))],
      );
      final ev = buildEvents(d, today: today, until: ymd(2026, 12, 31), scenario: Scenario.full);
      expect(ev.map((e) => (e.loanInstallmentNo, e.overdue, e.date)), [(3, true, today), (5, false, ymd(2026, 12, 1))]);
    });

    test('düzenli kalem: ödenen dönem tekrar gelmez', () {
      final r = RecurringItem(
        id: 'r',
        name: 'Kira',
        direction: Direction.expense,
        amount: 2000,
        dayOfMonth: 1,
        startPeriod: const YearMonth(2026, 11),
      );
      final d = data(
        recurring: [r],
        transactions: [txn(2000, recurringId: 'r', period: const YearMonth(2026, 11))],
      );
      final ev = buildEvents(d, today: today, until: ymd(2027, 1, 31), scenario: Scenario.full);
      expect(ev.map((e) => e.recurringPeriod), [const YearMonth(2026, 12), const YearMonth(2027, 1)]);
    });

    test('tahmin ilk eksi günü bulur ve aylık özeti toplar', () {
      final r = RecurringItem(
        id: 'r',
        name: 'Maaş',
        direction: Direction.expense,
        amount: 60000,
        dayOfMonth: 15,
        startPeriod: const YearMonth(2026, 11),
      );
      final d = data(snapshots: [snap(100000)], recurring: [r]);
      final f = runForecast(d, today: today, months: 2);
      expect(f.opening.total, 100000);
      expect(f.firstNegative!.date, ymd(2026, 12, 15));
      expect(f.firstNegative!.balance, -20000);
      expect(f.months.map((m) => m.outflow), [60000, 60000]);
      expect(f.days.last.date, ymd(2026, 12, 31));
    });
  });

  group('ödeme önerisi', () {
    CardStatement stmt(String id, String cardId, int total) => CardStatement(
      id: id,
      cardId: cardId,
      period: const YearMonth(2026, 11),
      statementDate: ymd(2026, 11, 5),
      dueDate: ymd(2026, 11, 16),
      totalAmount: total,
      minAmount: total ~/ 5,
    );

    test('önce asgariler, kalan faizi yüksek karta; güvenlik nakdi korunur', () {
      final d = data(
        settings: const AppSettings(safetyBuffer: 10000),
        snapshots: [snap(100000)],
        cards: [card('ucuz', rate: 0.03), card('pahali', rate: 0.05)],
        statements: [stmt('s1', 'ucuz', 50000), stmt('s2', 'pahali', 50000)],
      );
      final plan = planPayments(d, today: today, horizonDays: 20);
      expect(plan.shortfall, isNull);
      final byCard = {for (final s in plan.suggestions) s.card.id: s};
      expect(byCard['pahali']!.suggested, 50000); // tamamı
      // 100.000 - 10.000 asgari(ucuz) - 50.000 - 10.000 tampon = 30.000 ek
      expect(byCard['ucuz']!.suggested, 10000 + 30000);
      expect(plan.lowestAfterPlan, 10000);
      expect(plan.interestSaved, greaterThan(0));
    });

    test('asgariler bile karşılanmıyorsa açık bildirilir, ek ödeme önerilmez', () {
      final d = data(snapshots: [snap(5000)], cards: [card('c')], statements: [stmt('s', 'c', 50000)]);
      final plan = planPayments(d, today: today, horizonDays: 20);
      expect(plan.shortfall, 5000);
      expect(plan.shortfallDate, ymd(2026, 11, 16));
      expect(plan.suggestions.single.extra, 0);
      expect(plan.atRisk, isNotEmpty);
    });

    test('asgarisi ödenmiş ama bakiyesi kalan ekstre de öneriye girer', () {
      final d = data(
        snapshots: [snap(100000)],
        cards: [card('c')],
        statements: [stmt('s', 'c', 50000)],
        transactions: [txn(10000, statementId: 's', date: ymd(2026, 11, 8))],
      );
      final s = planPayments(d, today: today, horizonDays: 20).suggestions.single;
      expect(s.minPending, 0);
      expect(s.suggested, 40000);
    });
  });

  test('aylık rapor: kart ve kredi ödemeleri ayrı gruplanır', () {
    final d = data(
      transactions: [
        txn(1000, statementId: 's', date: ymd(2026, 11, 2)),
        txn(2000, loanId: 'l', loanNo: 1, date: ymd(2026, 11, 3)),
        txn(500, dir: Direction.income, date: ymd(2026, 11, 4)),
        txn(9999, date: ymd(2026, 10, 30)),
      ],
    );
    final r = monthReport(d, const YearMonth(2026, 11), today);
    expect(r.totalOut, 3000);
    expect(r.totalIn, 500);
    expect(r.sortedOut().map((l) => l.name), [loanPaymentsLabel, cardPaymentsLabel]);
  });
}
