/// Kredi kartı hesapları: dönem tarihleri, taksit payları, gelecek ekstre
/// tahmini ve yaklaşık limit kullanımı. SAF DART.
library;

import '../data/models.dart';
import 'dates.dart';

/// Ödeme senaryosu: kart ekstreleri tamamen mi, asgari mi ödenecek.
enum Scenario {
  full('Ekstreler tam ödenir'),
  minimum('Yalnız asgari ödenir');

  const Scenario(this.label);
  final String label;
}

/// Kesim tarihinin düştüğü aya göre hesap kesim tarihi.
DateTime statementDateOf(CreditCard card, YearMonth period) => period.day(card.statementDay);

/// Son ödeme tarihi: son ödeme günü kesim gününden küçük/eşitse bir sonraki
/// ay. Hafta sonuna denk gelirse pazartesiye kayar.
DateTime dueDateOf(CreditCard card, YearMonth period) {
  final raw = card.dueDay > card.statementDay ? period.day(card.dueDay) : period.plus(1).day(card.dueDay);
  return nextBusinessDay(raw);
}

/// Taksitin [period] ekstresine yansıyan payı. Kuruş artığı son taksite eklenir.
int installmentShare(CardInstallment inst, YearMonth period) {
  final idx = period.diff(inst.firstPeriod);
  if (inst.count <= 0 || idx < 0 || idx >= inst.count) return 0;
  final base = inst.totalAmount ~/ inst.count;
  return idx == inst.count - 1 ? inst.totalAmount - base * (inst.count - 1) : base;
}

/// Kartın en son girilen durumu (tarih, sonra giriş anı). [where] ile süzülebilir.
CardSnapshot? latestCardSnapshot(String cardId, FinanceData data, {bool Function(CardSnapshot)? where}) {
  CardSnapshot? best;
  for (final s in data.cardSnapshots) {
    if (s.cardId != cardId || (where != null && !where(s))) continue;
    if (best == null) {
      best = s;
      continue;
    }
    final c = s.date.compareTo(best.date);
    if (c > 0 || (c == 0 && s.takenAt.isAfter(best.takenAt))) best = s;
  }
  return best;
}

/// En son girilen ekstre (dönemi en büyük olan).
CardStatement? latestStatement(String cardId, FinanceData data) {
  CardStatement? latest;
  for (final s in data.statements) {
    if (s.cardId != cardId) continue;
    if (latest == null || s.period > latest.period) latest = s;
  }
  return latest;
}

/// Kayıtlı taksitlerin [after] döneminden sonraki ekstrelere düşecek toplamı.
int installmentsAfter(String cardId, FinanceData data, YearMonth after) {
  var sum = 0;
  for (final i in data.installments) {
    if (i.cardId != cardId) continue;
    for (var k = 0; k < i.count; k++) {
      final p = i.firstPeriod.plus(k);
      if (p > after) sum += installmentShare(i, p);
    }
  }
  return sum;
}

/// Ekstreye yapılmış (atlanmamış) ödemelerin toplamı.
int paidForStatement(String statementId, List<Txn> txns) {
  var sum = 0;
  for (final t in txns) {
    if (t.statementId == statementId && !t.skipped && t.direction == Direction.expense) sum += t.amount;
  }
  return sum;
}

/// Taşınan borca binen tahmini bir aylık faiz (vergi dahil).
int estimateInterest(int carry, CreditCard card, AppSettings s) =>
    carry <= 0 ? 0 : (carry * card.monthlyInterestRate * (1 + s.interestTaxRate)).round();

/// Bir kartın bir dönemi: girilmiş ekstre ya da tahmin.
class CardPeriod {
  const CardPeriod({
    required this.card,
    required this.period,
    required this.statementDate,
    required this.dueDate,
    required this.statement,
    required this.total,
    required this.min,
    required this.paid,
    this.carryIn = 0,
    this.interest = 0,
    this.installmentPart = 0,
    this.recurringPart = 0,
    this.otherPart = 0,
    required this.plannedPayment,
  });

  final CreditCard card;
  final YearMonth period;
  final DateTime statementDate;
  final DateTime dueDate;

  /// Girilmişse ekstre; `null` ise tutarlar tahmindir.
  final CardStatement? statement;
  final int total;
  final int min;
  final int paid;

