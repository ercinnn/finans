import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/forms.dart';
import '../../data/models.dart';
import '../../engine/obligations.dart';
import '../../engine/payment_planner.dart';
import '../cards/card_forms.dart';
import '../shared/event_tile.dart';
import '../shared/pay_dialog.dart';

class PlannerPage extends StatelessWidget {
  const PlannerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final plan = ref.watch(paymentPlanProvider);
        if (plan == null) return const SizedBox();
        final fin = context.fin;

        if (plan.suggestions.isEmpty) {
          return const EmptyState(
            icon: Icons.lightbulb_outline,
            title: 'Önümüzdeki 45 günde kart ödemesi yok',
            message: 'Ekstreleri girdikçe hangi karta ne kadar ödemeniz gerektiği burada önerilir.',
          );
        }

        return PageBody(
          children: [
            Text(
              'Önümüzdeki 45 gün (${dateTr(plan.today)} – ${dateTr(plan.until)}) için. Önce tüm zorunlu ödemeler ve kart asgarileri ayrılır; '
              'kalan nakit, güvenlik nakdi (${money(plan.safetyBuffer)}) korunarak aylık faizi en yüksek karttan başlayarak dağıtılır. '
              'Öneri kayıt oluşturmaz; ödemeyi yaptıktan sonra "Öde" ile işaretleyin.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (plan.shortfall != null)
              Banner2(
                icon: Icons.error_outline,
                color: fin.expense,
                text:
                    'Yalnız asgarileri ödeseniz bile ${dateLong(plan.shortfallDate!)} günü ${money(plan.shortfall!)} nakit eksik kalıyor. '
                    'Bu tarihe kadar ek tahsilat ya da finansman gerekiyor; ek ödeme önerilmedi.',
              ),
            TileGrid(
              children: [
                StatTile(label: 'Önerilen toplam kart ödemesi', value: MoneyText(plan.totalSuggested), icon: Icons.payments_outlined),
                StatTile(
                  label: 'Öneri sonrası en düşük bakiye',
                  value: MoneyText(plan.lowestAfterPlan),
                  icon: Icons.south,
                  color: plan.lowestAfterPlan < 0 ? fin.expense : null,
                ),
                StatTile(
                  label: 'Tahmini faiz (bir ay)',
                  value: MoneyText(plan.interestWithPlan),
                  sub: 'Hep asgari ödenirse ${money(plan.interestIfMinOnly)}',
                  icon: Icons.percent,
                ),
                StatTile(
                  label: 'Tahmini faiz tasarrufu',
                  value: MoneyText(plan.interestSaved),
                  icon: Icons.savings_outlined,
                  color: plan.interestSaved > 0 ? fin.income : null,
                ),
              ],
            ),
            SectionCard(
              title: 'Kart bazında öneri',
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
              child: isWide(context) ? _Table(plan: plan, data: data) : _List(plan: plan, data: data),
            ),
            if (plan.atRisk.isNotEmpty)
              SectionCard(
                title: 'Açık gününe kadarki çıkışlar',
                child: Column(children: [for (final e in plan.atRisk) EventTile(event: e, dense: true)]),
              ),
            Text(
              'Faiz tutarları kartlara girdiğiniz akdi faiz ve Ayarlar\'daki vergi oranıyla yapılmış bir aylık tahmindir; '
              'bankanın günlük faiz hesabı farklı sonuç verebilir.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    );
  }
}

Future<void> _act(BuildContext context, CardSuggestion s, FinanceData data) async {
  if (s.statement == null) {
    await showFormSheet(context, StatementForm(card: s.card, period: s.period));
    return;
  }
  final st = s.statement!;
  final paid = st.totalAmount - s.remaining;
  final e = CashEvent(
    date: s.payDate,
    dueDate: s.dueDate,
    amount: -s.remaining,
    title: s.card.label,
    subtitle: 'Ekstre ${st.period}',
    kind: EventKind.card,
    accountId: s.card.payAccountId ?? data.defaultAccountId ?? '',
    overdue: s.overdue,
    cardId: s.card.id,
    statementId: st.id,
    minPending: (st.minAmount - paid).clamp(0, st.minAmount),
    remaining: s.overdue ? (st.totalAmount - paid) : s.remaining,
  );
  await openPayDialog(context, e, amount: s.suggested);
}

Widget _tags(BuildContext context, CardSuggestion s) {
  final fin = context.fin;
  return Wrap(
    spacing: 4,
    children: [
      if (s.overdue) Tag('Gecikmiş asgari', color: fin.expense),
      if (s.estimated) Tag('Ekstre girilmedi', color: fin.warning),
      if (!s.estimated && s.fullyPaid) Tag('Tamamı', color: fin.income),
      if (!s.estimated && !s.fullyPaid && s.extra > 0) Tag('Asgari + ek', color: fin.estimate),
      if (!s.estimated && !s.fullyPaid && s.extra == 0) const Tag('Asgari'),
    ],
  );
}

class _Table extends StatelessWidget {
  const _Table({required this.plan, required this.data});

  final PaymentPlan plan;
  final FinanceData data;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 18,
        columns: const [
          DataColumn(label: Text('Son ödeme')),
          DataColumn(label: Text('Kart')),
          DataColumn(label: Text('Faiz/ay'), numeric: true),
          DataColumn(label: Text('Kalan borç'), numeric: true),
          DataColumn(label: Text('Asgari'), numeric: true),
          DataColumn(label: Text('Önerilen'), numeric: true),
          DataColumn(label: Text('Devreden'), numeric: true),
          DataColumn(label: Text('Tahmini faiz'), numeric: true),
          DataColumn(label: Text('')),
          DataColumn(label: Text('')),
        ],
        rows: [
          for (final s in plan.suggestions)
            DataRow(
              cells: [
                DataCell(Text(dateTr(s.dueDate))),
                DataCell(InkWell(onTap: () => context.go('/kartlar/${s.card.id}'), child: Text(s.card.label))),
                DataCell(Text(percent(s.card.monthlyInterestRate))),
                DataCell(MoneyText(s.remaining, estimated: s.estimated)),
                DataCell(MoneyText(s.minPending, estimated: s.estimated)),
                DataCell(
                  MoneyText(
                    s.suggested,
                    estimated: s.estimated,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                DataCell(MoneyText(s.leftover.clamp(0, s.remaining))),
                DataCell(MoneyText(s.interestIfLeft)),
                DataCell(_tags(context, s)),
                DataCell(FilledButton.tonal(onPressed: () => _act(context, s, data), child: Text(s.estimated ? 'Ekstre gir' : 'Öde'))),
              ],
            ),
        ],
      ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({required this.plan, required this.data});

  final PaymentPlan plan;
  final FinanceData data;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final s in plan.suggestions)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            title: Text(s.card.label),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${dateTr(s.dueDate)} · kalan ${money(s.remaining)} · asgari ${money(s.minPending)} · faiz ${percent(s.card.monthlyInterestRate)}',
                ),
                const SizedBox(height: 4),
                _tags(context, s),
              ],
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                MoneyText(
                  s.suggested,
                  estimated: s.estimated,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                InkWell(
                  onTap: () => _act(context, s, data),
                  child: Text(s.estimated ? 'Ekstre gir' : 'Öde', style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
