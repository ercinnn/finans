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
import '../../engine/pos_engine.dart';
import '../shared/pay_dialog.dart';

class PosPage extends StatelessWidget {
  const PosPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final today = ref.watch(todayProvider);
        final ym = YearMonth.of(today);
        final activePlans = data.posPlans.where((p) => data.terminal(p.terminalId)?.active ?? false).toList();

        if (data.terminals.isEmpty) {
          return EmptyState(
            icon: Icons.point_of_sale_outlined,
            title: 'POS cihazı tanımlı değil',
            message: 'POS cihazınızı ve satış türlerini (tek çekim, taksit) komisyon ve bloke süresiyle ekleyin.',
            action: FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('POS ekle'),
              onPressed: () => showFormSheet(context, const TerminalForm()),
            ),
          );
        }

        var gross = 0, commission = 0;
        for (final s in data.posSales.where((s) => ym.contains(s.saleDate))) {
          gross += s.grossAmount;
          commission += posCommission(s.grossAmount, s.commissionRate);
        }
        final payouts = actualPayouts(data);
        var received = 0, pending = 0;
        final upcoming = <DateTime, int>{};
        for (final p in payouts) {
          if (ym.contains(p.date) && p.date.isBefore(today)) received += p.amount;
          if (!p.date.isBefore(today)) {
            pending += p.amount;
            if (p.date.isBefore(addDays(today, 31))) upcoming[p.date] = (upcoming[p.date] ?? 0) + p.amount;
          }
        }
        final rate = posRunRate(data, today);

        final recentDays = <DateTime, List<PosSale>>{};
        for (final s in data.posSales) {
          if (s.saleDate.isBefore(addDays(today, -30))) continue;
          (recentDays[s.saleDate] ??= []).add(s);
        }
        final dayKeys = recentDays.keys.toList()..sort((a, b) => b.compareTo(a));

        return PageBody(
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.add_chart),
                  label: const Text('Gün sonu gir'),
                  onPressed: activePlans.isEmpty ? null : () => showFormSheet(context, const DailySalesForm()),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Aylık satış tahmini'),
                  onPressed: () => showFormSheet(context, const TargetForm()),
                ),
              ],
            ),
            TileGrid(
              children: [
                StatTile(
                  label: '${monthTr(ym)} brüt satış',
                  value: MoneyText(gross),
                  sub: 'Komisyon ${money(commission)}',
                  icon: Icons.shopping_bag_outlined,
                ),
                StatTile(label: 'Bu ay hesaba geçen', value: MoneyText(received), icon: Icons.south_west, color: context.fin.income),
                StatTile(label: 'Geçmesi beklenen (bloke)', value: MoneyText(pending), icon: Icons.hourglass_bottom),
                StatTile(
                  label: 'Günlük ortalama (90 gün)',
                  value: rate.observedDays == 0 ? const Text('—') : MoneyText(rate.daily.round()),
                  sub: rate.reliable ? '${rate.observedDays} günlük veri' : 'Tahmin için en az 7 günlük satış gerekir',
                  icon: Icons.trending_up,
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, c) {
                final left = SectionCard(
                  title: 'Önümüzdeki 30 günde hesaba geçecek',
                  child: upcoming.isEmpty
                      ? const Text('Bekleyen geçiş yok.')
                      : Column(
                          children: [
                            for (final d in upcoming.keys.toList()..sort())
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(dateLong(d)),
                                trailing: MoneyText(upcoming[d]!, colored: true),
                              ),
                          ],
                        ),
                );
                final right = SectionCard(
                  title: 'Son 30 gün satışlar',
                  child: dayKeys.isEmpty
                      ? const Text('Satış girilmedi.')
                      : Column(
                          children: [
                            for (final d in dayKeys)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(dateLong(d)),
                                subtitle: Text(
                                  recentDays[d]!
                                      .map((s) => '${data.posPlan(s.planId)?.name ?? '?'} ${moneyShort(s.grossAmount)}')
                                      .join(' · '),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MoneyText(recentDays[d]!.fold(0, (a, s) => a + s.grossAmount)),
                                    IconButton(
                                      tooltip: 'Bu günü düzenle',
                                      icon: const Icon(Icons.edit_outlined, size: 18),
                                      onPressed: () => showFormSheet(context, DailySalesForm(date: d)),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                );
                if (c.maxWidth < 800) return Column(children: [left, const SizedBox(height: 16), right]);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 16),
                    Expanded(child: right),
                  ],
                );
              },
            ),
            SectionCard(
              title: 'POS cihazları ve satış türleri',
              trailing: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('POS'),
                onPressed: () => showFormSheet(context, const TerminalForm()),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final t in data.terminals) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.point_of_sale),
                      title: Text(t.name + (t.active ? '' : ' (pasif)')),
                      subtitle: Text(
                        '${t.bankName.isEmpty ? '' : '${t.bankName} · '}${data.account(t.accountId)?.name ?? ''} hesabına geçer',
                      ),
                      trailing: Wrap(
                        children: [
                          TextButton(
                            onPressed: () => showFormSheet(context, PlanForm(terminal: t)),
                            child: const Text('Satış türü ekle'),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () => showFormSheet(context, TerminalForm(terminal: t)),
                          ),
                        ],
                      ),
                    ),
                    for (final p in data.posPlans.where((p) => p.terminalId == t.id))
                      Padding(
                        padding: const EdgeInsets.only(left: 40),
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(p.name),
                          subtitle: Text(
                            'Komisyon ${percent(p.commissionRate)} · ${p.blockDays} gün bloke · '
                            '${p.installments > 1 ? '${p.installments} taksit, ${p.payoutMode.label.toLowerCase()}' : 'tek çekim'}',
                          ),
                          trailing: const Icon(Icons.edit_outlined, size: 16),
                          onTap: () => showFormSheet(context, PlanForm(terminal: t, plan: p)),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class TerminalForm extends ConsumerStatefulWidget {
  const TerminalForm({super.key, this.terminal});

  final PosTerminal? terminal;

  @override
  ConsumerState<TerminalForm> createState() => _TerminalFormState();
}

class _TerminalFormState extends ConsumerState<TerminalForm> {
  PosTerminal? get t => widget.terminal;
  late final _name = TextEditingController(text: t?.name ?? '');
  late final _bank = TextEditingController(text: t?.bankName ?? '');
  late String? _account = t?.accountId;
  late bool _active = t?.active ?? true;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    _account ??= data.defaultAccountId;
    return FormScaffold(
      title: t == null ? 'Yeni POS' : 'POS düzenle',
      onDelete: t == null
          ? null
          : () async {
              final planIds = data.posPlans.where((p) => p.terminalId == t!.id).map((p) => p.id).toSet();
              if (data.posSales.any((s) => planIds.contains(s.planId))) throw 'Bu POS\'a ait satış var. Silmek yerine pasif yapın.';
              await n.delete(Tables.terminals, t!.id);
            },
      onSave: () async {
        if (_account == null) throw 'Önce Ayarlar > Hesaplar bölümünden hesap ekleyin.';
        await n.upsertOne(
          Tables.terminals,
          PosTerminal(
            id: t?.id ?? newId(),
            name: _name.text.trim(),
            bankName: _bank.text.trim(),
            accountId: _account!,
            active: _active,
          ).toJson(),
        );
      },
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'POS adı', hintText: 'ör. Mağaza POS'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
        ),
        TextFormField(
          controller: _bank,
          decoration: const InputDecoration(labelText: 'Banka'),
        ),
        DropdownButtonFormField<String>(
          initialValue: _account,
          decoration: const InputDecoration(labelText: 'Tahsilatın geçtiği hesap'),
          items: [for (final a in data.accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
          onChanged: (v) => setState(() => _account = v),
          validator: (v) => v == null ? 'Hesap seçin' : null,
        ),
        if (t != null)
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

class PlanForm extends ConsumerStatefulWidget {
  const PlanForm({super.key, required this.terminal, this.plan});

  final PosTerminal terminal;
  final PosPlan? plan;

  @override
  ConsumerState<PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends ConsumerState<PlanForm> {
  PosPlan? get p => widget.plan;
  late final _name = TextEditingController(text: p?.name ?? 'Tek çekim');
  late final _inst = TextEditingController(text: '${p?.installments ?? 1}');
  late final _rate = TextEditingController(text: p == null ? '' : rateInput(p!.commissionRate));
  late final _block = TextEditingController(text: '${p?.blockDays ?? 1}');
  late PayoutMode _mode = p?.payoutMode ?? PayoutMode.lump;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    final inst = int.tryParse(_inst.text) ?? 1;
    return FormScaffold(
      title: '${widget.terminal.name}: satış türü',
      onDelete: p == null
          ? null
          : () async {
              if (data.posSales.any((s) => s.planId == p!.id)) throw 'Bu satış türüyle girilmiş satış var, silinemez.';
              await n.delete(Tables.posPlans, p!.id);
            },
      onSave: () => n.upsertOne(
        Tables.posPlans,
        PosPlan(
          id: p?.id ?? newId(),
          terminalId: widget.terminal.id,
          name: _name.text.trim(),
          installments: int.parse(_inst.text),
          commissionRate: parseRate(_rate.text)!,
          blockDays: int.parse(_block.text),
          payoutMode: int.parse(_inst.text) > 1 ? _mode : PayoutMode.lump,
        ).toJson(),
      ),
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Ad', hintText: 'ör. 3 taksit'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
        ),
        FieldRow(
          children: [
            TextFormField(
              controller: _inst,
              decoration: const InputDecoration(labelText: 'Taksit sayısı', helperText: 'Tek çekim için 1'),
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              validator: (v) {
                final k = int.tryParse(v ?? '');
                return k == null || k < 1 || k > 36 ? '1-36 arası' : null;
              },
            ),
            RateField(controller: _rate, label: 'Komisyon oranı', max: 30),
            IntField(controller: _block, label: 'Bloke (gün)', min: 0, max: 365, helper: 'Hesaba geçiş süresi'),
          ],
        ),
        if (inst > 1)
          SegmentedButton<PayoutMode>(
            segments: [for (final m in PayoutMode.values) ButtonSegment(value: m, label: Text(m.label))],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
        Text(
          'Bloke süresi takvim günüdür. Aylık ödemede ilk taksit bloke sonunda, sonrakiler 30\'ar gün arayla geçer. '
          'Oranı değiştirmek geçmiş satışları etkilemez.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Bir günün tüm satış türleri tek formda. Var olan gün açılırsa düzenlenir.
class DailySalesForm extends ConsumerStatefulWidget {
  const DailySalesForm({super.key, this.date});

  final DateTime? date;

  @override
  ConsumerState<DailySalesForm> createState() => _DailySalesFormState();
}

class _DailySalesFormState extends ConsumerState<DailySalesForm> {
  late DateTime _date = widget.date ?? ref.read(todayProvider);
  final Map<String, TextEditingController> _ctrl = {};
  DateTime? _loadedFor;

  void _load(FinanceData data) {
    if (_loadedFor == _date) return;
    _loadedFor = _date;
    for (final c in _ctrl.values) {
      c.text = '';
    }
    for (final s in data.posSales.where((s) => sameDay(s.saleDate, _date))) {
      (_ctrl[s.planId] ??= TextEditingController()).text = amountInput(s.grossAmount);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    final today = ref.read(todayProvider);
    _load(data);
    final plans = data.posPlans.where((p) => data.terminal(p.terminalId)?.active ?? false).toList();
    final existing = {for (final s in data.posSales.where((s) => sameDay(s.saleDate, _date))) s.planId: s};

    return FormScaffold(
      title: 'Gün sonu POS satışı',
      onSave: () async {
        final upserts = <Map<String, dynamic>>[];
        for (final p in plans) {
          final amount = amountOf(_ctrl[p.id] ??= TextEditingController());
          final old = existing[p.id];
          if (amount == null || amount == 0) {
            if (old != null) await n.delete(Tables.posSales, old.id);
            continue;
          }
          upserts.add(
            PosSale(
              id: old?.id ?? newId(),
              planId: p.id,
              saleDate: _date,
              grossAmount: amount,
              // Düzenlemede ilk kayıttaki oranlar korunur.
              commissionRate: old?.commissionRate ?? p.commissionRate,
              blockDays: old?.blockDays ?? p.blockDays,
              installments: old?.installments ?? p.installments,
              payoutMode: old?.payoutMode ?? p.payoutMode,
            ).toJson(),
          );
        }
        await n.upsert(Tables.posSales, upserts);
      },
      children: [
        DateField(label: 'Satış günü', value: _date, last: today, onChanged: (d) => setState(() => _date = d)),
        const Text('Z raporu / gün sonu ekranındaki BRÜT tutarları girin. Komisyon ve hesaba geçiş tarihi otomatik hesaplanır.'),
        for (final p in plans)
          AmountField(
            controller: _ctrl[p.id] ??= TextEditingController(),
            label: '${data.terminal(p.terminalId)?.name} · ${p.name}',
            required: false,
            allowZero: true,
            helper: 'Komisyon ${percent(p.commissionRate)} · ${p.blockDays} gün bloke',
          ),
      ],
    );
  }
}

class TargetForm extends ConsumerStatefulWidget {
  const TargetForm({super.key});

  @override
  ConsumerState<TargetForm> createState() => _TargetFormState();
}

class _TargetFormState extends ConsumerState<TargetForm> {
  final Map<YearMonth, TextEditingController> _ctrl = {};

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(financeProvider).value!;
    final n = ref.read(financeProvider.notifier);
    final today = ref.read(todayProvider);
    final months = [for (var i = 0; i < 6; i++) YearMonth.of(today).plus(i)];
    final existing = {for (final t in data.posTargets) t.period: t};
    final rate = posRunRate(data, today);
    for (final m in months) {
      _ctrl.putIfAbsent(m, () => amountController(existing[m]?.grossAmount));
    }
    return FormScaffold(
      title: 'Aylık POS satış tahmini',
      onSave: () async {
        final ups = <Map<String, dynamic>>[];
        for (final m in months) {
          final v = amountOf(_ctrl[m]!);
          final old = existing[m];
          if (v == null) {
            if (old != null) await n.delete(Tables.posTargets, old.id);
            continue;
          }
          ups.add(PosTarget(id: old?.id ?? newId(), period: m, grossAmount: v).toJson());
        }
        await n.upsert(Tables.posTargets, ups);
      },
      children: [
        Text(
          'Boş bırakılan aylarda son 90 günün ortalaması kullanılır'
          '${rate.reliable ? ' (aylık ~${moneyShort((rate.daily * 30).round())})' : ''}. '
          'Sezonluk farkları burada girin. Tüm tahminlerden Ayarlar\'daki ihtiyat payı (${percent(data.settings.posPrudence, digits: 0)}) düşülür.',
        ),
        for (final m in months)
          AmountField(controller: _ctrl[m]!, label: '${monthTr(m)} toplam brüt satış', required: false, allowZero: true),
      ],
    );
  }
}
