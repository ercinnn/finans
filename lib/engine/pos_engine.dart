/// POS tahsilatı: komisyon sonrası net tutar, hesaba geçiş tarihleri ve
/// gelecek satış tahmini. SAF DART.
library;

import '../data/models.dart';
import 'dates.dart';

int posCommission(int gross, double rate) => (gross * rate).round();

int posNet(int gross, double rate) => gross - posCommission(gross, rate);

/// Bir hesaba geçiş.
class PosPayout {
  const PosPayout({
    required this.date,
    required this.amount,
    required this.terminalId,
    required this.accountId,
    required this.estimated,
    this.saleId,
    this.part = 1,
    this.parts = 1,
  });

  final DateTime date;
  final int amount;
  final String terminalId;
  final String accountId;
  final bool estimated;
  final String? saleId;
  final int part;
  final int parts;
}

/// Satışın net tutarının hangi tarihlerde hesaba geçeceği.
/// Toplu: satış + bloke gün. Aylık: ilk parça satış + bloke, sonrakiler 30'ar gün arayla.
List<(DateTime, int)> payoutSchedule({
  required DateTime saleDate,
  required int gross,
  required double commissionRate,
  required int blockDays,
  required int installments,
  required PayoutMode mode,
}) {
  final net = posNet(gross, commissionRate);
  if (mode == PayoutMode.lump || installments <= 1) {
    return [(addDays(saleDate, blockDays), net)];
  }
  final base = net ~/ installments;
  return [
    for (var k = 0; k < installments; k++)
      (addDays(saleDate, blockDays + 30 * k), k == installments - 1 ? net - base * (installments - 1) : base),
  ];
}

/// Girilmiş satışların tüm hesaba geçişleri.
List<PosPayout> actualPayouts(FinanceData data) {
  final out = <PosPayout>[];
  for (final s in data.posSales) {
    final plan = data.posPlan(s.planId);
    final terminal = plan == null ? null : data.terminal(plan.terminalId);
    final accountId = terminal?.accountId ?? data.defaultAccountId;
    if (accountId == null) continue;
    final sched = payoutSchedule(
      saleDate: s.saleDate,
      gross: s.grossAmount,
      commissionRate: s.commissionRate,
      blockDays: s.blockDays,
      installments: s.installments,
      mode: s.payoutMode,
    );
    for (var i = 0; i < sched.length; i++) {
      out.add(
        PosPayout(
          date: sched[i].$1,
          amount: sched[i].$2,
          terminalId: terminal?.id ?? '',
          accountId: accountId,
          estimated: false,
          saleId: s.id,
          part: i + 1,
          parts: sched.length,
        ),
      );
    }
  }
  return out;
}

/// Geçmiş satışlardan çıkarılan günlük brüt satış ortalaması (plan bazında).
class PosRunRate {
  const PosRunRate({required this.dailyByPlan, required this.observedDays});

  final Map<String, double> dailyByPlan;
  final int observedDays;

  double get daily => dailyByPlan.values.fold(0.0, (a, b) => a + b);
  bool get reliable => observedDays >= 7;
}

/// Son 90 günün (bugün hariç) ortalaması. Gözlem süresi ilk satıştan başlar,
/// böylece programa yeni başlanınca ortalama sıfırlarla sulanmaz.
PosRunRate posRunRate(FinanceData data, DateTime today) {
  final from = addDays(today, -90);
  DateTime? first;
  final sums = <String, int>{};
  for (final s in data.posSales) {
    if (s.saleDate.isBefore(from) || !s.saleDate.isBefore(today)) continue;
    if (first == null || s.saleDate.isBefore(first)) first = s.saleDate;
    sums[s.planId] = (sums[s.planId] ?? 0) + s.grossAmount;
  }
  if (first == null) return const PosRunRate(dailyByPlan: {}, observedDays: 0);
  final days = daysBetween(first, today);
  return PosRunRate(dailyByPlan: {for (final e in sums.entries) e.key: e.value / days}, observedDays: days);
}

int actualGrossInMonth(FinanceData data, YearMonth ym, {DateTime? before}) {
  var sum = 0;
  for (final s in data.posSales) {
    if (!ym.contains(s.saleDate)) continue;
    if (before != null && !s.saleDate.isBefore(before)) continue;
    sum += s.grossAmount;
  }
  return sum;
}

/// Gelecek satışlardan doğacak tahmini hesaba geçişler ([until]'e kadar).
///
/// Günlük brüt: o ay için hedef girilmişse (hedef - gerçekleşen) / kalan gün,
/// yoksa son 90 gün ortalaması. Plan dağılımı geçmiş satış karmasından gelir.
/// Sonuç ihtiyat payı kadar düşürülür.
List<PosPayout> estimatedPayouts(FinanceData data, DateTime today, DateTime until) {
  final rate = posRunRate(data, today);
  final activePlans = data.posPlans.where((p) => data.terminal(p.terminalId)?.active ?? false).toList();
  if (activePlans.isEmpty) return const [];

  // Plan karması: geçmişten; geçmiş yoksa tek çekim olan ilk plan.
  final Map<String, double> mix;
  if (rate.daily > 0) {
    mix = {for (final e in rate.dailyByPlan.entries) e.key: e.value / rate.daily};
  } else {
    final sorted = [...activePlans]..sort((a, b) => a.installments.compareTo(b.installments));
    mix = {sorted.first.id: 1.0};
  }

  final hasSaleToday = data.posSales.any((s) => sameDay(s.saleDate, today));
  final start = hasSaleToday ? addDays(today, 1) : today;
  final keep = 1 - data.settings.posPrudence.clamp(0.0, 1.0);
  final targets = {for (final t in data.posTargets) t.period: t.grossAmount};

  final out = <PosPayout>[];
  for (var d = start; !d.isAfter(until); d = addDays(d, 1)) {
    final ym = YearMonth.of(d);
    double daily;
    final target = targets[ym];
    if (target != null) {
      final monthStart = ym.contains(start) ? start : ym.first;
      final remainingDays = daysBetween(monthStart, ym.last) + 1;
      final done = actualGrossInMonth(data, ym);
      daily = ((target - done) / remainingDays).clamp(0, double.infinity).toDouble();
    } else {
      if (!rate.reliable) continue;
      daily = rate.daily;
    }
    daily *= keep;
    if (daily <= 0) continue;

    for (final e in mix.entries) {
      final plan = data.posPlan(e.key);
      if (plan == null) continue;
      final terminal = data.terminal(plan.terminalId);
      if (terminal == null || !terminal.active) continue;
      final gross = (daily * e.value).round();
      if (gross <= 0) continue;
      final sched = payoutSchedule(
        saleDate: d,
        gross: gross,
        commissionRate: plan.commissionRate,
        blockDays: plan.blockDays,
        installments: plan.installments,
        mode: plan.payoutMode,
      );
      for (final (date, amount) in sched) {
        if (date.isAfter(until)) continue;
        out.add(PosPayout(date: date, amount: amount, terminalId: terminal.id, accountId: terminal.accountId, estimated: true));
      }
    }
  }
  return out;
}
