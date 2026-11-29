/// Kart ödeme önerisi. SAF DART.
///
/// 1. Önümüzdeki [horizonDays] gün için kartlarda yalnız asgari ödenecek
///    varsayımıyla günlük bakiye kurulur (diğer tüm zorunlu çıkışlar dahil).
/// 2. Bakiye eksiye düşüyorsa açık tutarı/tarihi döner, ek ödeme önermez.
/// 3. Değilse girilmiş ekstreler aylık faizi yüksekten düşüğe sıralanır; her
///    birine, son ödeme gününden ufka kadarki en düşük bakiyenin güvenlik
///    nakdini aşan kısmı kadar ek ödeme verilir ve bakiyelerden düşülür.
library;

import '../data/models.dart';
import 'card_engine.dart';
import 'dates.dart';
import 'obligations.dart';

class CardSuggestion {
  CardSuggestion({
    required this.card,
    required this.statement,
    required this.period,
    required this.dueDate,
    required this.payDate,
    required this.minPending,
    required this.remaining,
    this.overdue = false,
  });

  final CreditCard card;

  /// Girilmiş ekstre; `null` ise dönem tahmindir (önce ekstre girilmeli).
  final CardStatement? statement;
  final YearMonth period;
  final DateTime dueDate;

  /// Ödemenin bakiyeye etki ettiği gün (gecikmişse bugün).
  final DateTime payDate;
  final int minPending;
  final int remaining;
  final bool overdue;
  int extra = 0;
  int interestIfLeft = 0;

  int get suggested => minPending + extra;
  int get leftover => remaining - suggested;
  bool get fullyPaid => leftover <= 0;
  bool get estimated => statement == null;
}

class PaymentPlan {
  const PaymentPlan({
    required this.today,
    required this.until,
    required this.suggestions,
    required this.openingCash,
    required this.safetyBuffer,
    this.shortfall,
    this.shortfallDate,
    this.atRisk = const [],
    required this.interestIfMinOnly,
    required this.interestWithPlan,
    required this.lowestAfterPlan,
  });

  final DateTime today;
  final DateTime until;
  final List<CardSuggestion> suggestions;
  final int openingCash;
  final int safetyBuffer;

  /// Yalnız asgarilerle bile nakit yetmiyorsa eksik tutar ve ilk eksi gün.
  final int? shortfall;
  final DateTime? shortfallDate;

  /// Açık gününe kadar olan çıkışlar (ertelenmesi/finansmanı gerekenler).
  final List<CashEvent> atRisk;
  final int interestIfMinOnly;
  final int interestWithPlan;
  final int lowestAfterPlan;

  int get totalSuggested => suggestions.fold(0, (s, c) => s + c.suggested);
  int get interestSaved => interestIfMinOnly - interestWithPlan;
}

PaymentPlan planPayments(FinanceData data, {required DateTime today, int horizonDays = 45}) {
  final until = addDays(today, horizonDays);
  final opening = openingCash(data, today);
  final events = buildEvents(data, today: today, until: until, scenario: Scenario.minimum);
  final buffer = data.settings.safetyBuffer;

  final n = horizonDays + 1;
  final bal = List<int>.filled(n, 0);
  final delta = List<int>.filled(n, 0);
  for (final e in events) {
    final i = daysBetween(today, e.date);
    if (i >= 0 && i < n) delta[i] += e.amount;
  }
  var run = opening.total;
  for (var i = 0; i < n; i++) {
    run += delta[i];
    bal[i] = run;
  }

  final suggestions = <CardSuggestion>[];
  for (final (s, pending) in overdueMinimums(data, today)) {
    final card = data.card(s.cardId);
    if (card == null) continue;
    suggestions.add(
      CardSuggestion(
        card: card,
        statement: s,
        period: s.period,
        dueDate: s.dueDate,
        payDate: today,
        minPending: pending,
        remaining: pending,
        overdue: true,
      ),
    );
  }
  for (final card in data.cards) {
    for (final cp in projectCard(card, data, today, until, Scenario.minimum)) {
      if (cp.remaining <= 0) continue;
      suggestions.add(
        CardSuggestion(
          card: card,
          statement: cp.statement,
          period: cp.period,
          dueDate: cp.dueDate,
          payDate: cp.dueDate,
          minPending: cp.minPending,
          remaining: cp.remaining,
        ),
      );
    }
  }

  int minFrom(int i) {
    var m = bal[i];
    for (var k = i + 1; k < n; k++) {
      if (bal[k] < m) m = bal[k];
    }
    return m;
  }

  final lowest = bal.reduce((a, b) => a < b ? a : b);
  int? shortfall;
  DateTime? shortfallDate;
  var atRisk = const <CashEvent>[];
  if (lowest < 0) {
    shortfall = -lowest;
    final firstNeg = bal.indexWhere((b) => b < 0);
    shortfallDate = addDays(today, firstNeg);
    atRisk = events.where((e) => e.amount < 0 && !e.date.isAfter(shortfallDate!)).toList();
  } else {
    final candidates = suggestions.where((s) => !s.estimated && !s.overdue && s.remaining > s.minPending).toList()
      ..sort((a, b) {
        final r = b.card.monthlyInterestRate.compareTo(a.card.monthlyInterestRate);
        return r != 0 ? r : a.dueDate.compareTo(b.dueDate);
      });
    for (final s in candidates) {
      final i = daysBetween(today, s.payDate);
      if (i < 0 || i >= n) continue;
      final headroom = minFrom(i) - buffer;
      final extra = [s.remaining - s.minPending, headroom].reduce((a, b) => a < b ? a : b);
      if (extra <= 0) continue;
      s.extra = extra;
      for (var k = i; k < n; k++) {
        bal[k] -= extra;
      }
    }
  }

  var minOnly = 0, withPlan = 0;
  for (final s in suggestions) {
    // Henüz kesilmemiş (tahmini) dönemler için ödeme kararı yok; faiz toplamına girmez.
    if (s.estimated) continue;
    minOnly += estimateInterest(s.remaining - s.minPending, s.card, data.settings);
    s.interestIfLeft = estimateInterest(s.leftover, s.card, data.settings);
    withPlan += s.interestIfLeft;
  }

  suggestions.sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return PaymentPlan(
    today: today,
    until: until,
    suggestions: suggestions,
    openingCash: opening.total,
    safetyBuffer: buffer,
    shortfall: shortfall,
    shortfallDate: shortfallDate,
    atRisk: atRisk,
    interestIfMinOnly: minOnly,
    interestWithPlan: withPlan,
    lowestAfterPlan: bal.reduce((a, b) => a < b ? a : b),
  );
}
