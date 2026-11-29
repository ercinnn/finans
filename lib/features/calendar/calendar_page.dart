import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../app/state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/data_view.dart';
import '../../engine/dates.dart';
import '../../engine/forecast.dart';
import '../../engine/obligations.dart';
import '../shared/event_tile.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late DateTime _focused = ref.read(todayProvider);
  late DateTime _selected = ref.read(todayProvider);
  bool _hidePos = false;

  @override
  Widget build(BuildContext context) {
    return DataView(
      builder: (context, ref, data) {
        final today = ref.watch(todayProvider);
        final scenario = ref.watch(scenarioProvider);
        final f = ref.watch(forecastProvider((6, scenario)));
        if (f == null) return const SizedBox();
        final fin = context.fin;

        final byDay = <DateTime, List<CashEvent>>{};
        for (final e in f.events) {
          if (_hidePos && e.kind == EventKind.pos) continue;
          (byDay[e.date] ??= []).add(e);
        }
        final balanceByDay = {for (final d in f.days) d.date: d};
        final selectedEvents = byDay[_selected] ?? const <CashEvent>[];
        final overdue = f.overdue;

        final calendar = SectionCard(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: TableCalendar<CashEvent>(
            locale: 'tr_TR',
            firstDay: today,
            lastDay: f.days.last.date,
            focusedDay: _focused.isBefore(today) ? today : _focused,
            startingDayOfWeek: StartingDayOfWeek.monday,
            availableCalendarFormats: const {CalendarFormat.month: 'Ay'},
            headerStyle: const HeaderStyle(formatButtonVisible: false, titleCentered: true),
            selectedDayPredicate: (d) => sameDay(d, _selected),
            eventLoader: (d) => byDay[dateOnly(d)] ?? const [],
            onDaySelected: (sel, foc) => setState(() {
              _selected = dateOnly(sel);
              _focused = dateOnly(foc);
            }),
            onPageChanged: (foc) => _focused = dateOnly(foc),
            calendarStyle: CalendarStyle(
              todayDecoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.25), shape: BoxShape.circle),
              todayTextStyle: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              selectedDecoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, shape: BoxShape.circle),
            ),
            calendarBuilders: CalendarBuilders(
              markerBuilder: (context, day, events) {
                if (events.isEmpty) return null;
                final out = events.where((e) => e.amount < 0).fold<int>(0, (s, e) => s - e.amount);
                final bal = balanceByDay[dateOnly(day)]?.balance;
                return Positioned(
                  bottom: 2,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [if (events.any((e) => e.amount > 0)) _dot(fin.income), if (out > 0) _dot(fin.expense)],
                      ),
                      if (bal != null && bal < 0) Container(width: 18, height: 2, color: fin.expense),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        final day = balanceByDay[_selected];
        final list = SectionCard(
          title: dateLong(_selected),
          trailing: day == null
              ? null
              : Text('Gün sonu ${money(day.balance)}', style: tabular.copyWith(color: day.balance < 0 ? fin.expense : null)),
          child: selectedEvents.isEmpty
              ? const Text('Bu güne ödeme veya tahsilat yok.')
              : Column(children: [for (final e in selectedEvents) EventTile(event: e, showDate: false)]),
        );

        final upcoming = _UpcomingList(forecast: f, byDay: byDay, today: today);

        return PageBody(
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  label: const Text('POS tahsilatlarını gizle'),
                  selected: _hidePos,
                  onSelected: (v) => setState(() => _hidePos = v),
                ),
                Text('Senaryo: ${scenario.label}', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
            if (overdue.isNotEmpty)
              SectionCard(
                title: 'Gecikmiş (${overdue.length})',
                child: Column(children: [for (final e in overdue) EventTile(event: e)]),
              ),
            LayoutBuilder(
              builder: (context, c) {
                if (c.maxWidth < 900) {
                  return Column(children: [calendar, const SizedBox(height: 16), list, const SizedBox(height: 16), upcoming]);
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: Column(children: [calendar, const SizedBox(height: 16), list])),
                    const SizedBox(width: 16),
                    Expanded(flex: 4, child: upcoming),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _dot(Color c) => Container(
    width: 6,
    height: 6,
    margin: const EdgeInsets.symmetric(horizontal: 1),
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );
}

/// Önümüzdeki 30 gün, günlere göre gruplu, gün sonu bakiyesiyle.
class _UpcomingList extends StatelessWidget {
  const _UpcomingList({required this.forecast, required this.byDay, required this.today});

  final Forecast forecast;
  final Map<DateTime, List<CashEvent>> byDay;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final fin = context.fin;
    final days = forecast.days.where((d) => d.date.isBefore(addDays(today, 31)) && (byDay[d.date]?.isNotEmpty ?? false)).toList();
    return SectionCard(
      title: 'Önümüzdeki 30 gün',
      child: days.isEmpty
          ? const Text('Kayıtlı ödeme yok.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final d in days) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(dateLong(d.date), style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        Text(
                          'gün sonu ${money(d.balance)}',
                          style: tabular.copyWith(
                            fontSize: 12,
                            color: d.balance < 0 ? fin.expense : (d.balance < forecast.safetyBuffer ? fin.warning : null),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final e in byDay[d.date]!.where((e) => !e.overdue)) EventTile(event: e, showDate: false, dense: true),
                  const Divider(height: 1),
                ],
              ],
            ),
    );
  }
}
