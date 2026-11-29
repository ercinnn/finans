import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/forms.dart';
import '../../data/models.dart';
import '../../engine/card_engine.dart';
import '../../engine/dates.dart';
import '../shared/pay_dialog.dart';
import 'card_forms.dart';

/// Kartın sıradaki (son ödemesi bugün veya sonra olan ilk) dönemi.
CardPeriod? nextPeriod(CreditCard c, FinanceData data, DateTime today) {
  final list = projectCard(c, data, today, addDays(today, 70), Scenario.full);
  return list.isEmpty ? null : list.first;
}

/// Yeni kart formu; kart kaydedilirse ardından limit/ekstre/durum formu açılır.
Future<void> addCardWithStatus(BuildContext context) async {
  final id = newId();
  final saved = await showFormSheet<bool>(context, CardForm(newCardId: id));
  if (saved == true && context.mounted) await showFormSheet(context, CardStatusForm(cardId: id));
}

class CardsPage extends StatelessWidget {
  const CardsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final today = ref.watch(todayProvider);
        final fin = context.fin;
        final rows = [for (final c in data.cards) (c, nextPeriod(c, data, today))]
          ..sort((a, b) {
            if (a.$1.active != b.$1.active) return a.$1.active ? -1 : 1;
            final da = a.$2?.dueDate, db = b.$2?.dueDate;
            if (da == null || db == null) return da == null ? 1 : -1;
            return da.compareTo(db);
          });

        var entered = 0, enteredMin = 0, estimated = 0, missing = 0;
        for (final (_, p) in rows) {
          if (p == null) continue;
          if (p.isEstimate) {
            estimated += p.total;
            if (!p.statementDate.isAfter(today)) missing++;
          } else {
            entered += p.remaining;
            enteredMin += p.minPending;
          }
        }
        final pools = limitPools(data);

        final actions = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.playlist_add),
              label: const Text('Toplu ekstre girişi'),
              onPressed: data.cards.isEmpty ? null : () => showFormSheet(context, const BulkStatementForm()),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_card),
              label: const Text('Kart ekle'),
              onPressed: () => addCardWithStatus(context),
            ),
          ],
        );

        if (data.cards.isEmpty) {
          return EmptyState(
            icon: Icons.credit_card_outlined,
            title: 'Henüz kart yok',
            message: 'Kartlarınızı kesim ve son ödeme günleriyle ekleyin. Bankaları önce Ayarlar ekranından tanımlayın.',
            action: actions,
          );
        }

        return PageBody(
          children: [
            TileGrid(
              children: [
                StatTile(
                  label: 'Girilen ekstrelerde kalan',
                  value: MoneyText(entered),
                  sub: 'Asgari kalan ${money(enteredMin)}',
                  icon: Icons.receipt_long_outlined,
                ),
                StatTile(
                  label: 'Girilmemiş dönemler (tahmini)',
                  value: MoneyText(estimated, estimated: true),
                  sub: missing > 0 ? '$missing kartın kesilmiş ekstresi girilmedi' : 'Kesilmiş ekstrelerin hepsi girildi',
                  icon: Icons.pending_actions_outlined,
                  color: missing > 0 ? fin.warning : null,
                ),
                StatTile(label: 'Aktif kart', value: Text('${data.cards.where((c) => c.active).length}'), icon: Icons.credit_card),
              ],
            ),
            actions,
            SectionCard(
              title: 'Kartlar · sıradaki son ödemeye göre',
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
              child: isWide(context) ? _CardTable(rows: rows, data: data, today: today) : _CardList(rows: rows, data: data, today: today),
            ),
            if (pools.isNotEmpty)
              SectionCard(
                title: 'Limit kullanımı (yaklaşık)',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Kartın durumuna kullanılabilir limit girildiyse bankanın değeri kullanılır. Girilmediyse son ekstrenin ödenmemiş kısmı + '
                      'henüz ekstreye yansımamış taksitlerden yaklaşık hesaplanır; bu durumda gerçek kullanım daha yüksek olabilir.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    for (final p in pools) _PoolRow(pool: p),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PoolRow extends StatelessWidget {
  const _PoolRow({required this.pool});

  final LimitPool pool;

  @override
  Widget build(BuildContext context) {
    final fin = context.fin;
    final r = pool.ratio;
    final color = r == null ? fin.estimate : (r > 0.9 ? fin.expense : (r > 0.7 ? fin.warning : fin.income));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: pool.label,
                    children: [
                      TextSpan(
                        text: pool.asOf == null ? '  · yaklaşık' : '  · bankadan ${dateShort(pool.asOf!)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                pool.limit == null ? '${money(pool.used)} · limit girilmedi' : '${money(pool.used)} / ${money(pool.limit!)}',
                style: tabular,
              ),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: (r ?? 0).clamp(0, 1).toDouble(),
            color: color,
            backgroundColor: color.withValues(alpha: 0.15),
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
          ),
        ],
      ),
    );
  }
}

