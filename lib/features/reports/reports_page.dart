import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/data_view.dart';
import '../../engine/dates.dart';
import '../../services/export/file_saver.dart';
import '../../services/export/report_export.dart';

class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  YearMonth? _month;
  bool _busy = false;

  Future<void> _export(ReportInput input, {required bool pdf}) async {
    setState(() => _busy = true);
    await runGuarded(context, () async {
      if (pdf) {
        await saveFile(await buildPdf(input), '${input.fileBase}.pdf', 'application/pdf');
      } else {
        await saveFile(buildExcel(input), '${input.fileBase}.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final today = ref.watch(todayProvider);
        final month = _month ?? YearMonth.of(today);
        final input = ReportInput(data, month, today);
        final r = input.report;
        final fin = context.fin;
        return PageBody(
          maxWidth: 900,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(onPressed: () => setState(() => _month = month.plus(-1)), icon: const Icon(Icons.chevron_left)),
                Text(monthTr(month), style: Theme.of(context).textTheme.titleMedium),
                IconButton(
                  onPressed: month >= YearMonth.of(today) ? null : () => setState(() => _month = month.plus(1)),
                  icon: const Icon(Icons.chevron_right),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _export(input, pdf: false),
                  icon: const Icon(Icons.table_chart_outlined),
                  label: const Text('Excel'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _export(input, pdf: true),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('PDF'),
                ),
                if (_busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            Text(
              'Excel: Özet, Hareketler, Kartlar, Kredi ve POS sayfaları. PDF: yönetici özeti. Rakamlar nakit esaslıdır: '
              'kartla yapılan harcama, kart ödendiğinde gider olarak görünür.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            TileGrid(
              children: [
                StatTile(label: 'Giren', value: MoneyText(r.totalIn), color: fin.income),
                StatTile(label: 'Çıkan', value: MoneyText(r.totalOut), color: fin.expense),
                StatTile(label: 'Net', value: MoneyText(r.net, signed: true, colored: true)),
                if (input.forecastMonth != null)
                  StatTile(label: 'Beklenen ay sonu bakiye', value: MoneyText(input.forecastMonth!.endBalance)),
              ],
            ),
            SectionCard(
              title: 'İçerik',
              child: Column(
                children: [
                  ListTile(dense: true, title: const Text('Hareket'), trailing: Text('${r.transactions.length}')),
                  ListTile(
                    dense: true,
                    title: const Text('POS satış günü'),
                    trailing: Text('${r.sales.map((s) => s.saleDate).toSet().length}'),
                  ),
                  ListTile(dense: true, title: const Text('Kart ekstresi'), trailing: Text('${input.statements.length}')),
                  ListTile(dense: true, title: const Text('Kredi taksiti'), trailing: Text('${input.loanRows.length}')),
                  if (input.upcoming.isNotEmpty)
                    ListTile(dense: true, title: const Text('Ay sonuna kadar bekleyen kalem'), trailing: Text('${input.upcoming.length}')),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
