import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/state.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/forms.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../engine/card_engine.dart';
import '../../engine/obligations.dart';

String newId() => const Uuid().v4();

/// Bir nakit olayını "ödendi / tahsil edildi" olarak işaretler.
Future<void> openPayDialog(BuildContext context, CashEvent e, {int? amount}) {
  return showFormSheet(context, PayDialog(event: e, initialAmount: amount));
}

/// Bir ekstreye ödeme (kart detayından).
Future<void> openStatementPayDialog(BuildContext context, CreditCard card, CardStatement s, FinanceData data) {
  final paid = paidForStatement(s.id, data.transactions);
  final e = CashEvent(
    date: s.dueDate,
    dueDate: s.dueDate,
    amount: -(s.totalAmount - paid),
    title: card.label,
    subtitle: 'Ekstre ${s.period}',
    kind: EventKind.card,
    accountId: card.payAccountId ?? data.defaultAccountId ?? '',
    cardId: card.id,
    statementId: s.id,
    minPending: (s.minAmount - paid).clamp(0, s.minAmount),
    remaining: (s.totalAmount - paid).clamp(0, s.totalAmount),
  );
  return showFormSheet(context, PayDialog(event: e));
}

class PayDialog extends ConsumerStatefulWidget {
  const PayDialog({super.key, required this.event, this.initialAmount});

  final CashEvent event;

  /// Önerilen tutar; boşsa kartta kalan borç, diğerlerinde kalemin tutarı.
  final int? initialAmount;

  @override
  ConsumerState<PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends ConsumerState<PayDialog> {
  late final TextEditingController _amount;
  late DateTime _date;
  String? _account;
  final _note = TextEditingController();

  CashEvent get e => widget.event;
  bool get isCard => e.kind == EventKind.card;
  bool get canSkip => e.kind == EventKind.recurring || e.kind == EventKind.planned;

  @override
  void initState() {
    super.initState();
    final today = ref.read(todayProvider);
    _date = e.dueDate.isAfter(today) ? today : (e.overdue ? today : e.dueDate);
    final initial = widget.initialAmount ?? (isCard ? (e.remaining ?? -e.amount) : e.amount.abs());
    _amount = amountController(initial);
    _account = e.accountId.isEmpty ? null : e.accountId;
  }

  Txn _build(FinanceData data, {bool skipped = false}) {
    final amount = skipped ? e.amount.abs() : amountOf(_amount)!;
    String? category;
    if (e.recurringId != null) category = data.recurringItem(e.recurringId!)?.categoryId;
    if (e.plannedId != null) category = data.plannedItem(e.plannedId!)?.categoryId;
    return Txn(
      id: newId(),
      date: _date,
      accountId: _account ?? data.defaultAccountId!,
      direction: e.amount > 0 ? Direction.income : Direction.expense,
      amount: amount,
      categoryId: category,
      note: skipped ? 'Bu dönem atlandı' : _note.text.trim(),
      statementId: e.statementId,
      loanId: e.loanId,
      loanInstallmentNo: e.loanInstallmentNo,
      recurringId: e.recurringId,
      recurringPeriod: e.recurringPeriod,
      plannedId: e.plannedId,
      skipped: skipped,
      createdAt: DateTime.now().toUtc(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value;
    final today = ref.watch(todayProvider);
    if (data == null) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    final notifier = ref.read(financeProvider.notifier);
    final inflow = e.amount > 0;

    return FormScaffold(
      title: inflow ? 'Tahsil edildi' : 'Ödendi olarak işaretle',
      saveLabel: inflow ? 'Tahsilatı kaydet' : 'Ödemeyi kaydet',
      onSave: () async {
        if (data.accounts.isEmpty) throw 'Önce Ayarlar > Hesaplar bölümünden bir hesap ekleyin.';
        await notifier.upsertOne(Tables.transactions, _build(data).toJson());
      },
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text([e.subtitle, 'Vade ${dateTr(e.dueDate)}'].where((s) => s.isNotEmpty).join(' · ')),
          trailing: MoneyText(e.amount, colored: true),
        ),
        if (isCard && (e.minPending ?? 0) > 0 || isCard && (e.remaining ?? 0) > 0)
          Wrap(
            spacing: 8,
            children: [
              if ((e.minPending ?? 0) > 0)
                ActionChip(
                  label: Text('Asgari ${money(e.minPending!)}'),
                  onPressed: () => setState(() => _amount.text = amountInput(e.minPending!)),
                ),
              if ((e.remaining ?? 0) > 0)
                ActionChip(
                  label: Text('Tamamı ${money(e.remaining!)}'),
                  onPressed: () => setState(() => _amount.text = amountInput(e.remaining!)),
                ),
            ],
          ),
        AmountField(controller: _amount, label: inflow ? 'Tahsil edilen tutar' : 'Ödenen tutar'),
        FieldRow(
          children: [
            DateField(label: 'Tarih', value: _date, last: today, onChanged: (d) => setState(() => _date = d)),
            DropdownButtonFormField<String>(
              initialValue: _account ?? data.defaultAccountId,
              decoration: const InputDecoration(labelText: 'Hesap'),
              items: [for (final a in data.accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => setState(() => _account = v),
              validator: (v) => v == null ? 'Hesap seçin' : null,
            ),
          ],
        ),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Not (isteğe bağlı)'),
        ),
        if (canSkip)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.skip_next_outlined),
              label: const Text('Bu dönem olmayacak (atla)'),
              onPressed: () async {
                final ok = await runGuarded(context, () => notifier.upsertOne(Tables.transactions, _build(data, skipped: true).toJson()));
                if (ok && context.mounted) Navigator.pop(context, true);
              },
            ),
          ),
      ],
    );
  }
}