Widget _status(BuildContext context, CardPeriod? p, DateTime today) {
  final fin = context.fin;
  if (p == null) return const Text('—');
  if (!p.isEstimate && p.remaining == 0) return Tag('Ödendi', color: fin.income);
  if (p.isEstimate && !p.statementDate.isAfter(today)) return Tag('Ekstre girilmedi', color: fin.warning);
  if (p.isEstimate) return Tag('Kesim ${dateShort(p.statementDate)}', color: fin.estimate);
  final days = daysBetween(today, p.dueDate);
  if (days <= 3) return Tag(days == 0 ? 'Bugün' : '$days gün', color: fin.expense);
  return Tag('$days gün');
}

class _CardTable extends StatelessWidget {
  const _CardTable({required this.rows, required this.data, required this.today});

  final List<(CreditCard, CardPeriod?)> rows;
  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columnSpacing: 20,
        columns: const [
          DataColumn(label: Text('Kart')),
          DataColumn(label: Text('Banka')),
          DataColumn(label: Text('Kesim / Son öd.')),
          DataColumn(label: Text('Sıradaki son ödeme')),
          DataColumn(label: Text('Dönem borcu'), numeric: true),
          DataColumn(label: Text('Asgari'), numeric: true),
          DataColumn(label: Text('Ödenen'), numeric: true),
          DataColumn(label: Text('Kalan'), numeric: true),
          DataColumn(label: Text('Kullanılabilir limit'), numeric: true),
          DataColumn(label: Text('Toplam kalan borç'), numeric: true),
          DataColumn(label: Text('Faiz/ay'), numeric: true),
          DataColumn(label: Text('Durum')),
        ],
        rows: [
          for (final (c, p) in rows)
            for (final snap in [latestCardSnapshot(c.id, data)])
              DataRow(
                onSelectChanged: (_) => context.go('/kartlar/${c.id}'),
                cells: [
                  DataCell(Text(c.label + (c.active ? '' : ' (pasif)'))),
                  DataCell(Text(data.bank(c.bankId)?.name ?? '')),
                  DataCell(Text('${c.statementDay} / ${c.dueDay}')),
                  DataCell(Text(p == null ? '—' : dateTr(p.dueDate))),
                  DataCell(p == null ? const Text('—') : MoneyText(p.total, estimated: p.isEstimate)),
                  DataCell(p == null ? const Text('—') : MoneyText(p.min, estimated: p.isEstimate)),
                  DataCell(p == null ? const Text('—') : MoneyText(p.paid)),
                  DataCell(
                    p == null
                        ? const Text('—')
                        : MoneyText(
                            p.remaining,
                            estimated: p.isEstimate,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                  ),
                  DataCell(snap?.availableLimit == null ? const Text('—') : MoneyText(snap!.availableLimit!)),
                  DataCell(snap?.totalDebt == null ? const Text('—') : MoneyText(snap!.totalDebt!)),
                  DataCell(Text(percent(c.monthlyInterestRate))),
                  DataCell(_status(context, p, today)),
                ],
              ),
        ],
      ),
    );
  }
}

class _CardList extends StatelessWidget {
  const _CardList({required this.rows, required this.data, required this.today});

  final List<(CreditCard, CardPeriod?)> rows;
  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (c, p) in rows)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            onTap: () => context.go('/kartlar/${c.id}'),
            title: Text(c.label + (c.active ? '' : ' (pasif)')),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(p == null ? data.bank(c.bankId)?.name ?? '' : 'Son ödeme ${dateTr(p.dueDate)}'),
                  _status(context, p, today),
                ],
              ),
            ),
            trailing: p == null
                ? null
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      MoneyText(
                        p.remaining,
                        estimated: p.isEstimate,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text('asgari ${money(p.minPending)}', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
          ),
      ],
    );
  }
}
