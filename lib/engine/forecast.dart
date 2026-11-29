/// Günlük nakit akış tahmini ve aylık özet. SAF DART.
library;

import '../data/models.dart';
import 'card_engine.dart';
import 'dates.dart';
import 'obligations.dart';

class DayPoint {
  const DayPoint({required this.date, required this.balance, required this.knownBalance, required this.inflow, required this.outflow});

  final DateTime date;

  /// Tahminler dahil gün sonu bakiyesi.
  final int balance;

  /// Yalnız kesin kalemlerle gün sonu bakiyesi.
  final int knownBalance;
  final int inflow;
  final int outflow;
}

class MonthSummary {
  MonthSummary(this.month);

  final YearMonth month;
  int inKnown = 0;
  int inEstimated = 0;
  int outKnown = 0;
  int outEstimated = 0;
  int endBalance = 0;
  int minBalance = 0;

  int get inflow => inKnown + inEstimated;
  int get outflow => outKnown + outEstimated;
  int get net => inflow - outflow;
}

class Forecast {
  const Forecast({
    required this.today,
    required this.scenario,
    required this.opening,
    required this.events,
    required this.days,
    required this.months,
    required this.safetyBuffer,
  });

  final DateTime today;
  final Scenario scenario;
  final OpeningCash opening;
  final List<CashEvent> events;
  final List<DayPoint> days;
  final List<MonthSummary> months;
  final int safetyBuffer;

  DayPoint? get firstNegative => _first((d) => d.balance < 0);
  DayPoint? get firstBelowBuffer => _first((d) => d.balance < safetyBuffer);

  DayPoint get lowest => days.reduce((a, b) => b.balance < a.balance ? b : a);

  List<CashEvent> get overdue => events.where((e) => e.overdue).toList();

  List<CashEvent> eventsBetween(DateTime from, DateTime to) => events.where((e) => !e.date.isBefore(from) && !e.date.isAfter(to)).toList();

  DayPoint? _first(bool Function(DayPoint) test) {
    for (final d in days) {
      if (test(d)) return d;
    }
    return null;
  }
}

/// Bugünden itibaren [months] ay (bugün dahil, ay sonuna kadar) tahmin.
Forecast runForecast(FinanceData data, {required DateTime today, int months = 6, Scenario scenario = Scenario.full}) {
  final until = YearMonth.of(today).plus(months - 1).last;
  final opening = openingCash(data, today);
  final events = buildEvents(data, today: today, until: until, scenario: scenario);

  final byDay = <DateTime, List<CashEvent>>{};
  for (final e in events) {
    (byDay[e.date] ??= []).add(e);
  }

  final days = <DayPoint>[];
  final monthMap = <YearMonth, MonthSummary>{};
  var bal = opening.total;
  var known = opening.total;
  for (var d = today; !d.isAfter(until); d = addDays(d, 1)) {
    final ms = monthMap[YearMonth.of(d)] ??= (MonthSummary(YearMonth.of(d))..minBalance = bal);
    var inflow = 0, outflow = 0;
    for (final e in byDay[d] ?? const <CashEvent>[]) {
      bal += e.amount;
      if (!e.estimated) known += e.amount;
      if (e.amount > 0) {
        inflow += e.amount;
        e.estimated ? ms.inEstimated += e.amount : ms.inKnown += e.amount;
      } else {
        outflow -= e.amount;
        e.estimated ? ms.outEstimated -= e.amount : ms.outKnown -= e.amount;
      }
    }
    days.add(DayPoint(date: d, balance: bal, knownBalance: known, inflow: inflow, outflow: outflow));
    ms.endBalance = bal;
    if (bal < ms.minBalance) ms.minBalance = bal;
  }

  return Forecast(
    today: today,
    scenario: scenario,
    opening: opening,
    events: events,
    days: days,
    months: monthMap.values.toList()..sort((a, b) => a.month.compareTo(b.month)),
    safetyBuffer: data.settings.safetyBuffer,
  );
}
