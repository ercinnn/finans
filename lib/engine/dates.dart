/// Takvim yardımcıları. Tüm tarihler saat bilgisi olmayan UTC gece yarısı
/// [DateTime] olarak tutulur; böylece gün farkları yaz saati vb. yüzünden
/// kaymaz. SAF DART: Flutter import edilmez.
library;

DateTime ymd(int year, int month, int day) => DateTime.utc(year, month, day);

/// Yerel bir anı (ör. `DateTime.now()`) o günün takvim tarihine çevirir.
DateTime dateOnly(DateTime t) => DateTime.utc(t.year, t.month, t.day);

DateTime todayDate() => dateOnly(DateTime.now());

int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

DateTime addDays(DateTime d, int days) => DateTime.utc(d.year, d.month, d.day + days);

int daysBetween(DateTime from, DateTime to) => dateOnly(to).difference(dateOnly(from)).inDays;

/// Hafta sonuna denk gelen tarihi pazartesiye taşır (resmi tatiller bilinmez).
DateTime nextBusinessDay(DateTime d) {
  if (d.weekday == DateTime.saturday) return addDays(d, 2);
  if (d.weekday == DateTime.sunday) return addDays(d, 1);
  return d;
}

/// [base] tarihinden [months] ay sonrası; gün, hedef ayın son gününe kırpılır
/// (31 Ocak + 1 ay = 28/29 Şubat).
DateTime addMonthsClamped(DateTime base, int months, {int? day}) {
  final ym = YearMonth.of(base).plus(months);
  return ym.day(day ?? base.day);
}

DateTime parseYmd(String s) {
  final p = s.substring(0, 10).split('-');
  return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

String fmtYmd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Yıl + ay (ör. kart ekstre dönemi). Veritabanında ayın 1'i olarak saklanır.
class YearMonth implements Comparable<YearMonth> {
  const YearMonth(this.year, this.month) : assert(month >= 1 && month <= 12);

  factory YearMonth.of(DateTime d) => YearMonth(d.year, d.month);

  factory YearMonth.parse(String s) {
    final d = parseYmd(s.length == 7 ? '$s-01' : s);
    return YearMonth(d.year, d.month);
  }

  final int year;
  final int month;

  YearMonth plus(int months) {
    final idx = year * 12 + (month - 1) + months;
    return YearMonth(idx ~/ 12, idx % 12 + 1);
  }

  /// `this - other` ay cinsinden.
  int diff(YearMonth other) => (year - other.year) * 12 + (month - other.month);

  int get length => daysInMonth(year, month);

  /// Ayın [d]. günü; ay daha kısaysa son güne kırpılır.
  DateTime day(int d) => DateTime.utc(year, month, d.clamp(1, length));

  DateTime get first => DateTime.utc(year, month, 1);
  DateTime get last => DateTime.utc(year, month, length);

  bool contains(DateTime d) => d.year == year && d.month == month;

  String toDb() => fmtYmd(first);

  @override
  int compareTo(YearMonth other) => diff(other);

  bool operator <(YearMonth o) => diff(o) < 0;
  bool operator <=(YearMonth o) => diff(o) <= 0;
  bool operator >(YearMonth o) => diff(o) > 0;
  bool operator >=(YearMonth o) => diff(o) >= 0;

  @override
  bool operator ==(Object other) => other is YearMonth && other.year == year && other.month == month;

  @override
  int get hashCode => year * 12 + month;

  @override
  String toString() => '$year-${month.toString().padLeft(2, '0')}';
}
