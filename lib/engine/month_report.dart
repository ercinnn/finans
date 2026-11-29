/// Bir ayın gerçekleşen (nakit esaslı) gelir-gider özeti. SAF DART.
library;

import '../data/models.dart';
import 'dates.dart';
import 'pos_engine.dart';

class ReportLine {
  ReportLine(this.name, [this.amount = 0]);

  final String name;
  int amount;
}

class MonthReport {
  MonthReport(this.month);

  final YearMonth month;

  /// Ay içinde hesaba geçen POS tutarı (net).
  int posReceived = 0;

  /// Ay içinde yapılan satışlar (bilgi amaçlı; nakit, bloke sonrası gelir).
  int posGrossSold = 0;
  int posCommission = 0;
  final Map<String, ReportLine> inLines = {};
  final Map<String, ReportLine> outLines = {};
  final List<Txn> transactions = [];
  final List<PosSale> sales = [];

  int get totalIn => posReceived + inLines.values.fold(0, (s, l) => s + l.amount);
  int get totalOut => outLines.values.fold(0, (s, l) => s + l.amount);
  int get net => totalIn - totalOut;

  List<ReportLine> sortedIn() => [ReportLine('POS tahsilatı', posReceived), ...inLines.values]
    ..removeWhere((l) => l.amount == 0)
    ..sort((a, b) => b.amount.compareTo(a.amount));

  List<ReportLine> sortedOut() => outLines.values.where((l) => l.amount != 0).toList()..sort((a, b) => b.amount.compareTo(a.amount));
}

const cardPaymentsLabel = 'Kredi kartı ödemeleri';
const loanPaymentsLabel = 'Kredi taksitleri';

String txnGroup(FinanceData data, Txn t) {
  if (t.statementId != null) return cardPaymentsLabel;
  if (t.loanId != null) return loanPaymentsLabel;
  return data.category(t.categoryId)?.name ?? (t.direction == Direction.income ? 'Diğer gelir' : 'Diğer gider');
}

/// POS geçişleri dünden itibaren gerçekleşmiş sayılır; bugünküler tahminde "beklenen" taraftadır.
MonthReport monthReport(FinanceData data, YearMonth ym, DateTime today) {
  final r = MonthReport(ym);
  for (final p in actualPayouts(data)) {
    if (ym.contains(p.date) && p.date.isBefore(today)) r.posReceived += p.amount;
  }
  for (final s in data.posSales) {
    if (!ym.contains(s.saleDate)) continue;
    r.sales.add(s);
    r.posGrossSold += s.grossAmount;
    r.posCommission += posCommission(s.grossAmount, s.commissionRate);
  }
  for (final t in data.transactions) {
    if (!ym.contains(t.date) || t.skipped) continue;
    r.transactions.add(t);
    final name = txnGroup(data, t);
    final map = t.direction == Direction.income ? r.inLines : r.outLines;
    (map[name] ??= ReportLine(name)).amount += t.amount;
  }
  r.transactions.sort((a, b) => a.date.compareTo(b.date));
  r.sales.sort((a, b) => a.saleDate.compareTo(b.saleDate));
  return r;
}
