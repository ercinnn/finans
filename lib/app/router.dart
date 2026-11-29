import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/auth/login_page.dart';
import '../features/calendar/calendar_page.dart';
import '../features/cards/card_detail_page.dart';
import '../features/cards/cards_page.dart';
import '../features/cashbook/cashbook_page.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/forecast/forecast_page.dart';
import '../features/loans/loans_page.dart';
import '../features/planner/planner_page.dart';
import '../features/pos/pos_page.dart';
import '../features/reports/reports_page.dart';
import '../features/settings/settings_page.dart';
import 'shell.dart';

class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<dynamic> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

GoRouter buildRouter({required bool demo}) {
  final auth = demo ? null : Supabase.instance.client.auth;
  return GoRouter(
    refreshListenable: auth == null ? null : _StreamListenable(auth.onAuthStateChange),
    redirect: (context, state) {
      if (auth == null) return state.matchedLocation == '/giris' ? '/' : null;
      final loggedIn = auth.currentSession != null;
      final atLogin = state.matchedLocation == '/giris';
      if (!loggedIn) return atLogin ? null : '/giris';
      if (atLogin) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/giris', builder: (_, _) => const LoginPage()),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const DashboardPage()),
          GoRoute(path: '/takvim', builder: (_, _) => const CalendarPage()),
          GoRoute(
            path: '/kartlar',
            builder: (_, _) => const CardsPage(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, s) => CardDetailPage(cardId: s.pathParameters['id']!),
              ),
            ],
          ),
          GoRoute(path: '/kredi', builder: (_, _) => const LoansPage()),
          GoRoute(path: '/pos', builder: (_, _) => const PosPage()),
          GoRoute(path: '/hareketler', builder: (_, _) => const CashbookPage()),
          GoRoute(path: '/tahmin', builder: (_, _) => const ForecastPage()),
          GoRoute(path: '/oneri', builder: (_, _) => const PlannerPage()),
          GoRoute(path: '/raporlar', builder: (_, _) => const ReportsPage()),
          GoRoute(path: '/ayarlar', builder: (_, _) => const SettingsPage()),
          GoRoute(path: '/menu', builder: (_, _) => const MenuPage()),
        ],
      ),
    ],
  );
}
