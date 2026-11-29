import 'dart:io';

import 'package:excel/excel.dart';
import 'package:finans/data/demo_repository.dart';
import 'package:finans/engine/dates.dart';
import 'package:finans/services/export/report_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('tr_TR'));

  test('Excel ve PDF raporu üretilir', () async {
    final today = ymd(2026, 11, 28);
    final data = await DemoFinanceRepository(today: today).loadAll();
    final input = ReportInput(data, YearMonth.of(today), today);

    final xlsx = buildExcel(input);
    final book = Excel.decodeBytes(xlsx);
    expect(book.tables.keys, containsAll(['Özet', 'Hareketler', 'Kartlar', 'Kredi', 'POS']));
    expect(book.tables['Kartlar']!.maxRows, greaterThan(1));

    final pdf = await buildPdf(input);
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');

    // İsteğe bağlı: EXPORT_DIR verilirse dosyalar gözle kontrol için yazılır.
    final dir = Platform.environment['EXPORT_DIR'];
    if (dir != null) {
      File('$dir/${input.fileBase}.xlsx').writeAsBytesSync(xlsx);
      File('$dir/${input.fileBase}.pdf').writeAsBytesSync(pdf);
    }
  });
}
