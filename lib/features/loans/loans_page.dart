import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/forms.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../engine/obligations.dart';
import '../shared/pay_dialog.dart';

class LoansPage extends StatelessWidget {
  const LoansPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final add = FilledButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Kredi ekle'),
          onPressed: () => showFormSheet(context, const LoanForm()),
        );
        if (data.loans.isEmpty) {
          return EmptyState(
            icon: Icons.account_balance_outlined,
            title: 'Kredi tanımlı değil',
            message: 'Aylık taksit tutarı, taksit sayısı ve ilk vade tarihini girin; ödeme planı otomatik oluşur.',
            action: add,
          );
        }
        return PageBody(
          maxWidth: 1000,
          children: [
            Align(alignment: Alignment.centerRight, child: add),
            for (final l in data.loans) _LoanCard(loan: l, data: data),
          ],
        );
      },
    );
  }
}

class _LoanCard extends ConsumerWidget {
  const _LoanCard({required this.loan, required this.data});

  final Loan loan;
  final FinanceData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final fin = context.fin;
    final paidTx = {
      for (final t in data.transactions)
        if (t.loanId == loan.id && t.loanInstallmentNo != null) t.loanInstallmentNo!: t,
    };
    bool isPaid(int no) => no <= loan.paidBeforeCount || paidTx.containsKey(no);
    final paidCount = [for (var no = 1; no <= loan.installmentCount; no++) no].where(isPaid).length;
    final left = loan.installmentCount - paidCount;
    int? nextNo;
    for (var no = 1; no <= loan.installmentCount; no++) {
      if (!isPaid(no)) {
        nextNo = no;
        break;
      }
    }

