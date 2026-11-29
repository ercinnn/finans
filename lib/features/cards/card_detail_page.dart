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

class CardDetailPage extends StatelessWidget {
  const CardDetailPage({super.key, required this.cardId});

  final String cardId;

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final card = data.card(cardId);
        if (card == null) {
          return EmptyState(
            icon: Icons.credit_card_off_outlined,
            title: 'Kart bulunamadı',
            action: TextButton(onPressed: () => context.go('/kartlar'), child: const Text('Kartlara dön')),
          );
        }
        final today = ref.watch(todayProvider);
        final fin = context.fin;
        final bank = data.bank(card.bankId);
        final statements = data.statements.where((s) => s.cardId == card.id).toList()..sort((a, b) => b.period.compareTo(a.period));
        final installments = data.installments.where((i) => i.cardId == card.id).toList()
          ..sort((a, b) => b.lastPeriod.compareTo(a.lastPeriod));
        final until = YearMonth.of(today).plus(6).last;
        final projFull = projectCard(card, data, today, until, Scenario.full);
        final projMin = projectCard(card, data, today, until, Scenario.minimum);
        final cur = YearMonth.of(today);

        return PageBody(
          maxWidth: 1000,
          children: [
            Row(
              children: [
                IconButton(onPressed: () => context.go('/kartlar'), icon: const Icon(Icons.arrow_back), tooltip: 'Kartlar'),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(card.label, style: Theme.of(context).textTheme.titleLarge),
                      Text(
                        '${bank?.name ?? ''} · kesim ${card.statementDay}, son ödeme ${card.dueDay} · '
                        'akdi ${percent(card.monthlyInterestRate)} · asgari ${percent(card.minPaymentRate, digits: 0)} · '
                        '${card.ownLimit != null ? 'limit ${money(card.ownLimit!)}' : (bank?.sharedLimit != null ? 'ortak limit' : 'limit girilmedi')}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Düzenle'),
                  onPressed: () => showFormSheet(context, CardForm(card: card)),
                ),
              ],
            ),
            SectionCard(
              title: 'Güncel durum',
              trailing: FilledButton.tonalIcon(
                icon: const Icon(Icons.edit_note),
                label: const Text('Durum gir'),
                onPressed: () => showFormSheet(context, CardStatusForm(cardId: card.id)),
              ),
              child: _StatusGrid(card: card, data: data, today: today),
            ),
            SectionCard(
              title: 'Önümüzdeki dönemler',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 18,
                  columns: const [
                    DataColumn(label: Text('Dönem')),
                    DataColumn(label: Text('Son ödeme')),
                    DataColumn(label: Text('Tam ödenirse'), numeric: true),
                    DataColumn(label: Text('Taksit'), numeric: true),
                    DataColumn(label: Text('Düzenli'), numeric: true),
                    DataColumn(label: Text('Diğer'), numeric: true),
                    DataColumn(label: Text('Hep asgari ödenirse'), numeric: true),
                    DataColumn(label: Text('Devreden + faiz'), numeric: true),
                  ],
                  rows: [
                    for (var i = 0; i < projFull.length; i++)
                      DataRow(
                        cells: [
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(monthShort(projFull[i].period)),
                                if (projFull[i].isEstimate) ...[const SizedBox(width: 6), Tag('Tahmini', color: fin.estimate)],
                              ],
                            ),
                          ),
                          DataCell(Text(dateTr(projFull[i].dueDate))),
                          DataCell(MoneyText(projFull[i].remaining, estimated: projFull[i].isEstimate)),
                          DataCell(projFull[i].isEstimate ? MoneyText(projFull[i].installmentPart) : const Text('—')),
                          DataCell(projFull[i].isEstimate ? MoneyText(projFull[i].recurringPart) : const Text('—')),
                          DataCell(projFull[i].isEstimate ? MoneyText(projFull[i].otherPart) : const Text('—')),
                          DataCell(
                            i < projMin.length ? MoneyText(projMin[i].plannedPayment, estimated: projMin[i].isEstimate) : const Text('—'),
                          ),
                          DataCell(
                            i < projMin.length && projMin[i].isEstimate
                                ? MoneyText(projMin[i].carryIn + projMin[i].interest, colored: false)
                                : const Text('—'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            SectionCard(
              title: 'Ekstreler',
              trailing: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Ekstre gir'),
                onPressed: () => showFormSheet(context, StatementForm(card: card)),
              ),
              child: statements.isEmpty
                  ? const Text('Henüz ekstre girilmedi. Son kesilen ekstrenin tutarını girerek başlayın.')
                  : Column(
                      children: [
                        for (final s in statements)
                          Builder(
                            builder: (context) {
                              final paid = paidForStatement(s.id, data.transactions);
                              final remaining = s.totalAmount - paid;
                              final overdue = remaining > 0 && s.dueDate.isBefore(today);
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                onTap: () => showFormSheet(context, StatementForm(card: card, statement: s)),
                                title: Row(
                                  children: [
                                    Text(monthTr(s.period)),
                                    const SizedBox(width: 8),
                                    if (remaining <= 0) Tag('Ödendi', color: fin.income),
                                    if (overdue && paid < s.minAmount) Tag('Asgari ödenmedi', color: fin.expense),
                                    if (overdue && paid >= s.minAmount) Tag('Bakiye devretti', color: fin.warning),
                                  ],
                                ),
                                subtitle: Text(
                                  'Son ödeme ${dateTr(s.dueDate)} · borç ${money(s.totalAmount)} · asgari ${money(s.minAmount)} · ödenen ${money(paid)}',
                                ),
                                trailing: remaining > 0 && !(overdue && paid >= s.minAmount)
                                    ? FilledButton.tonal(
                                        onPressed: () => openStatementPayDialog(context, card, s, data),
                                        child: const Text('Öde'),
                                      )
                                    : null,
                              );
                            },
                          ),
                      ],
                    ),
            ),
            SectionCard(
              title: 'Taksitli harcamalar',
              trailing: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Taksit ekle'),
                onPressed: () => showFormSheet(context, InstallmentForm(card: card)),
              ),
              child: installments.isEmpty
                  ? const Text('Taksitli harcama yok.')
                  : Column(
                      children: [
                        for (final i in installments)
                          Builder(
                            builder: (context) {
                              final left = [for (var k = 0; k < i.count; k++) i.firstPeriod.plus(k)].where((p) => p > cur).toList();
                              final leftAmount = left.fold<int>(0, (s, p) => s + installmentShare(i, p));
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                onTap: () => showFormSheet(context, InstallmentForm(card: card, installment: i)),
                                title: Text(i.description),
                                subtitle: Text(
                                  '${money(i.totalAmount)} · ${i.count} taksit · ${monthShort(i.firstPeriod)} – ${monthShort(i.lastPeriod)}',
                                ),
                                trailing: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    MoneyText(leftAmount, style: const TextStyle(fontWeight: FontWeight.w600)),
                                    Text(
                                      left.isEmpty ? 'bitti' : '${left.length} taksit kaldı',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Kartın 12 temel bilgisi: limit, son ekstre ve bankadan girilen son durum.
class _StatusGrid extends StatelessWidget {
  const _StatusGrid({required this.card, required this.data, required this.today});

  final CreditCard card;
  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final limit = totalLimitOf(card, data);
    final pool = limitPools(data).where((p) => p.cards.any((c) => c.id == card.id)).firstOrNull;
    final snap = latestCardSnapshot(card.id, data);
    final stmt = latestStatement(card.id, data);
    final cut = lastCutPeriod(card, today);
    final paid = stmt == null ? 0 : paidForStatement(stmt.id, data.transactions);
    final remaining = stmt == null ? null : (stmt.totalAmount - paid).clamp(0, stmt.totalAmount);
    final minLeft = stmt == null ? 0 : (stmt.minAmount - paid).clamp(0, stmt.minAmount);
    final recordedInst = installmentsAfter(card.id, data, stmt?.period ?? cut);

    String m(int? v) => v == null ? '—' : money(v);
    final available = snap?.availableLimit ?? (card.active ? pool?.available : null);
    final availableSub = snap?.availableLimit != null
        ? (limit == null || card.ownLimit != null ? null : 'ortak limitten')
        : (available == null ? 'girilmedi' : 'yaklaşık');

    final items = <(String, String, String?)>[
      ('Toplam limit', m(limit), card.ownLimit == null && limit != null ? 'banka ortak limiti' : null),
      ('Kullanılabilir limit', m(available), availableSub),
      (
        'Hesap kesim tarihi',
        dateTr(stmt?.statementDate ?? statementDateOf(card, cut)),
        stmt == null ? 'ekstre girilmedi' : monthTr(stmt.period),
      ),
      ('Son ödeme tarihi', dateTr(stmt?.dueDate ?? dueDateOf(card, cut)), null),
      ('Ekstre borcu', m(stmt?.totalAmount), null),
      ('Kalan ekstre borcu', m(remaining), paid > 0 ? 'ödenen ${money(paid)}' : null),
      ('Asgari ödeme tutarı', m(stmt?.minAmount), stmt != null && paid > 0 ? 'kalan asgari ${money(minLeft)}' : null),
      ('Sonraki hesap kesim tarihi', dateTr(statementDateOf(card, cut.plus(1))), null),
      ('Toplam kalan borç', m(snap?.totalDebt), null),
      ('Dönem içi işlemler', m(snap?.periodSpend), null),
      ('Onayda bekleyen', m(snap?.pendingAuth), null),
      ('Tüm bekleyen taksitler', m(snap?.pendingInstallments), recordedInst > 0 ? 'kayıtlı taksitlerden ${money(recordedInst)}' : null),
    ];

    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (label, value, sub) in items)
              SizedBox(
                width: 200,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.bodySmall),
                    Text(value, style: tabular.copyWith(fontWeight: FontWeight.w600, fontSize: 15)),
                    if (sub != null) Text(sub, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          snap == null
              ? 'Bankadan durum bilgisi henüz girilmedi. "Durum gir" ile banka uygulamanızdaki değerleri ekleyin.'
              : 'Durum bilgisi tarihi: ${dateTr(snap.date)}',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
