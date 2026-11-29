import 'package:intl/intl.dart';

import '../../engine/dates.dart';

final _money = NumberFormat.currency(locale: 'tr_TR', symbol: '₺', decimalDigits: 2);
final _moneyShort = NumberFormat.currency(locale: 'tr_TR', symbol: '₺', decimalDigits: 0);
final _compact = NumberFormat.compactCurrency(locale: 'tr_TR', symbol: '₺', decimalDigits: 1);
final _number = NumberFormat.decimalPatternDigits(locale: 'tr_TR', decimalDigits: 2);
final _date = DateFormat('d.MM.yyyy', 'tr_TR');
final _dateShort = DateFormat('d MMM', 'tr_TR');
final _dateLong = DateFormat('d MMMM y, EEEE', 'tr_TR');
final _month = DateFormat('MMMM y', 'tr_TR');
final _monthShort = DateFormat('MMM yy', 'tr_TR');

/// Kuruş -> "₺1.234,56"
String money(int kurus) => _money.format(kurus / 100);

/// Kuruş -> "₺1.235" (kuruşsuz, tablolar için)
String moneyShort(int kurus) => _moneyShort.format(kurus / 100);

/// Kuruş -> "₺1,2 Mn" (grafik eksenleri için)
String moneyCompact(int kurus) => _compact.format(kurus / 100);

/// Kuruş -> "1.234,56" (form alanına yazmak için)
String amountInput(int kurus) => _number.format(kurus / 100);

String percent(double rate, {int digits = 2}) =>
    '%${NumberFormat.decimalPatternDigits(locale: 'tr_TR', decimalDigits: digits).format(rate * 100)}';

String dateTr(DateTime d) => _date.format(d);
String dateShort(DateTime d) => _dateShort.format(d);
String dateLong(DateTime d) => _dateLong.format(d);
String monthTr(YearMonth ym) => _month.format(ym.first);
String monthShort(YearMonth ym) => _monthShort.format(ym.first);

/// "1.234,56", "1234,56", "1234.56", "1 234" -> kuruş. Geçersizse null.
/// Türkçe yazımda nokta binlik, virgül ondalık ayıracıdır; yalnız nokta varsa
/// ve sonrasında 1-2 hane kalıyorsa ondalık kabul edilir.
int? parseAmount(String input) {
  var s = input.trim().replaceAll(RegExp(r'[₺\s]|TL', caseSensitive: false), '');
  if (s.isEmpty) return null;
  final negative = s.startsWith('-');
  if (negative) s = s.substring(1);
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d+\.\d{1,2}$').hasMatch(s)) {
    // 1234.5 -> ondalık
  } else {
    s = s.replaceAll('.', '');
  }
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  final whole = int.parse(parts[0]);
  final frac = parts.length > 1 ? int.parse(parts[1].padRight(2, '0')) : 0;
  final v = whole * 100 + frac;
  return negative ? -v : v;
}

/// "%4,25" / "4.25" -> 0.0425
double? parseRate(String input) {
  final s = input.trim().replaceAll('%', '').replaceAll(',', '.');
  if (s.isEmpty) return null;
  final v = double.tryParse(s);
  return v == null ? null : v / 100;
}

String rateInput(double rate) {
  final v = rate * 100;
  final str = v.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
  return str.replaceAll('.', ',');
}