  // Tahmin kırılımı (yalnız [isEstimate] ise anlamlı).
  final int carryIn;
  final int interest;
  final int installmentPart;
  final int recurringPart;
  final int otherPart;

  /// Senaryoya göre son ödeme gününde ödenecek tutar.
  final int plannedPayment;

  bool get isEstimate => statement == null;
  int get remaining => (total - paid).clamp(0, total < 0 ? 0 : total);
  int get minPending => (min - paid).clamp(0, min < 0 ? 0 : min);
}

/// Bir kartın [today]'den itibaren son ödeme günü [until]'e kadar olan
/// dönemleri. İlk dönem, son ödeme günü bugün veya sonrası olan ilk dönemdir.
/// Girilmemiş dönemler; önceki dönemden devreden borç + faiz, taksit payları,
/// karttan çekilen düzenli giderler ve beklenen diğer harcamayla tahmin edilir.
/// Dönem içinde girilmiş bir kart durumu varsa (dönem içi işlemler + onayda
/// bekleyen) bu tutar, o dönemin yeni borcunun (taksit + düzenli + diğer) alt sınırıdır.
List<CardPeriod> projectCard(CreditCard card, FinanceData data, DateTime today, DateTime until, Scenario scenario) {
  final byPeriod = <YearMonth, CardStatement>{
    for (final s in data.statements)
      if (s.cardId == card.id) s.period: s,
  };
  DateTime dueOf(YearMonth p) => byPeriod[p]?.dueDate ?? dueDateOf(card, p);

  var p = YearMonth.of(today).plus(-3);
  while (dueOf(p).isBefore(today)) {
    p = p.plus(1);
  }

  // Geçmiş dönemden devreden: ödenmeyen kısım (asgarinin ödenmeyen kısmı
  // ayrıca "gecikmiş" olarak bugüne yazıldığından burada düşülür).
  var carry = 0;
  final prev = byPeriod[p.plus(-1)];
  if (prev != null) {
    final paid = paidForStatement(prev.id, data.transactions);
    carry = (prev.totalAmount - (paid > prev.minAmount ? paid : prev.minAmount)).clamp(0, prev.totalAmount);
  }

  final installments = data.installments.where((i) => i.cardId == card.id).toList();
  final cardRecurring = data.recurring.where((r) => r.cardId == card.id && r.direction == Direction.expense && r.active).toList();
  final spendSnap = latestCardSnapshot(card.id, data, where: (s) => s.hasSpending);

  final out = <CardPeriod>[];
  for (var guard = 0; guard < 60; guard++, p = p.plus(1)) {
    final due = dueOf(p);
    if (due.isAfter(until)) break;
    final stmtDate = byPeriod[p]?.statementDate ?? statementDateOf(card, p);
    final entered = byPeriod[p];

    if (entered != null) {
      final paid = paidForStatement(entered.id, data.transactions);
      final remaining = (entered.totalAmount - paid).clamp(0, entered.totalAmount);
      final minPending = (entered.minAmount - paid).clamp(0, entered.minAmount);
      final pay = scenario == Scenario.full ? remaining : minPending;
      out.add(
        CardPeriod(
          card: card,
          period: p,
          statementDate: stmtDate,
          dueDate: due,
          statement: entered,
          total: entered.totalAmount,
          min: entered.minAmount,
          paid: paid,
          plannedPayment: pay,
        ),
      );
      carry = remaining - pay;
      continue;
    }

    final interest = estimateInterest(carry, card, data.settings);
    final instPart = installments.fold<int>(0, (s, i) => s + installmentShare(i, p));
    final prevStmt = statementDateOf(card, p.plus(-1));
    var recPart = 0;
    for (final r in cardRecurring) {
      for (final _ in r.occurrences(addDays(prevStmt, 1), stmtDate)) {
        recPart += r.amount;
      }
    }
    var other = card.active ? card.expectedMonthlySpend : 0;
    if (spendSnap != null && spendSnap.date.isAfter(prevStmt) && !spendSnap.date.isAfter(stmtDate)) {
      // Bankanın dönem içi tutarı o döneme düşen taksit paylarını ve karttan
      // çekilmiş düzenli giderleri içerir; ikisi ayrıca eklendiği için düşülür.
      final known = (spendSnap.periodSpend ?? 0) + (spendSnap.pendingAuth ?? 0) - instPart - recPart;
      if (known > other) other = known;
    }
    final total = carry + interest + instPart + recPart + other;
    final min = (total * card.minPaymentRate).round();
    final pay = scenario == Scenario.full ? total : min;
    out.add(
      CardPeriod(
        card: card,
        period: p,
        statementDate: stmtDate,
        dueDate: due,
        statement: null,
        total: total,
        min: min,
        paid: 0,
        carryIn: carry,
        interest: interest,
        installmentPart: instPart,
        recurringPart: recPart,
        otherPart: other,
        plannedPayment: pay,
      ),
    );
    carry = total - pay;
  }
  return out;
}

