import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/widgets/common.dart';
import 'state.dart';

class Dest {
  const Dest(this.path, this.label, this.icon, this.selectedIcon);

  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const destinations = [
  Dest('/', 'Özet', Icons.dashboard_outlined, Icons.dashboard),
  Dest('/takvim', 'Takvim', Icons.calendar_month_outlined, Icons.calendar_month),
  Dest('/kartlar', 'Kartlar', Icons.credit_card_outlined, Icons.credit_card),
  Dest('/kredi', 'Kredi', Icons.account_balance_outlined, Icons.account_balance),
  Dest('/pos', 'POS', Icons.point_of_sale_outlined, Icons.point_of_sale),
  Dest('/hareketler', 'Gelir-Gider', Icons.swap_vert_outlined, Icons.swap_vert),
  Dest('/tahmin', 'Nakit tahmini', Icons.show_chart_outlined, Icons.show_chart),
  Dest('/oneri', 'Ödeme önerisi', Icons.lightbulb_outline, Icons.lightbulb),
  Dest('/raporlar', 'Raporlar', Icons.description_outlined, Icons.description),
  Dest('/ayarlar', 'Ayarlar', Icons.settings_outlined, Icons.settings),
];

/// Telefonda alt çubukta görünenler; diğerleri "Menü"de.
const _mobileMain = [0, 1, 2, 6];

int _indexOf(String location) {
  var best = 0;
  for (var i = 1; i < destinations.length; i++) {
    if (location.startsWith(destinations[i].path)) best = i;
  }
  return best;
}

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.child, required this.location});

  final Widget child;
  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = location.startsWith('/menu') ? -1 : _indexOf(location);
    final repo = ref.watch(repositoryProvider);
    final firm = ref.watch(financeProvider).value?.settings.firmName ?? '';
    final title = selected >= 0 ? destinations[selected].label : 'Menü';

    final demoBanner = repo.isDemo
        ? MaterialBanner(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: const Icon(Icons.science_outlined),
            content: const Text('Demo modu: örnek verilerle çalışıyorsunuz, değişiklikler kaydedilmez.'),
            actions: const [SizedBox.shrink()],
          )
        : null;

    final appBar = AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          if (firm.isNotEmpty) Text(firm, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Yenile',
          onPressed: () => runGuarded(context, () => ref.read(financeProvider.notifier).reload()),
          icon: const Icon(Icons.refresh),
        ),
      ],
    );

    final body = Column(
      children: [
        ?demoBanner,
        Expanded(child: child),
      ],
    );

    if (isWide(context)) {
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: selected < 0 ? null : selected,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: (i) => context.go(destinations[i].path),
              destinations: [
                for (final d in destinations)
                  NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }

    final barIndex = selected < 0 ? 4 : (_mobileMain.contains(selected) ? _mobileMain.indexOf(selected) : 4);
    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: barIndex,
        onDestinationSelected: (i) => context.go(i < _mobileMain.length ? destinations[_mobileMain[i]].path : '/menu'),
        destinations: [
          for (final i in _mobileMain)
            NavigationDestination(
              icon: Icon(destinations[i].icon),
              selectedIcon: Icon(destinations[i].selectedIcon),
              label: destinations[i].label,
            ),
          const NavigationDestination(icon: Icon(Icons.menu), label: 'Menü'),
        ],
      ),
    );
  }
}

/// Telefonda alt çubuğa sığmayan sayfalar.
class MenuPage extends StatelessWidget {
  const MenuPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        for (var i = 0; i < destinations.length; i++)
          if (!_mobileMain.contains(i))
            ListTile(
              leading: Icon(destinations[i].icon),
              title: Text(destinations[i].label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go(destinations[i].path),
            ),
      ],
    );
  }
}
