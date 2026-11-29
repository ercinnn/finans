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
import '../../engine/dates.dart';
import '../../engine/month_report.dart';
import '../shared/pay_dialog.dart';

class CashbookPage extends StatefulWidget {
  const CashbookPage({super.key});

  @override
  State<CashbookPage> createState() => _CashbookPageState();
}

class _CashbookPageState extends State<CashbookPage> {
  YearMonth? _month;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Hareketler'),
              Tab(text: 'Düzenli kalemler'),
              Tab(text: 'Planlı kalemler'),
            ],
          ),
          Expanded(
            child: DataView(
              builder: (context, ref, data) {
                final today = ref.watch(todayProvider);
                final month = _month ?? YearMonth.of(today);
                return TabBarView(
                  children: [
                    _TransactionsTab(data: data, month: month, today: today, onMonth: (m) => setState(() => _month = m)),
                    _RecurringTab(data: data),
                    _PlannedTab(data: data, today: today),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthSwitcher extends StatelessWidget {
  const _MonthSwitcher({required this.month, required this.onChanged});

  final YearMonth month;
  final ValueChanged<YearMonth> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(onPressed: () => onChanged(month.plus(-1)), icon: const Icon(Icons.chevron_left), tooltip: 'Önceki ay'),
        Text(monthTr(month), style: Theme.of(context).textTheme.titleMedium),
        IconButton(onPressed: () => onChanged(month.plus(1)), icon: const Icon(Icons.chevron_right), tooltip: 'Sonraki ay'),
      ],
    );
  }
}

class _TransactionsTab extends StatelessWidget {
  const _TransactionsTab({required this.data, required this.month, required this.today, required this.onMonth});

  final FinanceData data;
  final YearMonth month;
  final DateTime today;
  final ValueChanged<YearMonth> onMonth;

  @override
  Widget build(BuildContext context) {
    final r = monthReport(data, month, today);
    final fin = context.fin;
    final txns = r.transactions.reversed.toList();
    return PageBody(
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            _MonthSwitcher(month: month, onChanged: onMonth),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Gelir / gider ekle'),
              onPressed: () => showFormSheet(context, const TxnForm()),
            ),
          ],
        ),
        TileGrid(
          children: [
            StatTile(label: 'Giren', value: MoneyText(r.totalIn), color: fin.income, icon: Icons.south_west),
            StatTile(label: 'Çıkan', value: MoneyText(r.totalOut), color: fin.expense, icon: Icons.north_east),
            StatTile(label: 'Net', value: MoneyText(r.net, signed: true, colored: true), icon: Icons.balance),
            StatTile(label: 'POS komisyonu', value: MoneyText(r.posCommission), sub: 'Bu ay yapılan satışlardan', icon: Icons.percent),
          ],
        ),
        LayoutBuilder(
          builder: (context, c) {
            Widget lines(String title, List<ReportLine> ls, int total, Color color) => SectionCard(
              title: title,
              child: ls.isEmpty
                  ? const Text('Kayıt yok.')
                  : Column(
                      children: [
                        for (final l in ls)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(l.name)),
                                    MoneyText(l.amount),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                LinearProgressIndicator(
                                  value: total == 0 ? 0 : l.amount / total,
                                  color: color,
                                  backgroundColor: color.withValues(alpha: 0.1),
                                  minHeight: 4,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            );
            final a = lines('Gelir dağılımı', r.sortedIn(), r.totalIn, fin.income);
            final b = lines('Gider dağılımı', r.sortedOut(), r.totalOut, fin.expense);
            if (c.maxWidth < 800) return Column(children: [a, const SizedBox(height: 16), b]);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: a),
                const SizedBox(width: 16),
                Expanded(child: b),
              ],
            );
          },
        ),
        SectionCard(
          title: 'Hareketler',
          child: txns.isEmpty
              ? const Text('Bu ay kayıtlı hareket yok. POS tahsilatları otomatik hesaplanır, burada listelenmez.')
              : Column(
                  children: [
                    for (final t in txns)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => showFormSheet(context, TxnForm(txn: t)),
                        title: Text(_txnTitle(data, t)),
                        subtitle: Text(
                          [
                            dateTr(t.date),
                            data.account(t.accountId)?.name ?? '',
                            txnGroup(data, t),
                            if (t.note.isNotEmpty) t.note,
                          ].where((s) => s.isNotEmpty).join(' · '),
                        ),
                        trailing: MoneyText(t.signed, signed: true, colored: true),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

String _txnTitle(FinanceData data, Txn t) {
  if (t.statementId != null) {
    final s = data.statement(t.statementId!);
    final c = s == null ? null : data.card(s.cardId);
    return '${c?.label ?? 'Kart'} ödemesi${s == null ? '' : ' (${s.period})'}';
  }
  if (t.loanId != null) return '${data.loan(t.loanId!)?.name ?? 'Kredi'} · taksit ${t.loanInstallmentNo}';
  if (t.recurringId != null) return '${data.recurringItem(t.recurringId!)?.name ?? 'Düzenli kalem'} (${t.recurringPeriod})';
  if (t.plannedId != null) return data.plannedItem(t.plannedId!)?.name ?? 'Planlı kalem';
  return t.note.isNotEmpty ? t.note : (data.category(t.categoryId)?.name ?? t.direction.label);
}

class TxnForm extends ConsumerStatefulWidget {
  const TxnForm({super.key, this.txn});

  final Txn? txn;

  @override
  ConsumerState<TxnForm> createState() => _TxnFormState();
}

class _TxnFormState extends ConsumerState<TxnForm> {
  Txn? get t => widget.txn;
  late Direction _dir = t?.direction ?? Direction.expense;
  late final _amount = amountController(t?.amount);
  late DateTime _date = t?.date ?? ref.read(todayProvider);
  late String? _account = t?.accountId;
  late String? _category = t?.categoryId;
  late final _note = TextEditingController(text: t?.note ?? '');

  bool get linked => t != null && (t!.statementId != null || t!.loanId != null || t!.recurringId != null || t!.plannedId != null);

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    final today = ref.read(todayProvider);
    _account ??= data.defaultAccountId;
    final cats = data.categories.where((c) => c.direction == _dir).toList();
    if (_category != null && !cats.any((c) => c.id == _category)) _category = null;

    return FormScaffold(
      title: t == null ? 'Gelir / gider ekle' : (t!.skipped ? 'Atlanan dönem' : 'Hareketi düzenle'),
      onDelete: t == null ? null : () => n.delete(Tables.transactions, t!.id),
      onSave: () async {
        if (_account == null) throw 'Önce Ayarlar > Hesaplar bölümünden hesap ekleyin.';
        final base = t;
        await n.upsertOne(
          Tables.transactions,
          Txn(
            id: base?.id ?? newId(),
            date: _date,
            accountId: _account!,
            direction: _dir,
            amount: amountOf(_amount)!,
            categoryId: _category,
            note: _note.text.trim(),
            statementId: base?.statementId,
            loanId: base?.loanId,
            loanInstallmentNo: base?.loanInstallmentNo,
            recurringId: base?.recurringId,
            recurringPeriod: base?.recurringPeriod,
            plannedId: base?.plannedId,
            skipped: base?.skipped ?? false,
            createdAt: base?.createdAt ?? DateTime.now().toUtc(),
          ).toJson(),
        );
      },
      children: [
        if (linked)
          Text(
            '${_txnTitle(data, t!)} kaydı. Silerseniz ilgili ödeme/tahsilat yeniden bekleyen olarak görünür.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (!linked)
          SegmentedButton<Direction>(
            segments: const [
              ButtonSegment(value: Direction.expense, label: Text('Gider'), icon: Icon(Icons.north_east)),
              ButtonSegment(value: Direction.income, label: Text('Gelir'), icon: Icon(Icons.south_west)),
            ],
            selected: {_dir},
            onSelectionChanged: (s) => setState(() => _dir = s.first),
          ),
        if (!linked)
          Text(
            'Kredi kartıyla yapılan harcamaları buraya girmeyin; onlar kart ekstresiyle ödendiğinde çıkış olur. '
            'POS satışları POS ekranından girilir.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        AmountField(controller: _amount, label: 'Tutar'),
        FieldRow(
          children: [
            DateField(label: 'Tarih', value: _date, last: today, onChanged: (d) => setState(() => _date = d)),
            DropdownButtonFormField<String>(
              initialValue: _account,
              decoration: const InputDecoration(labelText: 'Hesap'),
              items: [for (final a in data.accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
              onChanged: (v) => setState(() => _account = v),
              validator: (v) => v == null ? 'Hesap seçin' : null,
            ),
          ],
        ),
        if (!linked)
          DropdownButtonFormField<String?>(
            key: ValueKey(_dir),
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Kategori'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Kategorisiz')),
              for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() => _category = v),
          ),
        TextFormField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Açıklama'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Düzenli

class _RecurringTab extends StatelessWidget {
  const _RecurringTab({required this.data});

  final FinanceData data;

  @override
  Widget build(BuildContext context) {
    final items = [...data.recurring]
      ..sort((a, b) {
        if (a.active != b.active) return a.active ? -1 : 1;
        return a.dayOfMonth.compareTo(b.dayOfMonth);
      });
    var monthlyOut = 0, monthlyIn = 0;
    for (final r in items.where((r) => r.active && r.endPeriod == null)) {
      final perMonth = r.amount ~/ r.everyMonths;
      r.direction == Direction.income ? monthlyIn += perMonth : monthlyOut += perMonth;
    }
    return PageBody(
      maxWidth: 1000,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 8,
          children: [
            Text('Aylık ortalama: gider ${money(monthlyOut)} · gelir ${money(monthlyIn)}'),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Düzenli kalem ekle'),
              onPressed: () => showFormSheet(context, const RecurringForm()),
            ),
          ],
        ),
        SectionCard(
          child: items.isEmpty
              ? const EmptyState(
                  icon: Icons.autorenew,
                  title: 'Düzenli kalem yok',
                  message: 'Kira, maaş, SGK, vergi gibi her ay tekrar eden ödemeleri ekleyin.',
                )
              : Column(
                  children: [
                    for (final r in items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => showFormSheet(context, RecurringForm(item: r)),
                        leading: Icon(r.cardId != null ? Icons.credit_card : Icons.autorenew),
                        title: Text(r.name + (r.active ? '' : ' (pasif)')),
                        subtitle: Text(
                          [
                            'Her ${r.everyMonths == 1 ? 'ay' : '${r.everyMonths} ayda bir'} ${r.dayOfMonth}\'inde',
                            if (r.cardId != null) '${data.card(r.cardId!)?.label ?? 'kart'} ile',
                            data.category(r.categoryId)?.name ?? '',
                            if (r.endPeriod != null) '${monthShort(r.endPeriod!)} bitiş',
                          ].where((s) => s.isNotEmpty).join(' · '),
                        ),
                        trailing: MoneyText(r.direction == Direction.income ? r.amount : -r.amount, signed: true, colored: true),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class RecurringForm extends ConsumerStatefulWidget {
  const RecurringForm({super.key, this.item});

  final RecurringItem? item;

  @override
  ConsumerState<RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends ConsumerState<RecurringForm> {
  RecurringItem? get r => widget.item;
  late Direction _dir = r?.direction ?? Direction.expense;
  late final _name = TextEditingController(text: r?.name ?? '');
  late final _amount = amountController(r?.amount);
  late final _day = TextEditingController(text: '${r?.dayOfMonth ?? 1}');
  late int _every = r?.everyMonths ?? 1;
  late YearMonth _start = r?.startPeriod ?? YearMonth.of(ref.read(todayProvider));
  late YearMonth? _end = r?.endPeriod;
  late String? _category = r?.categoryId;
  late String? _card = r?.cardId;
  late String? _account = r?.accountId;
  late bool _active = r?.active ?? true;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    final today = ref.read(todayProvider);
    final cats = data.categories.where((c) => c.direction == _dir).toList();
    if (_category != null && !cats.any((c) => c.id == _category)) _category = null;
    if (_dir == Direction.income) _card = null;

    return FormScaffold(
      title: r == null ? 'Düzenli kalem' : 'Düzenli kalemi düzenle',
      onDelete: r == null
          ? null
          : () async {
              if (data.transactions.any((t) => t.recurringId == r!.id)) {
                throw 'Bu kaleme bağlı ödeme kaydı var. Silmek yerine pasif yapın veya bitiş ayı girin.';
              }
              await n.delete(Tables.recurring, r!.id);
            },
      onSave: () async {
        if (_end != null && _end! < _start) throw 'Bitiş ayı başlangıçtan önce olamaz.';
        await n.upsertOne(
          Tables.recurring,
          RecurringItem(
            id: r?.id ?? newId(),
            name: _name.text.trim(),
            direction: _dir,
            amount: amountOf(_amount)!,
            dayOfMonth: int.parse(_day.text),
            everyMonths: _every,
            startPeriod: _start,
            endPeriod: _end,
            categoryId: _category,
            cardId: _card,
            accountId: _card == null ? _account : null,
            active: _active,
          ).toJson(),
        );
      },
      children: [
        SegmentedButton<Direction>(
          segments: const [
            ButtonSegment(value: Direction.expense, label: Text('Gider')),
            ButtonSegment(value: Direction.income, label: Text('Gelir')),
          ],
          selected: {_dir},
          onSelectionChanged: (s) => setState(() => _dir = s.first),
        ),
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Ad', hintText: 'ör. Dükkan kirası'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
        ),
        FieldRow(
          children: [
            AmountField(controller: _amount, label: 'Tutar'),
            IntField(controller: _day, label: 'Ayın kaçında', min: 1, max: 31),
            DropdownButtonFormField<int>(
              initialValue: _every,
              decoration: const InputDecoration(labelText: 'Sıklık'),
              items: const [
                DropdownMenuItem(value: 1, child: Text('Her ay')),
                DropdownMenuItem(value: 2, child: Text('2 ayda bir')),
                DropdownMenuItem(value: 3, child: Text('3 ayda bir')),
                DropdownMenuItem(value: 6, child: Text('6 ayda bir')),
                DropdownMenuItem(value: 12, child: Text('Yılda bir')),
              ],
              onChanged: (v) => setState(() => _every = v ?? 1),
            ),
          ],
        ),
        FieldRow(
          children: [
            MonthField(label: 'İlk ay', value: _start, center: YearMonth.of(today), onChanged: (v) => setState(() => _start = v)),
            DropdownButtonFormField<YearMonth?>(
              initialValue: _end,
              decoration: const InputDecoration(labelText: 'Bitiş ayı'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Süresiz')),
                for (var i = 0; i <= 36; i++) DropdownMenuItem(value: _start.plus(i), child: Text(monthTr(_start.plus(i)))),
                if (_end != null && (_end! < _start || _end!.diff(_start) > 36)) DropdownMenuItem(value: _end, child: Text(monthTr(_end!))),
              ],
              onChanged: (v) => setState(() => _end = v),
            ),
          ],
        ),
        DropdownButtonFormField<String?>(
          key: ValueKey(_dir),
          initialValue: _category,
          decoration: const InputDecoration(labelText: 'Kategori'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Kategorisiz')),
            for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name)),
          ],
          onChanged: (v) => setState(() => _category = v),
        ),
        if (_dir == Direction.expense)
          DropdownButtonFormField<String?>(
            initialValue: _card,
            decoration: const InputDecoration(
              labelText: 'Nasıl ödeniyor?',
              helperText: 'Karttan çekiliyorsa kasadan değil o kartın ekstresinden düşülür',
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('Hesaptan (havale / otomatik ödeme)')),
              for (final c in data.cards.where((c) => c.active || c.id == _card))
                DropdownMenuItem(value: c.id, child: Text('Kart: ${c.label}')),
            ],
            onChanged: (v) => setState(() => _card = v),
          ),
        if (_card == null)
          DropdownButtonFormField<String?>(
            initialValue: _account,
            decoration: const InputDecoration(labelText: 'Hesap'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Varsayılan hesap')),
              for (final a in data.accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
            ],
            onChanged: (v) => setState(() => _account = v),
          ),
        if (r != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Aktif'),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Planlı

class _PlannedTab extends StatelessWidget {
  const _PlannedTab({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final done = {for (final t in data.transactions) ?t.plannedId};
    final open = data.planned.where((p) => !done.contains(p.id)).toList()..sort((a, b) => a.date.compareTo(b.date));
    final closed = data.planned.where((p) => done.contains(p.id)).toList()..sort((a, b) => b.date.compareTo(a.date));
    final fin = context.fin;
    return PageBody(
      maxWidth: 1000,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Planlı kalem ekle'),
            onPressed: () => showFormSheet(context, const PlannedForm()),
          ),
        ),
        SectionCard(
          title: 'Bekleyen',
          child: open.isEmpty
              ? const Text('Bekleyen planlı kalem yok. Vergi, tedarikçi ödemesi, beklenen havale gibi tek seferlik kalemleri ekleyin.')
              : Column(
                  children: [
                    for (final p in open)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => showFormSheet(context, PlannedForm(item: p)),
                        title: Row(
                          children: [
                            Flexible(child: Text(p.name)),
                            if (p.date.isBefore(today)) ...[const SizedBox(width: 6), Tag('Gecikmiş', color: fin.expense)],
                          ],
                        ),
                        subtitle: Text([dateTr(p.date), data.category(p.categoryId)?.name ?? ''].where((s) => s.isNotEmpty).join(' · ')),
                        trailing: MoneyText(p.direction == Direction.income ? p.amount : -p.amount, signed: true, colored: true),
                      ),
                  ],
                ),
        ),
        if (closed.isNotEmpty)
          SectionCard(
            title: 'Gerçekleşen',
            child: Column(
              children: [
                for (final p in closed.take(30))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(p.name),
                    subtitle: Text(dateTr(p.date)),
                    trailing: MoneyText(p.direction == Direction.income ? p.amount : -p.amount, signed: true),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class PlannedForm extends ConsumerStatefulWidget {
  const PlannedForm({super.key, this.item});

  final PlannedItem? item;

  @override
  ConsumerState<PlannedForm> createState() => _PlannedFormState();
}

class _PlannedFormState extends ConsumerState<PlannedForm> {
  PlannedItem? get p => widget.item;
  late Direction _dir = p?.direction ?? Direction.expense;
  late final _name = TextEditingController(text: p?.name ?? '');
  late final _amount = amountController(p?.amount);
  late DateTime _date = p?.date ?? ref.read(todayProvider);
  late String? _category = p?.categoryId;
  late String? _account = p?.accountId;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    final cats = data.categories.where((c) => c.direction == _dir).toList();
    if (_category != null && !cats.any((c) => c.id == _category)) _category = null;
    return FormScaffold(
      title: p == null ? 'Planlı kalem' : 'Planlı kalemi düzenle',
      onDelete: p == null
          ? null
          : () async {
              if (data.transactions.any((t) => t.plannedId == p!.id)) throw 'Bu kalem gerçekleşmiş olarak işaretli. Önce hareketi silin.';
              await n.delete(Tables.planned, p!.id);
            },
      onSave: () => n.upsertOne(
        Tables.planned,
        PlannedItem(
          id: p?.id ?? newId(),
          name: _name.text.trim(),
          direction: _dir,
          amount: amountOf(_amount)!,
          date: _date,
          categoryId: _category,
          accountId: _account,
        ).toJson(),
      ),
      children: [
        SegmentedButton<Direction>(
          segments: const [
            ButtonSegment(value: Direction.expense, label: Text('Ödeme')),
            ButtonSegment(value: Direction.income, label: Text('Tahsilat')),
          ],
          selected: {_dir},
          onSelectionChanged: (s) => setState(() => _dir = s.first),
        ),
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Ad', hintText: 'ör. KDV ödemesi'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
        ),
        FieldRow(
          children: [
            AmountField(controller: _amount, label: 'Tutar'),
            DateField(label: 'Beklenen tarih', value: _date, onChanged: (d) => setState(() => _date = d)),
          ],
        ),
        FieldRow(
          children: [
            DropdownButtonFormField<String?>(
              key: ValueKey(_dir),
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Kategori'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Kategorisiz')),
                for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _category = v),
            ),
            DropdownButtonFormField<String?>(
              initialValue: _account,
              decoration: const InputDecoration(labelText: 'Hesap'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Varsayılan hesap')),
                for (final a in data.accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (v) => setState(() => _account = v),
            ),
          ],
        ),
      ],
    );
  }
}