/// Son ödeme günü geçmiş, asgarisi tam ödenmemiş ekstreler (son 120 gün).
List<(CardStatement, int)> overdueMinimums(FinanceData data, DateTime today) {
  final from = addDays(today, -120);
  final out = <(CardStatement, int)>[];
  for (final s in data.statements) {
    if (!s.dueDate.isBefore(today) || s.dueDate.isBefore(from)) continue;
    final pending = s.minAmount - paidForStatement(s.id, data.transactions);
    if (pending > 0) out.add((s, pending));
  }
  return out;
}

/// Kartın yaklaşık kullanılan limiti: en son girilen ekstrenin ödenmemiş
/// kısmı + henüz ekstreye yansımamış taksitler. Ekstre sonrası yeni
/// harcamalar bilinmediği için gerçek kullanılan limit daha yüksek olabilir.
int approxUsedLimit(CreditCard card, FinanceData data) {
  final latest = latestStatement(card.id, data);
  var used = 0;
  if (latest != null) {
    used += (latest.totalAmount - paidForStatement(latest.id, data.transactions)).clamp(0, latest.totalAmount);
  }
  for (final i in data.installments) {
    if (i.cardId != card.id) continue;
    for (var k = 0; k < i.count; k++) {
      final p = i.firstPeriod.plus(k);
      if (latest == null || p > latest.period) used += installmentShare(i, p);
    }
  }
  return used;
}

/// Limit havuzu: kendi limiti olan kart ya da bankanın ortak limiti.
class LimitPool {
  const LimitPool({required this.label, required this.limit, required this.used, required this.cards, this.asOf});

  final String label;
  final int? limit;
  final int used;
  final List<CreditCard> cards;

  /// Doluysa [used], o tarihte bankanın gösterdiği kullanılabilir limitten
  /// hesaplanmıştır; boşsa ekstre ve taksitlerden yaklaşık hesaptır.
  final DateTime? asOf;

  int? get available => limit == null ? null : limit! - used;
  double? get ratio => (limit == null || limit == 0) ? null : used / limit!;
}

/// Kartların en son girilen kullanılabilir limit bilgisi.
CardSnapshot? _latestAvailable(List<CreditCard> cards, FinanceData data) {
  CardSnapshot? best;
  for (final c in cards) {
    final s = latestCardSnapshot(c.id, data, where: (s) => s.availableLimit != null);
    if (s == null) continue;
    if (best == null || s.date.isAfter(best.date) || (s.date == best.date && s.takenAt.isAfter(best.takenAt))) best = s;
  }
  return best;
}

LimitPool _pool(String label, int? limit, List<CreditCard> cards, FinanceData data) {
  final snap = limit == null ? null : _latestAvailable(cards, data);
  if (snap != null) {
    return LimitPool(label: label, limit: limit, used: limit! - snap.availableLimit!, cards: cards, asOf: snap.date);
  }
  return LimitPool(label: label, limit: limit, used: cards.fold(0, (s, c) => s + approxUsedLimit(c, data)), cards: cards);
}

List<LimitPool> limitPools(FinanceData data) {
  final pools = <LimitPool>[];
  for (final bank in data.banks) {
    final cards = data.cards.where((c) => c.bankId == bank.id && c.active).toList();
    final shared = cards.where((c) => c.ownLimit == null).toList();
    if (shared.isNotEmpty) pools.add(_pool('${bank.name} (ortak limit)', bank.sharedLimit, shared, data));
    for (final c in cards.where((c) => c.ownLimit != null)) {
      pools.add(_pool('${bank.name} · ${c.label}', c.ownLimit, [c], data));
    }
  }
  return pools;
}

/// Kartın toplam limiti: kendi limiti, yoksa bankanın ortak limiti.
int? totalLimitOf(CreditCard card, FinanceData data) => card.ownLimit ?? data.bank(card.bankId)?.sharedLimit;
