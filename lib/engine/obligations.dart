/// Tüm kaynakları (kart, kredi, düzenli/planlı kalemler, POS) tek bir
/// "nakit olayı" listesine ve bugünkü açılış nakdine çevirir. SAF DART.
library;

import '../data/models.dart';
import 'card_engine.dart';
import 'dates.dart';
import 'pos_engine.dart';

enum EventKind {
  card('Kart'),
  loan('Kredi'),
  recurring('Düzenli'),
  planned('Planlı'),
  pos('POS');

  const EventKind(this.label);
  final String label;
}

class CashEvent {
  const CashEvent({
    required this.date,
    required this.dueDate,
    required this.amount,
    required this.title,
    required this.kind,
    required this.accountId,
    this.subtitle = '',
    this.estimated = false,
    this.overdue = false,
    this.cardId,
    this.statementId,
    this.cardPeriod,
    this.loanId,
    this.loanInstallmentNo,
    this.recurringId,
    this.recurringPeriod,
    this.plannedId,
    this.minPending,
    this.remaining,
  });

  /// Bakiyeye etki tarihi. Gecikmiş kalemlerde bugündür.
  final DateTime date;

  /// Asıl vade / geçiş tarihi.
  final DateTime dueDate;

  /// İşaretli tutar: + giriş, - çıkış.
  final int amount;
  final String title;
  final String subtitle;
  final EventKind kind;
  final String accountId;
  final bool estimated;
  final bool overdue;

  final String? cardId;
  final String? statementId;
  final CardPeriod? cardPeriod;
  final String? loanId;
  final int? loanInstallmentNo;
  final String? recurringId;
  final YearMonth? recurringPeriod;
  final String? plannedId;

  /// Kart: ödenmemiş asgari ve toplam kalan (pozitif).
  final int? minPending;
  final int? remaining;

  bool get isInflow => amount > 0;

  /// Kullanıcının "ödendi/tahsil edildi" diyebileceği kalem mi (POS otomatik).
  bool get markable => kind != EventKind.pos && !(kind == EventKind.card && statementId == null);
}

/// Bugünün başındaki toplam nakit.
class OpeningCash {
  const OpeningCash({required this.total, required this.byAccount, required this.accountsWithoutSnapshot});

  final int total;
  final Map<String, int> byAccount;
  final List<Account> accountsWithoutSnapshot;
}

BalanceSnapshot? latestSnapshot(FinanceData data, String accountId) {
  BalanceSnapshot? best;
  for (final s in data.snapshots) {
    if (s.accountId != accountId) continue;
    if (best == null || s.date.isAfter(best.date) || (sameDay(s.date, best.date) && s.takenAt.isAfter(best.takenAt))) {
      best = s;
    }
  }
  return best;
}

/// Hareket, bakiye anlık görüntüsünden SONRA mı (yani bakiyeye eklenmeli mi)?
/// Görüntü gün sonu kabul edilir; aynı günkü hareket ancak görüntüden sonra
/// kaydedildiyse eklenir.
bool txnAfterSnapshot(Txn t, BalanceSnapshot? s) {
  if (s == null) return true;
  if (t.date.isAfter(s.date)) return true;
  return sameDay(t.date, s.date) && t.createdAt.isAfter(s.takenAt);
}

String _accountOf(FinanceData data, String? id) {
  if (id != null && data.account(id) != null) return id;
  return data.defaultAccountId ?? '';
}

OpeningCash openingCash(FinanceData data, DateTime today, {List<PosPayout>? payouts}) {
  final byAccount = <String, int>{};
  final missing = <Account>[];
  final snaps = <String, BalanceSnapshot?>{};
  for (final a in data.accounts) {
    final s = latestSnapshot(data, a.id);
    snaps[a.id] = s;
    byAccount[a.id] = s?.balance ?? 0;
    if (s == null && a.active) missing.add(a);
  }
  for (final t in data.transactions) {
    final acc = _accountOf(data, t.accountId);
    if (!byAccount.containsKey(acc)) continue;
    if (txnAfterSnapshot(t, snaps[acc])) byAccount[acc] = byAccount[acc]! + t.signed;
  }
  for (final p in payouts ?? actualPayouts(data)) {
    final acc = _accountOf(data, p.accountId);
    if (!byAccount.containsKey(acc)) continue;
    final s = snaps[acc];
    if (p.date.isBefore(today) && (s == null || p.date.isAfter(s.date))) {
      byAccount[acc] = byAccount[acc]! + p.amount;
    }
  }
  return OpeningCash(total: byAccount.values.fold(0, (a, b) => a + b), byAccount: byAccount, accountsWithoutSnapshot: missing);
}

