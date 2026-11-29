import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/format.dart';
import '../../data/models.dart';
import '../../engine/card_engine.dart';
import '../../engine/dates.dart';
import '../../engine/forecast.dart';
import '../../engine/month_report.dart';
import '../../engine/obligations.dart';
import '../../engine/pos_engine.dart';

/// Rapor için bir ayın tüm verisi.
class ReportInput {
  ReportInput(this.data, this.month, this.today) : report = monthReport(data, month, today) {
    statements = data.statements.where((s) => s.period == month).toList()..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    loanRows = [
      for (final l in data.loans)
        for (var no = 1; no <= l.installmentCount; no++)
          if (month.contains(l.dueDateOf(no))) (l, no),
    ];
    if (month >= YearMonth.of(today)) {
      final f = runForecast(data, today: today, months: month.diff(YearMonth.of(today)) + 1);
      forecastMonth = f.months.last;
      upcoming = f.events.where((e) => month.contains(e.date) && e.kind != EventKind.pos).toList();
      openingCash = f.opening.total;
    }
  }

  final FinanceData data;
  final YearMonth month;
  final DateTime today;
  final MonthReport report;
  late final List<CardStatement> statements;
  late final List<(Loan, int)> loanRows;
  MonthSummary? forecastMonth;
  List<CashEvent> upcoming = const [];
  int? openingCash;

  String get firm => data.settings.firmName.isEmpty ? 'Firma' : data.settings.firmName;
  String get fileBase => 'finans_${month.toString()}';

  bool loanPaid(Loan l, int no) => no <= l.paidBeforeCount || data.transactions.any((t) => t.loanId == l.id && t.loanInstallmentNo == no);
}

double _tl(int kurus) => kurus / 100;

// ---------------------------------------------------------------- Excel

