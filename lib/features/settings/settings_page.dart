import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/state.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/forms.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../engine/obligations.dart';
import '../shared/pay_dialog.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final repo = ref.read(repositoryProvider);
        return PageBody(
          maxWidth: 900,
          children: [
            _AccountsSection(data: data),
            _GeneralSection(settings: data.settings),
            _BanksSection(data: data),
            _CategoriesSection(data: data),
            if (!repo.isDemo)
              SectionCard(
                title: 'Oturum',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.logout),
                    label: const Text('Çıkış yap'),
                    onPressed: () => Supabase.instance.client.auth.signOut(),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Hesaplar

class _AccountsSection extends ConsumerWidget {
  const _AccountsSection({required this.data});

  final FinanceData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final opening = openingCash(data, today);
    return SectionCard(
      title: 'Hesaplar ve güncel bakiye',
      trailing: TextButton.icon(
        icon: const Icon(Icons.add),
        label: const Text('Hesap'),
        onPressed: () => showFormSheet(context, const AccountForm()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Bankadaki gerçek bakiyeyi ara ara girin. Program, girilen bakiyenin ertesinden itibaren kaydedilen '
            'hareketleri ve POS geçişlerini ekleyerek bugünkü nakdi hesaplar; sapmalar her güncellemede sıfırlanır.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (data.accounts.isEmpty)
            const EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Henüz hesap yok',
              message: 'Önce firmanın banka hesabını ekleyin.',
            ),
          for (final a in data.accounts)
            Builder(
              builder: (context) {
                final s = latestSnapshot(data, a.id);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(a.kind == AccountKind.bank ? Icons.account_balance : Icons.payments_outlined),
                  title: Text(a.name + (a.active ? '' : ' (pasif)')),
                  subtitle: Text(s == null ? 'Bakiye girilmedi' : 'Son bakiye ${money(s.balance)} · ${dateTr(s.date)} gün sonu'),
                  onTap: () => showFormSheet(context, AccountForm(account: a)),
                  trailing: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      MoneyText(opening.byAccount[a.id] ?? 0, style: const TextStyle(fontWeight: FontWeight.w600)),
                      OutlinedButton(
                        onPressed: () => showFormSheet(context, SnapshotForm(account: a)),
                        child: const Text('Bakiye gir'),
                      ),
                    ],
                  ),
                );
              },
            ),
          if (data.accounts.isNotEmpty) ...[
            const Divider(),
            Row(
              children: [
                const Expanded(
                  child: Text('Bugünkü toplam nakit', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                MoneyText(opening.total, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class AccountForm extends ConsumerStatefulWidget {
  const AccountForm({super.key, this.account});

  final Account? account;

  @override
  ConsumerState<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends ConsumerState<AccountForm> {
  late final _name = TextEditingController(text: widget.account?.name ?? '');
  late AccountKind _kind = widget.account?.kind ?? AccountKind.bank;
  late bool _active = widget.account?.active ?? true;
  final _opening = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final a = widget.account;
    final n = ref.read(financeProvider.notifier);
    final today = ref.read(todayProvider);
    return FormScaffold(
      title: a == null ? 'Yeni hesap' : 'Hesabı düzenle',
      onDelete: a == null
          ? null
          : () async {
              final d = ref.read(financeProvider).value!;
              if (d.transactions.any((t) => t.accountId == a.id) || d.terminals.any((t) => t.accountId == a.id)) {
                throw 'Bu hesaba bağlı hareket veya POS var. Silmek yerine pasif yapın.';
              }
              await n.delete(Tables.accounts, a.id);
            },
      onSave: () async {
        final acc = Account(id: a?.id ?? newId(), name: _name.text.trim(), kind: _kind, active: _active);
        await n.upsertOne(Tables.accounts, acc.toJson());
        final bal = amountOf(_opening);
        if (a == null && bal != null) {
          await n.upsertOne(
            Tables.snapshots,
            BalanceSnapshot(id: newId(), accountId: acc.id, date: today, balance: bal, takenAt: DateTime.now().toUtc()).toJson(),
          );
        }
      },
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Hesap adı', hintText: 'ör. Ticari vadesiz hesap'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
        ),
        SegmentedButton<AccountKind>(
          segments: [for (final k in AccountKind.values) ButtonSegment(value: k, label: Text(k.label))],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
        if (a == null)
          AmountField(
            controller: _opening,
            label: 'Bugünkü bakiye',
            required: false,
            allowZero: true,
            helper: 'Boş bırakırsanız sonra girebilirsiniz',
          ),
        if (a != null)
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

class SnapshotForm extends ConsumerStatefulWidget {
  const SnapshotForm({super.key, required this.account});

  final Account account;

  @override
  ConsumerState<SnapshotForm> createState() => _SnapshotFormState();
}

class _SnapshotFormState extends ConsumerState<SnapshotForm> {
  final _amount = TextEditingController();
  late DateTime _date = ref.read(todayProvider);

  @override
  Widget build(BuildContext context) {
    final today = ref.read(todayProvider);
    return FormScaffold(
      title: '${widget.account.name}: bakiye',
      onSave: () => ref
          .read(financeProvider.notifier)
          .upsertOne(
            Tables.snapshots,
            BalanceSnapshot(
              id: newId(),
              accountId: widget.account.id,
              date: _date,
              balance: amountOf(_amount)!,
              takenAt: DateTime.now().toUtc(),
            ).toJson(),
          ),
      children: [
        const Text(
          'Banka uygulamasında gördüğünüz bakiyeyi girin. Bu tarihe kadar olan tüm hareketlerin bakiyede olduğu kabul edilir; '
          'bundan sonra kaydettiğiniz ödemeler bakiyeden düşülür.',
        ),
        AmountField(controller: _amount, label: 'Bakiye', allowZero: true),
        DateField(label: 'Tarih', value: _date, last: today, onChanged: (d) => setState(() => _date = d)),
      ],
    );
  }
}

// ---------------------------------------------------------------- Genel

class _GeneralSection extends ConsumerStatefulWidget {
  const _GeneralSection({required this.settings});

  final AppSettings settings;

  @override
  ConsumerState<_GeneralSection> createState() => _GeneralSectionState();
}

class _GeneralSectionState extends ConsumerState<_GeneralSection> {
  final _key = GlobalKey<FormState>();
  late final _firm = TextEditingController(text: widget.settings.firmName);
  late final _buffer = amountController(widget.settings.safetyBuffer);
  late final _tax = TextEditingController(text: rateInput(widget.settings.interestTaxRate));
  late final _prudence = TextEditingController(text: rateInput(widget.settings.posPrudence));
  late final _days = TextEditingController(text: '${widget.settings.reminderDaysBefore}');
  late final _hour = TextEditingController(text: '${widget.settings.reminderHour}');

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Genel ayarlar',
      child: Form(
        key: _key,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _firm,
              decoration: const InputDecoration(labelText: 'Firma adı'),
            ),
            const SizedBox(height: 14),
            FieldRow(
              children: [
                AmountField(
                  controller: _buffer,
                  label: 'Güvenlik nakdi',
                  allowZero: true,
                  helper: 'Kasada her zaman kalması gereken tutar',
                ),
                RateField(controller: _prudence, label: 'POS tahmin ihtiyat payı', helper: 'Gelecek satış tahmininden düşülür'),
              ],
            ),
            const SizedBox(height: 14),
            RateField(
              controller: _tax,
              label: 'Kart faizi vergi oranı',
              helper: 'Faiz tahminine eklenir (BSMV/KKDF vb. toplam). Bankanızın uyguladığı oranı girin.',
            ),
            const SizedBox(height: 14),
            FieldRow(
              children: [
                IntField(controller: _days, label: 'Kaç gün önce hatırlat', min: 0, max: 15),
                IntField(controller: _hour, label: 'Hatırlatma saati', min: 6, max: 22),
              ],
            ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () {
                  if (!_key.currentState!.validate()) return;
                  final s = widget.settings.copyWith(
                    firmName: _firm.text.trim(),
                    safetyBuffer: amountOf(_buffer) ?? 0,
                    interestTaxRate: parseRate(_tax.text),
                    posPrudence: parseRate(_prudence.text),
                    reminderDaysBefore: int.parse(_days.text),
                    reminderHour: int.parse(_hour.text),
                  );
                  runGuarded(context, () => ref.read(financeProvider.notifier).saveSettings(s), success: 'Ayarlar kaydedildi');
                },
                child: const Text('Kaydet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Bankalar

class _BanksSection extends StatelessWidget {
  const _BanksSection({required this.data});

  final FinanceData data;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Bankalar',
      trailing: TextButton.icon(
        icon: const Icon(Icons.add),
        label: const Text('Banka'),
        onPressed: () => showFormSheet(context, const BankForm()),
      ),
      child: Column(
        children: [
          if (data.banks.isEmpty) const Text('Kart eklemeden önce kartın bankasını ekleyin.'),
          for (final b in data.banks)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(b.name),
              subtitle: Text(
                '${data.cards.where((c) => c.bankId == b.id).length} kart · '
                '${b.sharedLimit == null ? 'ortak limit yok' : 'ortak limit ${money(b.sharedLimit!)}'}',
              ),
              trailing: const Icon(Icons.edit_outlined, size: 18),
              onTap: () => showFormSheet(context, BankForm(bank: b)),
            ),
        ],
      ),
    );
  }
}

class BankForm extends ConsumerStatefulWidget {
  const BankForm({super.key, this.bank});

  final Bank? bank;

  @override
  ConsumerState<BankForm> createState() => _BankFormState();
}

class _BankFormState extends ConsumerState<BankForm> {
  late final _name = TextEditingController(text: widget.bank?.name ?? '');
  late final _limit = amountController(widget.bank?.sharedLimit);

  @override
  Widget build(BuildContext context) {
    final b = widget.bank;
    final n = ref.read(financeProvider.notifier);
    return FormScaffold(
      title: b == null ? 'Yeni banka' : 'Bankayı düzenle',
      onDelete: b == null
          ? null
          : () async {
              if (ref.read(financeProvider).value!.cards.any((c) => c.bankId == b.id)) {
                throw 'Bu bankaya bağlı kart var, önce kartları silin.';
              }
              await n.delete(Tables.banks, b.id);
            },
      onSave: () => n.upsertOne(Tables.banks, Bank(id: b?.id ?? newId(), name: _name.text.trim(), sharedLimit: amountOf(_limit)).toJson()),
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Banka adı'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
        ),
        AmountField(
          controller: _limit,
          label: 'Ortak firma limiti',
          required: false,
          helper: 'Bu bankadaki kartlar tek limiti paylaşıyorsa girin. Kendi limiti olan kartlar bundan sayılmaz.',
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Kategoriler

class _CategoriesSection extends StatelessWidget {
  const _CategoriesSection({required this.data});

  final FinanceData data;

  @override
  Widget build(BuildContext context) {
    Widget group(Direction d) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in data.categories.where((c) => c.direction == d))
          ActionChip(
            label: Text(c.name),
            onPressed: () => showFormSheet(context, CategoryForm(category: c)),
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 16),
          label: const Text('Ekle'),
          onPressed: () => showFormSheet(context, CategoryForm(direction: d)),
        ),
      ],
    );
    return SectionCard(
      title: 'Kategoriler',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Gider'),
          const SizedBox(height: 6),
          group(Direction.expense),
          const SizedBox(height: 14),
          const Text('Gelir'),
          const SizedBox(height: 6),
          group(Direction.income),
        ],
      ),
    );
  }
}

class CategoryForm extends ConsumerStatefulWidget {
  const CategoryForm({super.key, this.category, this.direction = Direction.expense});

  final Category? category;
  final Direction direction;

  @override
  ConsumerState<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends ConsumerState<CategoryForm> {
  late final _name = TextEditingController(text: widget.category?.name ?? '');

  @override
  Widget build(BuildContext context) {
    final c = widget.category;
    final n = ref.read(financeProvider.notifier);
    return FormScaffold(
      title: c == null ? 'Yeni ${widget.direction.label.toLowerCase()} kategorisi' : 'Kategoriyi düzenle',
      onDelete: c == null ? null : () => n.delete(Tables.categories, c.id),
      onSave: () => n.upsertOne(
        Tables.categories,
        Category(id: c?.id ?? newId(), name: _name.text.trim(), direction: c?.direction ?? widget.direction).toJson(),
      ),
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Ad'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Ad girin' : null,
        ),
      ],
    );
  }
}
