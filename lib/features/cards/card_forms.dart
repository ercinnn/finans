import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/state.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/forms.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../engine/card_engine.dart';
import '../../engine/dates.dart';
import '../shared/pay_dialog.dart';

// ---------------------------------------------------------------- Kart

class CardForm extends ConsumerStatefulWidget {
  const CardForm({super.key, this.card, this.newCardId});

  final CreditCard? card;

  /// Yeni kart için kullanılacak id (kayıttan sonra durum formunu açabilmek için).
  final String? newCardId;

  @override
  ConsumerState<CardForm> createState() => _CardFormState();
}

class _CardFormState extends ConsumerState<CardForm> {
  CreditCard? get c => widget.card;
  late final _name = TextEditingController(text: c?.name ?? '');
  late final _last4 = TextEditingController(text: c?.last4 ?? '');
  late final _limit = amountController(c?.ownLimit);
  late final _stmt = TextEditingController(text: c == null ? '' : '${c!.statementDay}');
  late final _due = TextEditingController(text: c == null ? '' : '${c!.dueDay}');
  late final _min = TextEditingController(text: rateInput(c?.minPaymentRate ?? 0.2));
  late final _rate = TextEditingController(text: c == null ? '' : rateInput(c!.monthlyInterestRate));
  late final _late = TextEditingController(text: c == null ? '' : rateInput(c!.lateInterestRate));
  late final _spend = amountController(c?.expectedMonthlySpend ?? 0);
  late String? _bank = c?.bankId;
  late String? _account = c?.payAccountId;
  late bool _active = c?.active ?? true;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    _bank ??= data.banks.isEmpty ? null : data.banks.first.id;
    final bank = _bank == null ? null : data.bank(_bank!);

