import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../engine/obligations.dart';
import 'pay_dialog.dart';

IconData eventIcon(EventKind k) => switch (k) {
  EventKind.card => Icons.credit_card,
  EventKind.loan => Icons.account_balance,
  EventKind.recurring => Icons.autorenew,
  EventKind.planned => Icons.event_note,
  EventKind.pos => Icons.point_of_sale,
};

class EventTile extends StatelessWidget {
  const EventTile({super.key, required this.event, this.showDate = true, this.dense = false});

  final CashEvent event;
  final bool showDate;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final fin = context.fin;
    final theme = Theme.of(context);
    return ListTile(
      dense: dense,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: (e.amount > 0 ? fin.income : fin.expense).withValues(alpha: 0.12),
        child: Icon(eventIcon(e.kind), size: 18, color: e.amount > 0 ? fin.income : fin.expense),
      ),
      title: Row(
        children: [
          Flexible(child: Text(e.title, overflow: TextOverflow.ellipsis)),
          if (e.overdue) ...[const SizedBox(width: 6), Tag('Gecikmiş', color: fin.expense)],
          if (e.estimated) ...[const SizedBox(width: 6), Tag('Tahmini', color: fin.estimate)],
        ],
      ),
      subtitle: Text(
        [if (showDate || e.overdue) dateTr(e.dueDate), e.subtitle].where((s) => s.isNotEmpty).join(' · '),
        style: theme.textTheme.bodySmall,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MoneyText(
            e.amount,
            signed: true,
            colored: true,
            estimated: e.estimated,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (e.markable) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: e.amount > 0 ? 'Tahsil edildi' : 'Ödendi',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.check_circle_outline),
              onPressed: () => openPayDialog(context, e),
            ),
          ],
        ],
      ),
    );
  }
}
