import 'package:finans/data/demo_repository.dart';
import 'package:finans/data/models.dart';
import 'package:finans/data/repository.dart';
import 'package:finans/engine/card_engine.dart';
import 'package:finans/engine/dates.dart';
import 'package:finans/engine/forecast.dart';
import 'package:finans/engine/payment_planner.dart';
import 'package:finans/services/notifications/reminder_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  final today = ymd(2026, 11, 28);

  test('demo verisi yüklenir, tüm hesaplar çalışır', () async {
    final repo = DemoFinanceRepository(today: today);
    final data = await repo.loadAll();
    expect(data.cards.length, 18);
    expect(data.loans.single.installmentCount, 24);
    expect(data.posSales, isNotEmpty);

    for (final s in Scenario.values) {
      final f = runForecast(data, today: today, months: 12, scenario: s);
      expect(f.days.first.date, today);
      expect(f.days.last.date, ymd(2027, 10, 31));
    }
    final plan = planPayments(data, today: today);
    expect(plan.suggestions, isNotEmpty);
    expect(buildReminderPlan(data, today), isNotEmpty);
  });

  test('JSON gidiş-dönüş: yazılan satır aynı modele döner', () async {
    final repo = DemoFinanceRepository(today: today);
    final before = await repo.loadAll();
    final card = before.cards.first;
    await repo.upsert(Tables.cards, [card.toJson()]);
    final again = (await repo.loadAll()).card(card.id)!;
    expect(again.toJson(), card.toJson());

    final tx = Txn(
      id: 'x',
      date: today,
      accountId: before.accounts.first.id,
      direction: Direction.expense,
      amount: 12345,
      recurringId: 'r',
      recurringPeriod: const YearMonth(2026, 11),
      createdAt: DateTime.utc(2026, 11, 28, 10),
    );
    await repo.upsert(Tables.transactions, [tx.toJson()]);
    final back = (await repo.loadAll()).transactions.firstWhere((t) => t.id == 'x');
    expect(back.toJson(), tx.toJson());
  });

  test('hatırlatma: gün başına tek bildirim, önceden ve aynı gün', () {
    final card = CreditCard(id: 'c', bankId: 'b', name: 'Kart', statementDay: 5, dueDay: 15);
    final s = CardStatement(
      id: 's',
      cardId: 'c',
      period: const YearMonth(2026, 12),
      statementDate: ymd(2026, 12, 5),
      dueDate: ymd(2026, 12, 15),
      totalAmount: 100000,
      minAmount: 20000,
    );
    final data = FinanceData(
      settings: const AppSettings(reminderDaysBefore: 3),
      accounts: const [Account(id: 'a', name: 'A')],
      banks: const [Bank(id: 'b', name: 'B')],
      cards: [card],
      statements: [s],
    );
    final plan = buildReminderPlan(data, ymd(2026, 12, 6));
    final byDate = {for (final r in plan) r.date: r};
    expect(byDate[ymd(2026, 12, 12)]!.upcoming.single, contains('₺200,00'));
    expect(byDate[ymd(2026, 12, 15)]!.dueToday.single, contains('Kart'));
    // Ocak ekstresi girilmediği için kesimin ertesi günü hatırlatılır.
    expect(byDate[ymd(2027, 1, 6)]!.enterStatement, isNotEmpty);
  });
}