/// [today]..[until] arası tüm nakit olayları (gecikmişler bugüne yazılır),
/// tarihe göre sıralı.
List<CashEvent> buildEvents(
  FinanceData data, {
  required DateTime today,
  required DateTime until,
  required Scenario scenario,
  bool includeEstimatedPos = true,
}) {
  final events = <CashEvent>[];
  final lookback = addDays(today, -120);

  // --- POS: gerçek satışların geçişleri + tahmin
  final snaps = {for (final a in data.accounts) a.id: latestSnapshot(data, a.id)};
  // Aynı gün + cihazın geçişleri (farklı satış türleri, taksit parçaları) tek kalem.
  final actualMerged = <(DateTime, String), (int, String, int)>{};
  for (final p in actualPayouts(data)) {
    if (p.date.isBefore(today) || p.date.isAfter(until)) continue;
    final s = snaps[p.accountId];
    if (s != null && !p.date.isAfter(s.date)) continue;
    final key = (p.date, p.terminalId);
    final prev = actualMerged[key];
    actualMerged[key] = ((prev?.$1 ?? 0) + p.amount, p.accountId, (prev?.$3 ?? 0) + 1);
  }
  for (final e in actualMerged.entries) {
    events.add(
      CashEvent(
        date: e.key.$1,
        dueDate: e.key.$1,
        amount: e.value.$1,
        title: 'POS tahsilatı',
        subtitle: data.terminal(e.key.$2)?.name ?? '',
        kind: EventKind.pos,
        accountId: _accountOf(data, e.value.$2),
      ),
    );
  }
  if (includeEstimatedPos) {
    // Aynı gün/terminal tahminlerini birleştir: 365 gün × plan sayısı kadar satır oluşmasın.
    final merged = <(DateTime, String), PosPayout>{};
    for (final p in estimatedPayouts(data, today, until)) {
      final key = (p.date, p.terminalId);
      final prev = merged[key];
      merged[key] = prev == null
          ? p
          : PosPayout(date: p.date, amount: prev.amount + p.amount, terminalId: p.terminalId, accountId: p.accountId, estimated: true);
    }
    for (final p in merged.values) {
      events.add(
        CashEvent(
          date: p.date,
          dueDate: p.date,
          amount: p.amount,
          title: 'POS tahsilatı (tahmini)',
          subtitle: data.terminal(p.terminalId)?.name ?? '',
          kind: EventKind.pos,
          accountId: _accountOf(data, p.accountId),
          estimated: true,
        ),
      );
    }
  }

  // --- Kartlar
  for (final (s, pending) in overdueMinimums(data, today)) {
    final card = data.card(s.cardId);
    if (card == null) continue;
    events.add(
      CashEvent(
        date: today,
        dueDate: s.dueDate,
        amount: -pending,
        title: card.label,
        subtitle: 'Asgari ödenmedi · ${s.period}',
        kind: EventKind.card,
        accountId: _accountOf(data, card.payAccountId),
        overdue: true,
        cardId: card.id,
        statementId: s.id,
        minPending: pending,
        remaining: (s.totalAmount - paidForStatement(s.id, data.transactions)).clamp(0, s.totalAmount),
      ),
    );
  }
  for (final card in data.cards) {
    for (final cp in projectCard(card, data, today, until, scenario)) {
      if (cp.plannedPayment <= 0) continue;
      events.add(
        CashEvent(
          date: cp.dueDate,
          dueDate: cp.dueDate,
          amount: -cp.plannedPayment,
          title: card.label,
          subtitle: cp.isEstimate ? 'Ekstre tahmini · ${cp.period}' : 'Ekstre ${cp.period}',
          kind: EventKind.card,
          accountId: _accountOf(data, card.payAccountId),
          estimated: cp.isEstimate,
          cardId: card.id,
          statementId: cp.statement?.id,
          cardPeriod: cp,
          minPending: cp.minPending,
          remaining: cp.remaining,
        ),
      );
    }
  }

  // --- Kredi
  for (final loan in data.loans) {
    if (!loan.active) continue;
    final paid = {
      for (final t in data.transactions)
        if (t.loanId == loan.id && t.loanInstallmentNo != null) t.loanInstallmentNo!,
    };
    for (var no = loan.paidBeforeCount + 1; no <= loan.installmentCount; no++) {
      if (paid.contains(no)) continue;
      final due = loan.dueDateOf(no);
      if (due.isAfter(until)) break;
      final overdue = due.isBefore(today);
      events.add(
        CashEvent(
          date: overdue ? today : due,
          dueDate: due,
          amount: -loan.monthlyInstallment,
          title: loan.name,
          subtitle: 'Taksit $no/${loan.installmentCount}',
          kind: EventKind.loan,
          accountId: _accountOf(data, loan.accountId),
          overdue: overdue,
          loanId: loan.id,
          loanInstallmentNo: no,
        ),
      );
    }
  }

  // --- Düzenli kalemler (karttan çekilenler kart tahminine dahil, burada yok)
  final doneRecurring = {
    for (final t in data.transactions)
      if (t.recurringId != null && t.recurringPeriod != null) (t.recurringId!, t.recurringPeriod!),
  };
  for (final r in data.recurring) {
    if (r.cardId != null) continue;
    for (final (period, date) in r.occurrences(lookback, until)) {
      if (doneRecurring.contains((r.id, period))) continue;
      final overdue = date.isBefore(today);
      events.add(
        CashEvent(
          date: overdue ? today : date,
          dueDate: date,
          amount: r.direction == Direction.income ? r.amount : -r.amount,
          title: r.name,
          subtitle: period.toString(),
          kind: EventKind.recurring,
          accountId: _accountOf(data, r.accountId),
          overdue: overdue,
          recurringId: r.id,
          recurringPeriod: period,
        ),
      );
    }
  }

  // --- Planlı kalemler
  final donePlanned = {for (final t in data.transactions) ?t.plannedId};
  for (final p in data.planned) {
    if (donePlanned.contains(p.id) || p.date.isAfter(until)) continue;
    final overdue = p.date.isBefore(today);
    events.add(
      CashEvent(
        date: overdue ? today : p.date,
        dueDate: p.date,
        amount: p.direction == Direction.income ? p.amount : -p.amount,
        title: p.name,
        kind: EventKind.planned,
        accountId: _accountOf(data, p.accountId),
        overdue: overdue,
        plannedId: p.id,
      ),
    );
  }

  events.removeWhere((e) => e.amount == 0);
  events.sort((a, b) {
    final c = a.date.compareTo(b.date);
    if (c != 0) return c;
    // Aynı gün: önce girişler (bankalar POS'u sabah geçirir), sonra çıkışlar.
    return b.amount.sign.compareTo(a.amount.sign);
  });
  return events;
}