    return FormScaffold(
      title: c == null ? 'Yeni kredi kartı' : 'Kartı düzenle',
      onDelete: c == null
          ? null
          : () async {
              final hasRecords =
                  data.statements.any((s) => s.cardId == c!.id) ||
                  data.installments.any((i) => i.cardId == c!.id) ||
                  data.recurring.any((r) => r.cardId == c!.id) ||
                  data.cardSnapshots.any((s) => s.cardId == c!.id);
              if (hasRecords) throw 'Bu kartın ekstre/taksit/durum kayıtları var. Silmek yerine "Aktif" seçeneğini kapatın.';
              await n.delete(Tables.cards, c!.id);
            },
      onSave: () async {
        if (_bank == null) throw 'Önce Ayarlar > Bankalar bölümünden banka ekleyin.';
        final card = CreditCard(
          id: c?.id ?? widget.newCardId ?? newId(),
          bankId: _bank!,
          name: _name.text.trim(),
          last4: _last4.text.trim(),
          ownLimit: amountOf(_limit),
          statementDay: int.parse(_stmt.text),
          dueDay: int.parse(_due.text),
          minPaymentRate: parseRate(_min.text)!,
          monthlyInterestRate: parseRate(_rate.text)!,
          lateInterestRate: parseRate(_late.text) ?? 0,
          expectedMonthlySpend: amountOf(_spend) ?? 0,
          payAccountId: _account,
          active: _active,
        );
        await n.upsertOne(Tables.cards, card.toJson());
      },
      children: [
        if (data.banks.isEmpty)
          Banner2(
            icon: Icons.info_outline,
            text: 'Önce Ayarlar > Bankalar bölümünden banka ekleyin.',
            color: Theme.of(context).colorScheme.error,
          ),
        FieldRow(
          children: [
            DropdownButtonFormField<String>(
              initialValue: _bank,
              decoration: const InputDecoration(labelText: 'Banka'),
              items: [for (final b in data.banks) DropdownMenuItem(value: b.id, child: Text(b.name))],
              onChanged: (v) => setState(() => _bank = v),
              validator: (v) => v == null ? 'Banka seçin' : null,
            ),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Kart adı', hintText: 'ör. Satın alma kartı'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
            ),
          ],
        ),
        FieldRow(
          children: [
            TextFormField(
              controller: _last4,
              decoration: const InputDecoration(labelText: 'Son 4 hane', helperText: 'Tam kart numarası saklanmaz'),
              keyboardType: TextInputType.number,
              maxLength: 4,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              validator: (v) => (v ?? '').isEmpty || v!.length == 4 ? null : '4 hane olmalı',
            ),
            AmountField(
              controller: _limit,
              label: 'Toplam limit (kartın kendi limiti)',
              required: false,
              helper: bank?.sharedLimit != null ? 'Boş: ${bank!.name} ortak limitini kullanır' : 'Boş bırakılabilir',
            ),
          ],
        ),
        FieldRow(
          children: [
            IntField(controller: _stmt, label: 'Hesap kesim günü', min: 1, max: 31),
            IntField(controller: _due, label: 'Son ödeme günü', min: 1, max: 31, helper: 'Kesimden küçükse ertesi ay'),
          ],
        ),
        FieldRow(
          children: [
            RateField(controller: _min, label: 'Asgari ödeme oranı'),
            RateField(controller: _rate, label: 'Aylık akdi faiz', max: 20),
            RateField(controller: _late, label: 'Aylık gecikme faizi', max: 20),
          ],
        ),
        AmountField(
          controller: _spend,
          label: 'Beklenen aylık diğer harcama',
          allowZero: true,
          helper: 'Taksitler ve karttan çekilen düzenli giderler hariç. Gelecek ekstre tahmininde kullanılır.',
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
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Aktif'),
          subtitle: const Text('Pasif kartlar için yeni harcama tahmini yapılmaz'),
          value: _active,
          onChanged: (v) => setState(() => _active = v),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Kart durumu

/// Kartın banka uygulamasındaki tüm güncel bilgisi tek ekranda: limit, son
/// ekstre ve dönem içi durum. Boş bırakılan alanlar kaydedilmez.
class CardStatusForm extends ConsumerStatefulWidget {
  const CardStatusForm({super.key, required this.cardId});

  final String cardId;

  @override
  ConsumerState<CardStatusForm> createState() => _CardStatusFormState();
}

class _CardStatusFormState extends ConsumerState<CardStatusForm> {
  late final FinanceData _d0 = ref.read(financeProvider).value!;
  late final CreditCard _card = _d0.card(widget.cardId)!;
  late final Bank? _bank = _d0.bank(_card.bankId);

  /// Kartın kendi limiti yoksa ve bankanın ortak limiti varsa, toplam limit ortak limittir.
  late final bool _shared = _card.ownLimit == null && _bank?.sharedLimit != null;
  late final DateTime _today = ref.read(todayProvider);

  late final _limit = amountController(_shared ? _bank!.sharedLimit : _card.ownLimit);
  final _available = TextEditingController();

  late YearMonth _period = lastCutPeriod(_card, _today);
  CardStatement? _stmt;
  late DateTime _stmtDate;
  late DateTime _dueDate;
  final _total = TextEditingController();
  final _min = TextEditingController();

  late DateTime _snapDate = _today;
  final _debt = TextEditingController();
  final _spend = TextEditingController();
  final _auth = TextEditingController();
  final _inst = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadPeriod(_period);
    _loadSnapshot(_snapDate);
  }

  void _loadPeriod(YearMonth p) {
    _period = p;
    _stmt = _d0.statements.where((s) => s.cardId == _card.id && s.period == p).firstOrNull;
    _stmtDate = _stmt?.statementDate ?? statementDateOf(_card, p);
    _dueDate = _stmt?.dueDate ?? dueDateOf(_card, p);
    _total.text = _stmt == null ? '' : amountInput(_stmt!.totalAmount);
    _min.text = _stmt == null ? '' : amountInput(_stmt!.minAmount);
  }

  /// O tarihte girilmiş durum varsa alanlara doldurur; yoksa yazılanlara dokunmaz.
  void _loadSnapshot(DateTime date) {
    _snapDate = date;
    final s = _d0.cardSnapshots.where((s) => s.cardId == _card.id && s.date == date).firstOrNull;
    if (s == null) return;
    String f(int? v) => v == null ? '' : amountInput(v);
    _available.text = f(s.availableLimit);
    _debt.text = f(s.totalDebt);
    _spend.text = f(s.periodSpend);
    _auth.text = f(s.pendingAuth);
    _inst.text = f(s.pendingInstallments);
  }

  /// Bugünden önce girilmiş son değer: alan boşken yol göstermek için.
  String? _lastHint(int? Function(CardSnapshot) pick) {
    final s = latestCardSnapshot(_card.id, _d0, where: (s) => s.date != _snapDate && pick(s) != null);
    return s == null ? null : 'Son girilen ${money(pick(s)!)} (${dateTr(s.date)})';
  }

  Future<void> _save() async {
    final data = ref.read(financeProvider).value!;
    final rows = <(String, Map<String, dynamic>)>[];

    final limit = amountOf(_limit);
    if (_shared) {
      if (limit != _bank!.sharedLimit) rows.add((Tables.banks, {..._bank!.toJson(), 'shared_limit': limit}));
    } else if (limit != _card.ownLimit) {
      rows.add((Tables.cards, {..._card.toJson(), 'own_limit': limit}));
    }

    final total = amountOf(_total);
    if (total != null) {
      final min = amountOf(_min) ?? (total * _card.minPaymentRate).round();
      if (min > total) throw 'Asgari ödeme tutarı ekstre borcundan büyük olamaz.';
      if (_dueDate.isBefore(_stmtDate)) throw 'Son ödeme tarihi hesap kesim tarihinden önce olamaz.';
      rows.add((
        Tables.statements,
        CardStatement(
          id: _stmt?.id ?? newId(),
          cardId: _card.id,
          period: _period,
          statementDate: _stmtDate,
          dueDate: _dueDate,
          totalAmount: total,
          minAmount: min,
        ).toJson(),
      ));
    } else if (_min.text.trim().isNotEmpty) {
      throw 'Asgari ödeme için ekstre borcunu da girin.';
    }

    final snap = [_available, _debt, _spend, _auth, _inst].map(amountOf).toList();
    if (snap.any((v) => v != null)) {
      final existing = data.cardSnapshots.where((s) => s.cardId == _card.id && s.date == _snapDate).firstOrNull;
      rows.add((
        Tables.cardSnapshots,
        CardSnapshot(
          id: existing?.id ?? newId(),
          cardId: _card.id,
          date: _snapDate,
          availableLimit: snap[0],
          totalDebt: snap[1],
          periodSpend: snap[2],
          pendingAuth: snap[3],
          pendingInstallments: snap[4],
          takenAt: DateTime.now().toUtc(),
        ).toJson(),
      ));
    }

    if (rows.isEmpty) throw 'Değişiklik yok: en az bir alan girin.';
    await ref.read(financeProvider.notifier).upsertAll(rows);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final head = Theme.of(context).textTheme.titleSmall;
    final total = amountOf(_total);
    final paid = _stmt == null ? 0 : paidForStatement(_stmt!.id, data.transactions);
    final recordedInst = installmentsAfter(_card.id, data, _period);

    return FormScaffold(
      title: '${_card.label}: kart durumu',
      onSave: _save,
      children: [
        Text(
          'Banka uygulamanızda görünen değerleri girin. Boş bıraktığınız alanlar kaydedilmez.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Text('Limit', style: head),
        FieldRow(
          children: [
            AmountField(
              controller: _limit,
              label: _shared ? 'Toplam limit (${_bank!.name} ortak)' : 'Toplam limit',
              required: false,
              helper: _shared ? 'Bankanın ortak limitini değiştirir' : null,
            ),
            AmountField(
              controller: _available,
              label: 'Kullanılabilir limit',
              required: false,
              allowZero: true,
              helper: _lastHint((s) => s.availableLimit),
            ),
          ],
        ),
        Text('Ekstre', style: head),
        MonthField(
          label: 'Dönem (kesim ayı)',
          value: _period,
          center: YearMonth.of(_today),
          back: 12,
          forward: 1,
          onChanged: (p) => setState(() => _loadPeriod(p)),
        ),
        FieldRow(
          children: [
            DateField(label: 'Hesap kesim tarihi', value: _stmtDate, onChanged: (d) => setState(() => _stmtDate = d)),
            DateField(label: 'Son ödeme tarihi', value: _dueDate, onChanged: (d) => setState(() => _dueDate = d)),
          ],
        ),
        FieldRow(
          children: [
            AmountField(controller: _total, label: 'Ekstre borcu', required: false, allowZero: true, onChanged: (_) => setState(() {})),
            ReadOnlyField(
              label: 'Kalan ekstre borcu',
              value: total == null ? '—' : money((total - paid).clamp(0, total)),
              helper: paid > 0 ? 'Kaydedilen ödeme ${money(paid)} düşüldü' : 'Ödemeleri "Öde" ile kaydedin',
            ),
          ],
        ),
        FieldRow(
          children: [
            AmountField(
              controller: _min,
              label: 'Asgari ödeme tutarı',
              required: false,
              allowZero: true,
              helper: 'Boşsa %${(_card.minPaymentRate * 100).round()} ile hesaplanır',
            ),
            ReadOnlyField(label: 'Sonraki hesap kesim tarihi', value: dateTr(statementDateOf(_card, _period.plus(1)))),
          ],
        ),
        Text('Güncel durum', style: head),
        DateField(label: 'Bilgi tarihi', value: _snapDate, last: _today, onChanged: (d) => setState(() => _loadSnapshot(d))),
        FieldRow(
          children: [
            AmountField(
              controller: _debt,
              label: 'Toplam kalan borç',
              required: false,
              allowZero: true,
              helper: _lastHint((s) => s.totalDebt) ?? 'Ekstre + dönem içi + gelecek taksitler',
            ),
            AmountField(
              controller: _spend,
              label: 'Dönem içi işlemler',
              required: false,
              allowZero: true,
              helper: _lastHint((s) => s.periodSpend) ?? 'Son kesimden bu yana, taksit payları dahil',
            ),
          ],
        ),
        FieldRow(
          children: [
            AmountField(
              controller: _auth,
              label: 'Onayda bekleyen',
              required: false,
              allowZero: true,
              helper: _lastHint((s) => s.pendingAuth) ?? 'Provizyondaki tutarlar',
            ),
            AmountField(
              controller: _inst,
              label: 'Tüm bekleyen taksitler',
              required: false,
              allowZero: true,
              helper: _lastHint((s) => s.pendingInstallments) ?? (recordedInst > 0 ? 'Kayıtlı taksitlerden ${money(recordedInst)}' : null),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Ekstre

/// Kesimi bugün veya önce olan en son dönem.
YearMonth lastCutPeriod(CreditCard card, DateTime today) {
  final m = YearMonth.of(today);
  return statementDateOf(card, m).isAfter(today) ? m.plus(-1) : m;
}

class StatementForm extends ConsumerStatefulWidget {
  const StatementForm({super.key, required this.card, this.statement, this.period});

  final CreditCard card;
  final CardStatement? statement;

  /// Yeni ekstre için önerilen dönem (boşsa son kesilen dönem).
  final YearMonth? period;

  @override
  ConsumerState<StatementForm> createState() => _StatementFormState();
}

class _StatementFormState extends ConsumerState<StatementForm> {
  CardStatement? get s => widget.statement;
  late YearMonth _period = s?.period ?? widget.period ?? lastCutPeriod(widget.card, ref.read(todayProvider));
  late DateTime _stmtDate = s?.statementDate ?? statementDateOf(widget.card, _period);
  late DateTime _dueDate = s?.dueDate ?? dueDateOf(widget.card, _period);
  late final _total = amountController(s?.totalAmount);
  late final _min = amountController(s?.minAmount);

  void _setPeriod(YearMonth p) => setState(() {
    _period = p;
    _stmtDate = statementDateOf(widget.card, p);
    _dueDate = dueDateOf(widget.card, p);
  });

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    final today = ref.read(todayProvider);
    return FormScaffold(
      title: '${widget.card.label}: ekstre',
      onDelete: s == null
          ? null
          : () async {
              if (data.transactions.any((t) => t.statementId == s!.id)) {
                throw 'Bu ekstreye ödeme kaydı var. Önce Gelir-Gider ekranından ödemeleri silin.';
              }
              await n.delete(Tables.statements, s!.id);
            },
      onSave: () async {
        final existing = data.statements.where((x) => x.cardId == widget.card.id && x.period == _period && x.id != s?.id);
        if (existing.isNotEmpty) throw '${monthTr(_period)} dönemi bu kart için zaten girilmiş.';
        final total = amountOf(_total)!;
        final min = amountOf(_min) ?? (total * widget.card.minPaymentRate).round();
        if (min > total) throw 'Asgari tutar dönem borcundan büyük olamaz.';
        await n.upsertOne(
          Tables.statements,
          CardStatement(
            id: s?.id ?? newId(),
            cardId: widget.card.id,
            period: _period,
            statementDate: _stmtDate,
            dueDate: _dueDate,
            totalAmount: total,
            minAmount: min,
          ).toJson(),
        );
      },
      children: [
        MonthField(label: 'Dönem (kesim ayı)', value: _period, center: YearMonth.of(today), back: 12, forward: 2, onChanged: _setPeriod),
        FieldRow(
          children: [
            DateField(label: 'Hesap kesim tarihi', value: _stmtDate, onChanged: (d) => setState(() => _stmtDate = d)),
            DateField(label: 'Son ödeme tarihi', value: _dueDate, onChanged: (d) => setState(() => _dueDate = d)),
          ],
        ),
        AmountField(controller: _total, label: 'Dönem borcu (ekstre tutarı)', allowZero: true),
        AmountField(
          controller: _min,
          label: 'Asgari ödeme tutarı',
          required: false,
          allowZero: true,
          helper: 'Boş bırakılırsa kartın asgari oranıyla (${percent(widget.card.minPaymentRate, digits: 0)}) hesaplanır',
        ),
      ],
    );
  }
}

/// Bu ay kesilen ekstreleri tek ekranda girmek için.
class BulkStatementForm extends ConsumerStatefulWidget {
  const BulkStatementForm({super.key});

  @override
  ConsumerState<BulkStatementForm> createState() => _BulkStatementFormState();
}

class _BulkStatementFormState extends ConsumerState<BulkStatementForm> {
  final Map<String, TextEditingController> _totals = {};
  final Map<String, TextEditingController> _mins = {};

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final today = ref.read(todayProvider);
    final n = ref.read(financeProvider.notifier);
    final rows = <(CreditCard, YearMonth, bool)>[];
    for (final c in data.cards.where((c) => c.active)) {
      final p = lastCutPeriod(c, today);
      final done = data.statements.any((s) => s.cardId == c.id && s.period == p);
      rows.add((c, p, done));
    }
    rows.sort((a, b) => a.$3 == b.$3 ? statementDateOf(a.$1, a.$2).compareTo(statementDateOf(b.$1, b.$2)) : (a.$3 ? 1 : -1));

    return FormScaffold(
      title: 'Toplu ekstre girişi',
      saveLabel: 'Girilenleri kaydet',
      onSave: () async {
        final out = <Map<String, dynamic>>[];
        for (final (c, p, done) in rows) {
          if (done) continue;
          final total = amountOf(_totals[c.id]!);
          if (total == null) continue;
          final min = amountOf(_mins[c.id]!) ?? (total * c.minPaymentRate).round();
          if (min > total) throw '${c.label}: asgari, dönem borcundan büyük.';
          out.add(
            CardStatement(
              id: newId(),
              cardId: c.id,
              period: p,
              statementDate: statementDateOf(c, p),
              dueDate: dueDateOf(c, p),
              totalAmount: total,
              minAmount: min,
            ).toJson(),
          );
        }
        if (out.isEmpty) throw 'Hiç tutar girilmedi.';
        await n.upsert(Tables.statements, out);
      },
      children: [
        const Text(
          'Her kart için son kesilen ekstre listelenir. Yalnız tutarı girilen satırlar kaydedilir; asgari boş kalırsa kartın oranıyla hesaplanır. '
          'Son ödeme tarihi farklıysa ekstreyi sonra kart detayından düzeltebilirsiniz.',
        ),
        if (rows.isEmpty) const Text('Aktif kart yok.'),
        for (final (c, p, done) in rows)
          Builder(
            builder: (context) {
              final total = _totals.putIfAbsent(c.id, TextEditingController.new);
              final min = _mins.putIfAbsent(c.id, TextEditingController.new);
              final head = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                    '${data.bank(c.bankId)?.name ?? ''} · kesim ${dateTr(statementDateOf(c, p))} · son ödeme ${dateTr(dueDateOf(c, p))}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              );
              if (done) {
                return Row(
                  children: [
                    Expanded(child: head),
                    const Tag('Girildi'),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  head,
                  const SizedBox(height: 6),
                  FieldRow(
                    children: [
                      AmountField(controller: total, label: 'Dönem borcu', required: false, allowZero: true),
                      AmountField(controller: min, label: 'Asgari', required: false, allowZero: true),
                    ],
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Taksit

class InstallmentForm extends ConsumerStatefulWidget {
  const InstallmentForm({super.key, required this.card, this.installment});

  final CreditCard card;
  final CardInstallment? installment;

  @override
  ConsumerState<InstallmentForm> createState() => _InstallmentFormState();
}

class _InstallmentFormState extends ConsumerState<InstallmentForm> {
  CardInstallment? get i => widget.installment;
  late final _desc = TextEditingController(text: i?.description ?? '');
  late final _total = amountController(i?.totalAmount);
  late final _count = TextEditingController(text: i == null ? '' : '${i!.count}');
  late YearMonth _first = i?.firstPeriod ?? lastCutPeriod(widget.card, ref.read(todayProvider)).plus(1);

  @override
  Widget build(BuildContext context) {
    final n = ref.read(financeProvider.notifier);
    final today = ref.read(todayProvider);
    final total = amountOf(_total);
    final count = int.tryParse(_count.text);
    return FormScaffold(
      title: '${widget.card.label}: taksitli harcama',
      onDelete: i == null ? null : () => n.delete(Tables.installments, i!.id),
      onSave: () => n.upsertOne(
        Tables.installments,
        CardInstallment(
          id: i?.id ?? newId(),
          cardId: widget.card.id,
          description: _desc.text.trim(),
          totalAmount: amountOf(_total)!,
          count: int.parse(_count.text),
          firstPeriod: _first,
        ).toJson(),
      ),
      children: [
        TextFormField(
          controller: _desc,
          decoration: const InputDecoration(labelText: 'Açıklama', hintText: 'ör. Bilgisayar alımı'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Açıklama girin' : null,
        ),
        FieldRow(
          children: [
            AmountField(controller: _total, label: 'Toplam tutar', onChanged: (_) => setState(() {})),
            TextFormField(
              controller: _count,
              decoration: const InputDecoration(labelText: 'Taksit sayısı'),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              validator: (v) {
                final k = int.tryParse(v ?? '');
                return k == null || k < 2 || k > 60 ? '2-60 arası' : null;
              },
            ),
          ],
        ),
        MonthField(
          label: 'İlk taksitin yansıdığı ekstre',
          value: _first,
          center: YearMonth.of(today),
          onChanged: (v) => setState(() => _first = v),
          helper: 'Geçmişte başlamış taksitler için ilk ekstre ayını seçin; kalanlar otomatik hesaplanır',
        ),
        if (total != null && count != null && count >= 2)
          Text('Aylık yaklaşık ${money(total ~/ count)} · son taksit ${monthTr(_first.plus(count - 1))}'),
      ],
    );
  }
}
