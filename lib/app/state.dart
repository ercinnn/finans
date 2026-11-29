import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../engine/card_engine.dart';
import '../engine/dates.dart';
import '../engine/forecast.dart';
import '../engine/payment_planner.dart';
import '../services/notifications/notification_service.dart';

/// main.dart'ta demo ya da Supabase deposuyla override edilir.
final repositoryProvider = Provider<FinanceRepository>((ref) => throw UnimplementedError('repositoryProvider'));

/// Bugünün tarihi. Uygulama öne gelince yenilenir (gece yarısını geçen oturumlar için).
final todayProvider = NotifierProvider<TodayNotifier, DateTime>(TodayNotifier.new);

class TodayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => todayDate();

  void refresh() {
    final t = todayDate();
    if (t != state) state = t;
  }
}

final financeProvider = AsyncNotifierProvider<FinanceNotifier, FinanceData>(FinanceNotifier.new);

class FinanceNotifier extends AsyncNotifier<FinanceData> {
  FinanceRepository get _repo => ref.read(repositoryProvider);

  @override
  Future<FinanceData> build() async {
    final repo = ref.watch(repositoryProvider);
    var data = await repo.loadAll();
    if (data.categories.isEmpty && data.accounts.isEmpty && data.cards.isEmpty) {
      // İlk giriş: boş hesaba varsayılan kategoriler.
      await repo.upsert(Tables.categories, [for (final c in defaultCategories()) c.toJson()]);
      data = await repo.loadAll();
    }
    _afterLoad(data);
    return data;
  }

  Future<void> reload() async {
    final data = await _repo.loadAll();
    state = AsyncData(data);
    _afterLoad(data);
  }

  void _afterLoad(FinanceData data) {
    // Hatırlatmalar en son veriye göre yeniden kurulur (yalnız mobilde etkili).
    ref.read(notificationServiceProvider).resync(data, todayDate()).ignore();
  }

  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {
    await _repo.upsert(table, rows);
    await reload();
  }

  Future<void> upsertOne(String table, Map<String, dynamic> row) => upsert(table, [row]);

  /// Birden çok tabloya sırayla yazar (sıra FK bağımlılığına uygun verilmeli), sonra bir kez yükler.
  Future<void> upsertAll(List<(String, Map<String, dynamic>)> rows) async {
    for (final (table, row) in rows) {
      await _repo.upsert(table, [row]);
    }
    await reload();
  }

  Future<void> delete(String table, String id) async {
    await _repo.delete(table, id);
    await reload();
  }

  Future<void> saveSettings(AppSettings settings) async {
    await _repo.saveSettings(settings);
    await reload();
  }
}

/// Senaryo seçimi (Tahmin ekranı ve özet).
final scenarioProvider = NotifierProvider<ScenarioNotifier, Scenario>(ScenarioNotifier.new);

class ScenarioNotifier extends Notifier<Scenario> {
  @override
  Scenario build() => Scenario.full;

  void set(Scenario s) => state = s;
}

/// (ay sayısı, senaryo) için tahmin. Veri yüklenmediyse null.
final forecastProvider = Provider.family<Forecast?, (int, Scenario)>((ref, args) {
  final data = ref.watch(financeProvider).value;
  if (data == null) return null;
  final today = ref.watch(todayProvider);
  return runForecast(data, today: today, months: args.$1, scenario: args.$2);
});

final paymentPlanProvider = Provider<PaymentPlan?>((ref) {
  final data = ref.watch(financeProvider).value;
  if (data == null) return null;
  return planPayments(data, today: ref.watch(todayProvider));
});

List<Category> defaultCategories() {
  const uuid = Uuid();
  return [
    for (final n in [
      'Kira',
      'Maaş',
      'SGK',
      'Vergi',
      'Elektrik / Su / Doğalgaz',
      'Tedarikçi',
      'Muhasebe',
      'Yazılım / Abonelik',
      'Diğer gider',
    ])
      Category(id: uuid.v4(), name: n, direction: Direction.expense),
    for (final n in ['Havale / EFT tahsilat', 'Diğer gelir']) Category(id: uuid.v4(), name: n, direction: Direction.income),
  ];
}
