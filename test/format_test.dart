import 'package:finans/core/utils/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  test('tutar ayrıştırma Türkçe ve düz yazımı kabul eder', () {
    expect(parseAmount('1.234,56'), 123456);
    expect(parseAmount('1234,5'), 123450);
    expect(parseAmount('1234.56'), 123456);
    expect(parseAmount('1.234.567'), 123456700);
    expect(parseAmount('₺ 85.000'), 8500000);
    expect(parseAmount('85000 TL'), 8500000);
    expect(parseAmount('abc'), isNull);
    expect(parseAmount('1,234,5'), isNull);
    expect(parseAmount(''), isNull);
  });

  test('oran', () {
    expect(parseRate('%4,25'), closeTo(0.0425, 1e-12));
    expect(rateInput(0.0425), '4,25');
    expect(rateInput(0.2), '20');
  });

  test('biçimlendirme', () {
    expect(money(123456), '₺1.234,56');
    expect(amountInput(123456), '1.234,56');
  });
}
