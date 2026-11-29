import '../../core/utils/format.dart';
import '../../data/models.dart';
import '../../engine/card_engine.dart';
import '../../engine/dates.dart';
import '../../engine/obligations.dart';

/// Bir güne düşen tek bildirim (o günün tüm hatırlatmaları tek mesajda).
class DailyReminder {
  DailyReminder(this.date);

  final DateTime date;
  final List<String> dueToday = [];
  final List<String> upcoming = [];
  final List<String> enterStatement = [];

  String get title {
    if (dueToday.isNotEmpty) return 'Bugün ${dueToday.length} ödeme var';
    if (upcoming.isNotEmpty) return 'Yaklaşan ${upcoming.length} ödeme';
    return 'Ekstre girişi bekleniyor';
  }

  String get body => [...dueToday, ...upcoming, ...enterStatement].join('\n');
}

/// [today]'den itibaren [days] gün için günlük hatırlatma listesi:
/// - son ödeme gününden [AppSettings.reminderDaysBefore] gün önce ve aynı gün,
/// - gecikmiş kalemler bugün,
/// - hesap kesiminin ertesi günü, girilmemiş ekstre için "ekstreyi girin".
List<DailyReminder> buildReminderPlan(FinanceData data, DateTime today, {int days = 60}) {
  final until = addDays(today, days);
  final before = data.settings.reminderDaysBefore;
  final byDay = <DateTime, DailyReminder>{};
  DailyReminder at(DateTime d) => byDay[d] ??= DailyReminder(d);

  final events = buildEvents(data, today: today, until: until, scenario: Scenario.minimum, includeEstimatedPos: false);
  for (final e in events) {
    if (e.amount >= 0) continue;
    final what = '${e.title}: ${money(-e.amount)}${e.kind == EventKind.card ? ' (asgari)' : ''}';
    if (e.overdue) {
      at(today).dueToday.add('GECİKMİŞ · $what');
      continue;
    }
    if (e.estimated) continue; // tahmini ekstreler için "ekstreyi girin" hatırlatılır
    at(e.date).dueToday.add(what);
    if (before > 0) {
      final early = addDays(e.date, -before);
      if (!early.isBefore(today)) at(early).upcoming.add('${dateShort(e.date)} · $what');
    }
  }

  for (final card in data.cards.where((c) => c.active)) {
    for (final cp in projectCard(card, data, today, addDays(until, 40), Scenario.full)) {
      if (!cp.isEstimate) continue;
      final d = addDays(cp.statementDate, 1);
      if (d.isBefore(today) || d.isAfter(until)) continue;
      at(d).enterStatement.add('${card.label} ekstresi kesildi, tutarı girin');
    }
  }

  return byDay.values.toList()..sort((a, b) => a.date.compareTo(b.date));
}