Uint8List buildExcel(ReportInput r) {
  final x = Excel.createExcel();
  final defaultSheet = x.getDefaultSheet();
  final rep = r.report;
  final d = r.data;

  CellValue t(String s) => TextCellValue(s);
  CellValue m(int k) => DoubleCellValue(_tl(k));
  final bold = CellStyle(bold: true);

  void header(Sheet s, List<String> cols) {
    s.appendRow([for (final c in cols) t(c)]);
    for (var i = 0; i < cols.length; i++) {
      s.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: s.maxRows - 1)).cellStyle = bold;
    }
  }

  // Özet
  final o = x['Özet'];
  o.appendRow([t(r.firm)]);
  o.appendRow([t('${monthTr(r.month)} gelir-gider özeti (nakit esaslı)')]);
  o.appendRow([t('Oluşturma: ${dateTr(r.today)}')]);
  o.appendRow([]);
  header(o, ['Kalem', 'Tutar (TL)']);
  o.appendRow([t('Toplam giren (gerçekleşen)'), m(rep.totalIn)]);
  o.appendRow([t('Toplam çıkan (gerçekleşen)'), m(rep.totalOut)]);
  o.appendRow([t('Net'), m(rep.net)]);
  if (r.forecastMonth != null) {
    o.appendRow([t('Ay sonuna kadar beklenen giriş'), m(r.forecastMonth!.inflow)]);
    o.appendRow([t('Ay sonuna kadar beklenen çıkış'), m(r.forecastMonth!.outflow)]);
    o.appendRow([t('Beklenen ay sonu bakiyesi'), m(r.forecastMonth!.endBalance)]);
  }
  o.appendRow([t('POS brüt satış'), m(rep.posGrossSold)]);
  o.appendRow([t('POS komisyonu'), m(rep.posCommission)]);
  o.appendRow([]);
  header(o, ['Gelir kalemi', 'Tutar (TL)']);
  for (final l in rep.sortedIn()) {
    o.appendRow([t(l.name), m(l.amount)]);
  }
  o.appendRow([]);
  header(o, ['Gider kalemi', 'Tutar (TL)']);
  for (final l in rep.sortedOut()) {
    o.appendRow([t(l.name), m(l.amount)]);
  }
  o.setColumnWidth(0, 40);
  o.setColumnWidth(1, 18);

  // Hareketler
  final h = x['Hareketler'];
  header(h, ['Tarih', 'Hesap', 'Yön', 'Grup', 'Açıklama', 'Tutar (TL)']);
  for (final tx in rep.transactions) {
    h.appendRow([
      t(dateTr(tx.date)),
      t(d.account(tx.accountId)?.name ?? ''),
      t(tx.direction.label),
      t(txnGroup(d, tx)),
      t(tx.note),
      m(tx.signed),
    ]);
  }
  for (final p in actualPayouts(d).where((p) => r.month.contains(p.date) && p.date.isBefore(r.today))) {
    h.appendRow([
      t(dateTr(p.date)),
      t(d.account(p.accountId)?.name ?? ''),
      t('Gelir'),
      t('POS tahsilatı'),
      t(d.terminal(p.terminalId)?.name ?? ''),
      m(p.amount),
    ]);
  }
  for (final (i, w) in [12.0, 20.0, 8.0, 24.0, 36.0, 16.0].indexed) {
    h.setColumnWidth(i, w);
  }

  // Kartlar
  final k = x['Kartlar'];
  header(k, ['Kart', 'Banka', 'Kesim', 'Son ödeme', 'Dönem borcu', 'Asgari', 'Ödenen', 'Kalan']);
  for (final s in r.statements) {
    final c = d.card(s.cardId);
    final paid = paidForStatement(s.id, d.transactions);
    k.appendRow([
      t(c?.label ?? ''),
      t(c == null ? '' : d.bank(c.bankId)?.name ?? ''),
      t(dateTr(s.statementDate)),
      t(dateTr(s.dueDate)),
      m(s.totalAmount),
      m(s.minAmount),
      m(paid),
      m((s.totalAmount - paid).clamp(0, s.totalAmount)),
    ]);
  }
  k.setColumnWidth(0, 28);
  k.setColumnWidth(1, 16);

  // Kredi
  final kr = x['Kredi'];
  header(kr, ['Kredi', 'Taksit', 'Vade', 'Tutar (TL)', 'Durum']);
  for (final (l, no) in r.loanRows) {
    kr.appendRow([
      t(l.name),
      t('$no/${l.installmentCount}'),
      t(dateTr(l.dueDateOf(no))),
      m(l.monthlyInstallment),
      t(r.loanPaid(l, no) ? 'Ödendi' : 'Bekliyor'),
    ]);
  }
  kr.setColumnWidth(0, 24);

  // POS
  final ps = x['POS'];
  header(ps, ['Tarih', 'Cihaz', 'Satış türü', 'Brüt', 'Komisyon %', 'Komisyon', 'Net']);
  for (final s in rep.sales) {
    final plan = d.posPlan(s.planId);
    ps.appendRow([
      t(dateTr(s.saleDate)),
      t(plan == null ? '' : d.terminal(plan.terminalId)?.name ?? ''),
      t(plan?.name ?? ''),
      m(s.grossAmount),
      DoubleCellValue(s.commissionRate * 100),
      m(posCommission(s.grossAmount, s.commissionRate)),
      m(posNet(s.grossAmount, s.commissionRate)),
    ]);
  }
  ps.setColumnWidth(1, 18);
  ps.setColumnWidth(2, 18);

  if (defaultSheet != null && defaultSheet != 'Özet') x.delete(defaultSheet);
  x.setDefaultSheet('Özet');
  return Uint8List.fromList(x.encode()!);
}

// ---------------------------------------------------------------- PDF

