import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/data_view.dart';
import '../../engine/card_engine.dart';
import '../../engine/dates.dart';
import '../../engine/obligations.dart';
import '../shared/balance_chart.dart';
import '../shared/event_tile.dart';

class ForecastPage extends ConsumerStatefulWidget {
  const ForecastPage({super.key});

  @override
  ConsumerState<ForecastPage> createState() => _ForecastPageState();
}

class _ForecastPageState extends ConsumerState<ForecastPage> {
  int _months = 6;

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final scenario = ref.watch(scenarioProvider);
        final f = ref.watch(forecastProvider((_months, scenario)));
        if (f == null) return const SizedBox();
        final fin = context.fin;
        final neg = f.firstNegative;

        // Ay × tür kırılımı
        final byMonthKind = <YearMonth, Map<EventKind, int>>{};
        for (final e in f.events) {
          final m = byMonthKind[YearMonth.of(e.date)] ??= {};
          m[e.kind] = (m[e.kind] ?? 0) + e.amount;
        }

        return PageBody(
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 3, label: Text('3 ay')),
                    ButtonSegment(value: 6, label: Text('6 ay')),
                    ButtonSegment(value: 12, label: Text('12 ay')),
                  ],
                  selected: {_months},
                  onSelectionChanged: (s) => setState(() => _months = s.first),
                ),
                for (final s in Scenario.values)
                  ChoiceChip(label: Text(s.label), selected: scenario == s, onSelected: (_) => ref.read(scenarioProvider.notifier).set(s)),
              ],
            ),
            TileGrid(
              children: [
                StatTile(label: 'Bugünkü nakit', value: MoneyText(f.opening.total)),
                StatTile(
                  label: 'İlk eksi gün',
                  value: Text(neg == null ? 'Yok' : dateTr(neg.date)),
                  sub: neg == null ? '$_months ay boyunca kasa artıda' : 'O gün ${money(neg.balance)}',
                  color: neg == null ? fin.income : fin.expense,
                ),
                StatTile(
                  label: 'En düşük bakiye',
                  value: MoneyText(f.lowest.balance),
                  sub: dateLong(f.lowest.date),
                  color: f.lowest.balance < f.safetyBuffer ? fin.warning : null,
                ),
                StatTile(label: 'Dönem sonu bakiye', value: MoneyText(f.days.last.balance), sub: dateTr(f.days.last.date)),
              ],
            ),
            SectionCard(
              title: 'Günlük bakiye',
              child: BalanceChart(forecast: f, height: 300),
            ),
            SectionCard(
              title: 'Aylık özet',
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 18,
                  columns: const [
                    DataColumn(label: Text('Ay')),
                    DataColumn(label: Text('POS (net)'), numeric: true),
                    DataColumn(label: Text('Diğer giriş'), numeric: true),
                    DataColumn(label: Text('Kartlar'), numeric: true),
                    DataColumn(label: Text('Kredi'), numeric: true),
                    DataColumn(label: Text('Düzenli + planlı'), numeric: true),
                    DataColumn(label: Text('Net'), numeric: true),
                    DataColumn(label: Text('Tahmini payı'), numeric: true),
                    DataColumn(label: Text('Ay sonu'), numeric: true),
                    DataColumn(label: Text('En düşük'), numeric: true),
                  ],
                  rows: [
                    for (final m in f.months)
                      () {
                        final k = byMonthKind[m.month] ?? const {};
                        int sumIn(EventKind kind) => f.events
                            .where((e) => e.kind == kind && e.amount > 0 && YearMonth.of(e.date) == m.month)
                            .fold(0, (s, e) => s + e.amount);
                        int sumOut(List<EventKind> kinds) => f.events
                            .where((e) => kinds.contains(e.kind) && e.amount < 0 && YearMonth.of(e.date) == m.month)
                            .fold(0, (s, e) => s + e.amount);
                        final pos = k[EventKind.pos] ?? 0;
                        final otherIn = sumIn(EventKind.recurring) + sumIn(EventKind.planned);
                        return DataRow(
                          cells: [
                            DataCell(Text(monthShort(m.month))),
                            DataCell(MoneyText(pos, short: true)),
                            DataCell(MoneyText(otherIn, short: true)),
                            DataCell(MoneyText(sumOut([EventKind.card]), short: true)),
                            DataCell(MoneyText(sumOut([EventKind.loan]), short: true)),
                            DataCell(MoneyText(sumOut([EventKind.recurring, EventKind.planned]), short: true)),
                            DataCell(
                              MoneyText(
                                m.net,
                                short: true,
                                signed: true,
                                colored: true,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            DataCell(
                              Text(
                                m.inflow + m.outflow == 0
                                    ? '—'
                                    : percent((m.inEstimated + m.outEstimated) / (m.inflow + m.outflow), digits: 0),
                              ),
                            ),
                            DataCell(MoneyText(m.endBalance, short: true, style: TextStyle(color: m.endBalance < 0 ? fin.expense : null))),
                            DataCell(MoneyText(m.minBalance, short: true, style: TextStyle(color: m.minBalance < 0 ? fin.expense : null))),
                          ],
                        );
                      }(),
                  ],
                ),
              ),
            ),
            SectionCard(
              title: 'Kalemler',
              child: Column(
                children: [
                  for (final m in f.months)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(monthTr(m.month)),
                      subtitle: Text('Giren ${moneyShort(m.inflow)} · çıkan ${moneyShort(m.outflow)}'),
                      children: [
                        for (final e in f.events.where((e) => YearMonth.of(e.date) == m.month && e.kind != EventKind.pos))
                          EventTile(event: e, dense: true),
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          leading: const Icon(Icons.point_of_sale, size: 18),
                          title: const Text('POS tahsilatları (toplam)'),
                          trailing: MoneyText(byMonthKind[m.month]?[EventKind.pos] ?? 0, colored: true),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Text(
              'Varsayımlar: POS tahmini son 90 günün ortalaması (veya girdiğiniz aylık tahmin) eksi ${percent(data.settings.posPrudence, digits: 0)} ihtiyat payıdır. '
              'Girilmemiş ekstreler; taksitler, kartla ödenen düzenli giderler, kartın beklenen aylık harcaması ve devreden borç faiziyle tahmin edilir. '
              'Gecikmiş kalemler bugün ödenecekmiş gibi gösterilir. Hafta sonuna düşen kart son ödemeleri pazartesiye kaydırılır; resmi tatiller hesaba katılmaz.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    );
  }
}