    return SectionCard(
      title: loan.name + (loan.active ? '' : ' (pasif)'),
      trailing: IconButton(
        tooltip: 'Düzenle',
        icon: const Icon(Icons.edit_outlined),
        onPressed: () => showFormSheet(context, LoanForm(loan: loan)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TileGrid(
            minTileWidth: 180,
            children: [
              StatTile(label: 'Aylık taksit', value: MoneyText(loan.monthlyInstallment)),
              StatTile(label: 'Kalan taksit', value: Text('$left / ${loan.installmentCount}')),
              StatTile(label: 'Kalan toplam', value: MoneyText(left * loan.monthlyInstallment)),
              StatTile(
                label: 'Sıradaki vade',
                value: Text(nextNo == null ? 'Bitti' : dateTr(loan.dueDateOf(nextNo))),
                color: nextNo != null && loan.dueDateOf(nextNo).isBefore(today) ? fin.expense : null,
              ),
            ],
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: paidCount / loan.installmentCount, minHeight: 6, borderRadius: BorderRadius.circular(3)),
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Ödeme planı'),
            initiallyExpanded: isWide(context),
            children: [
              for (var no = 1; no <= loan.installmentCount; no++)
                Builder(
                  builder: (context) {
                    final due = loan.dueDateOf(no);
                    final paid = isPaid(no);
                    final overdue = !paid && due.isBefore(today);
                    final tx = paidTx[no];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Text('$no', style: tabular),
                      title: Text(dateTr(due)),
                      subtitle: tx != null
                          ? Text('Ödendi ${dateTr(tx.date)}')
                          : (no <= loan.paidBeforeCount ? const Text('Programdan önce ödendi') : null),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (overdue) Tag('Gecikmiş', color: fin.expense),
                          if (paid) Tag('Ödendi', color: fin.income),
                          const SizedBox(width: 8),
                          MoneyText(loan.monthlyInstallment),
                          if (!paid && no == nextNo)
                            TextButton(
                              onPressed: () => openPayDialog(
                                context,
                                CashEvent(
                                  date: overdue ? today : due,
                                  dueDate: due,
                                  amount: -loan.monthlyInstallment,
                                  title: loan.name,
                                  subtitle: 'Taksit $no/${loan.installmentCount}',
                                  kind: EventKind.loan,
                                  accountId: loan.accountId ?? data.defaultAccountId ?? '',
                                  overdue: overdue,
                                  loanId: loan.id,
                                  loanInstallmentNo: no,
                                ),
                              ),
                              child: const Text('Öde'),
                            ),
                          if (tx != null)
                            IconButton(
                              tooltip: 'Ödemeyi geri al',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.undo, size: 18),
                              onPressed: () async {
                                final ok = await confirm(
                                  context,
                                  title: 'Ödeme geri alınsın mı?',
                                  message: 'Taksit $no ödenmemiş sayılacak.',
                                  ok: 'Geri al',
                                );
                                if (ok && context.mounted) {
                                  await runGuarded(context, () => ref.read(financeProvider.notifier).delete(Tables.transactions, tx.id));
                                }
                              },
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class LoanForm extends ConsumerStatefulWidget {
  const LoanForm({super.key, this.loan});

  final Loan? loan;

  @override
  ConsumerState<LoanForm> createState() => _LoanFormState();
}

class _LoanFormState extends ConsumerState<LoanForm> {
  Loan? get l => widget.loan;
  late final _name = TextEditingController(text: l?.name ?? 'İşletme kredisi');
  late final _bank = TextEditingController(text: l?.bankName ?? '');
  late final _amount = amountController(l?.monthlyInstallment);
  late final _count = TextEditingController(text: l == null ? '' : '${l!.installmentCount}');
  late final _paidBefore = TextEditingController(text: '${l?.paidBeforeCount ?? 0}');
  late DateTime _first = l?.firstDueDate ?? ref.read(todayProvider);
  late String? _account = l?.accountId;
  late bool _active = l?.active ?? true;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    return FormScaffold(
      title: l == null ? 'Yeni kredi' : 'Krediyi düzenle',
      onDelete: l == null
          ? null
          : () async {
              if (data.transactions.any((t) => t.loanId == l!.id)) throw 'Bu krediye ödeme kaydı var. Silmek yerine pasif yapın.';
              await n.delete(Tables.loans, l!.id);
            },
      onSave: () async {
        final count = int.parse(_count.text);
        final before = int.parse(_paidBefore.text);
        if (before > count) throw 'Ödenmiş taksit sayısı toplamdan büyük olamaz.';
        await n.upsertOne(
          Tables.loans,
          Loan(
            id: l?.id ?? newId(),
            name: _name.text.trim(),
            bankName: _bank.text.trim(),
            monthlyInstallment: amountOf(_amount)!,
            installmentCount: count,
            firstDueDate: _first,
            paidBeforeCount: before,
            accountId: _account,
            active: _active,
          ).toJson(),
        );
      },
      children: [
        FieldRow(
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Kredi adı'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
            ),
            TextFormField(
              controller: _bank,
              decoration: const InputDecoration(labelText: 'Banka'),
            ),
          ],
        ),
        FieldRow(
          children: [
            AmountField(controller: _amount, label: 'Aylık taksit'),
            IntField(controller: _count, label: 'Toplam taksit sayısı', min: 1, max: 240),
          ],
        ),
        FieldRow(
          children: [
            DateField(label: '1. taksit vade tarihi', value: _first, onChanged: (d) => setState(() => _first = d)),
            IntField(
              controller: _paidBefore,
              label: 'Daha önce ödenmiş taksit',
              min: 0,
              max: 240,
              helper: 'Devam eden kredide ödenmiş olanlar',
            ),
          ],
        ),
        DropdownButtonFormField<String?>(
          initialValue: _account,
          decoration: const InputDecoration(labelText: 'Ödendiği hesap'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Varsayılan hesap')),
            for (final a in data.accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
          ],
          onChanged: (v) => setState(() => _account = v),
        ),
        if (l != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Aktif'),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
        Text(
          'Vadeler her ay aynı güne düşer (kısa aylarda ayın son günü). Bankanız hafta sonu vadeyi kaydırıyorsa ödemeyi gerçek tarihle işaretleyin.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