Future<Uint8List> buildPdf(ReportInput r) async {
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/roboto-regular.ttf'));
  final boldFont = pw.Font.ttf(await rootBundle.load('assets/fonts/roboto-bold.ttf'));
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: boldFont),
  );
  final rep = r.report;
  final d = r.data;
  const grey = PdfColor.fromInt(0xFF6B6F80);
  const line = PdfColor.fromInt(0xFFDADDE3);
  const accent = PdfColor.fromInt(0xFF1F4E79);

  pw.Widget kpi(String label, String value) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(8),
      margin: const pw.EdgeInsets.only(right: 6),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: line),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: grey)),
          pw.SizedBox(height: 3),
          pw.Text(value, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    ),
  );

  pw.Widget table(List<String> head, List<List<String>> rows, {Set<int> right = const {}}) => pw.TableHelper.fromTextArray(
    headers: head,
    data: rows,
    headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: grey),
    cellStyle: const pw.TextStyle(fontSize: 8),
    headerDecoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: line)),
    ),
    border: null,
    rowDecoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: line, width: 0.5)),
    ),
    cellAlignments: {for (final i in right) i: pw.Alignment.centerRight},
    headerAlignments: {for (final i in right) i: pw.Alignment.centerRight},
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
  );

  pw.Widget h2(String s) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
    child: pw.Text(
      s,
      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: accent),
    ),
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          '${r.firm} · ${monthTr(r.month)} · sayfa ${c.pageNumber}/${c.pagesCount}',
          style: const pw.TextStyle(fontSize: 7, color: grey),
        ),
      ),
      build: (c) => [
        pw.Text(r.firm, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.Text('${monthTr(r.month)} gelir-gider özeti · ${dateTr(r.today)}', style: const pw.TextStyle(fontSize: 9, color: grey)),
        pw.SizedBox(height: 12),
        pw.Row(
          children: [
            kpi('Giren', money(rep.totalIn)),
            kpi('Çıkan', money(rep.totalOut)),
            kpi('Net', money(rep.net)),
            if (r.forecastMonth != null)
              kpi('Beklenen ay sonu bakiye', money(r.forecastMonth!.endBalance))
            else
              kpi('POS komisyonu', money(rep.posCommission)),
          ],
        ),
        if (r.forecastMonth != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6),
            child: pw.Text(
              'Rakamlar ${dateTr(r.today)} itibarıyla gerçekleşenlerdir. Ay sonuna kadar beklenen: giriş ${money(r.forecastMonth!.inflow)}, '
              'çıkış ${money(r.forecastMonth!.outflow)}. Bugünkü nakit ${money(r.openingCash ?? 0)}.',
              style: const pw.TextStyle(fontSize: 8, color: grey),
            ),
          ),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  h2('Gelirler'),
                  table(
                    ['Kalem', 'Tutar'],
                    [
                      for (final l in rep.sortedIn()) [l.name, money(l.amount)],
                    ],
                    right: {1},
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 16),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  h2('Giderler'),
                  table(
                    ['Kalem', 'Tutar'],
                    [
                      for (final l in rep.sortedOut()) [l.name, money(l.amount)],
                    ],
                    right: {1},
                  ),
                ],
              ),
            ),
          ],
        ),
        h2('POS'),
        pw.Text(
          'Brüt satış ${money(rep.posGrossSold)} · komisyon ${money(rep.posCommission)} · hesaba geçen ${money(rep.posReceived)}',
          style: const pw.TextStyle(fontSize: 9),
        ),
        if (r.statements.isNotEmpty) ...[
          h2('Kart ekstreleri (${monthTr(r.month)} dönemi)'),
          table(
            ['Kart', 'Son ödeme', 'Dönem borcu', 'Asgari', 'Ödenen', 'Kalan'],
            [
              for (final s in r.statements)
                () {
                  final paid = paidForStatement(s.id, d.transactions);
                  return [
                    d.card(s.cardId)?.label ?? '',
                    dateTr(s.dueDate),
                    money(s.totalAmount),
                    money(s.minAmount),
                    money(paid),
                    money((s.totalAmount - paid).clamp(0, s.totalAmount)),
                  ];
                }(),
            ],
            right: {2, 3, 4, 5},
          ),
        ],
        if (r.loanRows.isNotEmpty) ...[
          h2('Kredi taksitleri'),
          table(
            ['Kredi', 'Taksit', 'Vade', 'Tutar', 'Durum'],
            [
              for (final (l, no) in r.loanRows)
                [
                  l.name,
                  '$no/${l.installmentCount}',
                  dateTr(l.dueDateOf(no)),
                  money(l.monthlyInstallment),
                  r.loanPaid(l, no) ? 'Ödendi' : 'Bekliyor',
                ],
            ],
            right: {3},
          ),
        ],
        if (r.upcoming.isNotEmpty) ...[
          h2('Ay sonuna kadar bekleyen ödemeler / tahsilatlar'),
          table(
            ['Tarih', 'Kalem', 'Açıklama', 'Tutar'],
            [
              for (final e in r.upcoming)
                [
                  dateTr(e.dueDate),
                  e.title,
                  [if (e.overdue) 'Gecikmiş', if (e.estimated) 'Tahmini', e.subtitle].where((s) => s.isNotEmpty).join(' · '),
                  money(e.amount),
                ],
            ],
            right: {3},
          ),
        ],
      ],
    ),
  );
  return doc.save();
}
