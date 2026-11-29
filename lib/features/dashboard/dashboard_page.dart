import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/data_view.dart';
import '../../data/models.dart';
import '../../engine/card_engine.dart';
import '../../engine/dates.dart';
import '../../engine/month_report.dart';
import '../../engine/obligations.dart';
import '../shared/balance_chart.dart';
import '../shared/event_tile.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final today = ref.watch(todayProvider);
        final scenario = ref.watch(scenarioProvider);
        final f = ref.watch(forecastProvider((6, scenario)));
        if (f == null) return const SizedBox();
        final fin = context.fin;
        final ym = YearMonth.of(today);

        if (data.accounts.isEmpty || data.cards.isEmpty) return _Onboarding(data: data);

        // Bu ay: gerçekleşen + ay sonuna kadar beklenen.
        final realized = monthReport(data, ym, today);
        final thisMonth = f.months.first;
        final inMonth = realized.totalIn + thisMonth.inflow;
        final outMonth = realized.totalOut + thisMonth.outflow;

        final weekAll = f.eventsBetween(today, addDays(today, 7)).where((e) => !e.overdue).toList();
        final week = weekAll.where((e) => e.kind != EventKind.pos).toList();
        final weekPos = weekAll.where((e) => e.kind == EventKind.pos).fold<int>(0, (s, e) => s + e.amount);
        final overdue = f.overdue;
        final neg = f.firstNegative;
        final low = f.firstBelowBuffer;

        var cardDebt = 0;
        for (final c in data.cards) {
          final p = projectCard(c, data, today, addDays(today, 45), Scenario.full);
          for (final cp in p.where((cp) => !cp.isEstimate)) {
            cardDebt += cp.remaining;
          }
        }
        final pools = limitPools(data).where((p) => p.ratio != null).toList()..sort((a, b) => b.ratio!.compareTo(a.ratio!));

        return PageBody(
          children: [
            if (f.opening.accountsWithoutSnapshot.isNotEmpty)
              Banner2(
                icon: Icons.info_outline,
                color: fin.warning,
                text:
                    '${f.opening.accountsWithoutSnapshot.map((a) => a.name).join(', ')} için bakiye girilmedi; bugünkü nakit eksik hesaplanır.',
                action: TextButton(onPressed: () => context.go('/ayarlar'), child: const Text('Bakiye gir')),
              ),
            if (overdue.isNotEmpty)
              Banner2(
                icon: Icons.warning_amber_rounded,
                color: fin.expense,
                text: '${overdue.length} gecikmiş ödeme var, toplam ${money(overdue.fold(0, (s, e) => s - e.amount))}.',
                action: TextButton(onPressed: () => context.go('/takvim'), child: const Text('Göster')),
              ),
            if (neg != null)
              Banner2(
                icon: Icons.trending_down,
                color: fin.expense,
                text: '${dateLong(neg.date)} günü kasa ${money(neg.balance)} ile eksiye düşüyor (${scenario.label.toLowerCase()}).',
                action: TextButton(onPressed: () => context.go('/oneri'), child: const Text('Öneri')),
              )
            else if (low != null)
              Banner2(
                icon: Icons.shield_outlined,
                color: fin.warning,
                text:
                    '${dateLong(low.date)} günü bakiye güvenlik nakdinin (${money(f.safetyBuffer)}) altına iniyor: ${money(low.balance)}.',
              ),
            TileGrid(
              children: [
                StatTile(
                  label: 'Bugünkü nakit',
                  value: MoneyText(f.opening.total),
                  icon: Icons.account_balance_wallet_outlined,
                  sub: '${data.accounts.length} hesap toplamı',
                ),
                StatTile(
                  label: '${monthTr(ym)} giren',
                  value: MoneyText(inMonth),
                  sub: 'Gerçekleşen ${moneyShort(realized.totalIn)} + beklenen ${moneyShort(thisMonth.inflow)}',
                  icon: Icons.south_west,
                  color: fin.income,
                ),
                StatTile(
                  label: '${monthTr(ym)} çıkan',
                  value: MoneyText(outMonth),
                  sub: 'Gerçekleşen ${moneyShort(realized.totalOut)} + beklenen ${moneyShort(thisMonth.outflow)}',
                  icon: Icons.north_east,
                  color: fin.expense,
                ),
                StatTile(
                  label: 'Ay sonu beklenen bakiye',
                  value: MoneyText(thisMonth.endBalance),
                  sub: 'Bu ay net ${inMonth - outMonth >= 0 ? '+' : '−'}${moneyShort((inMonth - outMonth).abs())}',
                  icon: Icons.event_available_outlined,
                  color: thisMonth.endBalance < 0 ? fin.expense : null,
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final s in Scenario.values)
                  ChoiceChip(label: Text(s.label), selected: scenario == s, onSelected: (_) => ref.read(scenarioProvider.notifier).set(s)),
              ],
            ),
            LayoutBuilder(
              builder: (context, c) {
                final chart = SectionCard(
                  title: '90 günlük nakit',
                  trailing: TextButton(onPressed: () => context.go('/tahmin'), child: const Text('Ayrıntılı tahmin')),
                  child: BalanceChart(forecast: f, days: 90, height: 220),
                );
                final upcoming = SectionCard(
                  title: 'Önümüzdeki 7 gün',
                  trailing: TextButton(onPressed: () => context.go('/takvim'), child: const Text('Takvim')),
                  child: Column(
                    children: [
                      if (week.isEmpty) const Align(alignment: Alignment.centerLeft, child: Text('7 gün içinde ödeme yok.')),
                      for (final e in week.take(12)) EventTile(event: e, dense: true),
                      if (weekPos != 0)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          leading: const Icon(Icons.point_of_sale),
                          title: const Text('POS tahsilatları (7 gün toplamı)'),
                          trailing: MoneyText(weekPos, signed: true, colored: true, style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                    ],
                  ),
                );
                if (c.maxWidth < 900) return Column(children: [chart, const SizedBox(height: 16), upcoming]);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: chart),
                    const SizedBox(width: 16),
                    Expanded(flex: 2, child: upcoming),
                  ],
                );
              },
            ),
            TileGrid(
              children: [
                StatTile(
                  label: 'Girilen ekstrelerde kalan kart borcu',
                  value: MoneyText(cardDebt),
                  icon: Icons.credit_card,
                  sub: '${data.cards.where((c) => c.active).length} aktif kart',
                ),
                StatTile(
                  label: 'En dolu limit',
                  value: Text(pools.isEmpty ? '—' : percent(pools.first.ratio!, digits: 0)),
                  sub: pools.isEmpty ? 'Limit girilmedi' : pools.first.label,
                  icon: Icons.speed,
                  color: pools.isNotEmpty && pools.first.ratio! > 0.9 ? fin.expense : null,
                ),
                StatTile(
                  label: '6 ayın en düşük bakiyesi',
                  value: MoneyText(f.lowest.balance),
                  sub: dateLong(f.lowest.date),
                  icon: Icons.south,
                  color: f.lowest.balance < 0 ? fin.expense : null,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Onboarding extends StatelessWidget {
  const _Onboarding({required this.data});

  final FinanceData data;

  @override
  Widget build(BuildContext context) {
    final steps = [
      ('Firma hesabını ve bugünkü bakiyesini ekleyin', data.accounts.isNotEmpty && data.snapshots.isNotEmpty, '/ayarlar'),
      ('Kartların bankalarını ekleyin (ortak limit varsa onunla)', data.banks.isNotEmpty, '/ayarlar'),
      ('Kredi kartlarını kesim / son ödeme günleriyle ekleyin', data.cards.isNotEmpty, '/kartlar'),
      ('Son ekstreleri girin (Kartlar > Toplu ekstre girişi)', data.statements.isNotEmpty, '/kartlar'),
      ('Krediyi ekleyin', data.loans.isNotEmpty, '/kredi'),
      ('POS cihazını ve satış türlerini ekleyin', data.posPlans.isNotEmpty, '/pos'),
      ('Kira, maaş, SGK gibi düzenli giderleri ekleyin', data.recurring.isNotEmpty, '/hareketler'),
    ];
    return PageBody(
      maxWidth: 720,
      children: [
        Text('Başlayalım', style: Theme.of(context).textTheme.headlineSmall),
        const Text('Program, aşağıdaki bilgilerle günlük nakit akışınızı ve kart ödemelerinizi hesaplar.'),
        SectionCard(
          child: Column(
            children: [
              for (final (i, s) in steps.indexed)
                ListTile(
                  leading: CircleAvatar(radius: 14, child: s.$2 ? const Icon(Icons.check, size: 16) : Text('${i + 1}')),
                  title: Text(s.$1, style: TextStyle(decoration: s.$2 ? TextDecoration.lineThrough : null)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go(s.$3),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
