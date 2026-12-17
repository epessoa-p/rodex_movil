import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_controller.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/select_company_screen.dart';
import '../features/branches/branches_screen.dart';
import '../features/company/company_profile_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/cash/cash_registers_screen.dart';
import '../features/cash/cash_screen.dart';
import '../features/clients/clients_screen.dart';
import '../features/home/home_screen.dart';
import '../features/loans/loans_screen.dart';
import '../features/price_intel/price_intel_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/pos/pos_screen.dart';
import '../features/pos/sales_history_screen.dart';
import '../features/purchases/direct_purchase_screen.dart';
import '../features/purchases/receptions_screen.dart';
import '../features/inventory/inventory_hub_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/dashboard/analytics_screen.dart';
import '../features/reports/accounts_report_screen.dart';
import '../features/reports/finance_report_screen.dart';
import '../features/reports/inventory_report_screen.dart';
import '../features/reports/profit_report_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/treasury/treasury_screen.dart';
import '../features/payments/payments_screen.dart';
import '../features/workshop/workshop_hub_screen.dart';
import 'providers.dart';

/// Router que redirige según el estado de sesión (auth).
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    routes: [
      GoRoute(path: '/', builder: (_, _) => const _Splash()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/select-company',
        builder: (_, _) => const SelectCompanyScreen(),
      ),
      GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
      // Dashboard operativo del día; las gráficas están en Reportes → Análisis.
      GoRoute(path: '/dashboard', builder: (_, _) => const DashboardScreen()),
      GoRoute(path: '/reports', builder: (_, _) => const ReportsScreen()),
      GoRoute(
        path: '/reports/analytics',
        builder: (_, _) => const AnalyticsScreen(),
      ),
      GoRoute(path: '/pos', builder: (_, _) => const PosScreen()),
      GoRoute(path: '/sales', builder: (_, _) => const SalesHistoryScreen()),
      GoRoute(path: '/loans', builder: (_, _) => const LoansScreen()),
      // Compras: tabs Compras / OCs / Proveedores en una sola pantalla.
      GoRoute(
        path: '/purchases/receptions',
        builder: (_, _) => const PurchasesScreen(),
      ),
      GoRoute(
        path: '/purchases/direct',
        builder: (_, _) => const DirectPurchaseScreen(),
      ),
      // Hub Inventario (Productos · Categorías · Marcas · Modelos · Orígenes).
      GoRoute(path: '/products', builder: (_, _) => const InventoryHubScreen()),
      GoRoute(
        path: '/price-intel',
        builder: (_, _) => const PriceIntelScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (_, _) => const NotificationsScreen(),
      ),
      GoRoute(path: '/clients', builder: (_, _) => const ClientsScreen()),
      GoRoute(path: '/cash', builder: (_, _) => const CashScreen()),
      GoRoute(
        path: '/cash-registers',
        builder: (_, _) => const CashRegistersScreen(),
      ),
      // Hub Taller: OTs · Agenda · Mecánicos. Las tres rutas abren el hub en su tab.
      GoRoute(path: '/workshop', builder: (_, _) => const WorkshopHubScreen()),
      GoRoute(
        path: '/agenda',
        builder: (_, _) =>
            const WorkshopHubScreen(initialTab: WorkshopTab.agenda),
      ),
      // Pagos: tabs Mecánicos / Proveedores / Personal / Gastos.
      GoRoute(path: '/payments', builder: (_, _) => const PaymentsScreen()),
      GoRoute(
        path: '/mechanics',
        builder: (_, _) =>
            const WorkshopHubScreen(initialTab: WorkshopTab.mechanics),
      ),
      GoRoute(path: '/treasury', builder: (_, _) => const TreasuryScreen()),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
      GoRoute(path: '/branches', builder: (_, _) => const BranchesScreen()),
      GoRoute(
        path: '/company-profile',
        builder: (_, _) => const CompanyProfileScreen(),
      ),
      // Finanzas (resultados · movimientos · cierres); /income-statement es alias.
      GoRoute(
        path: '/reports/finance',
        builder: (_, _) => const FinanceReportScreen(),
      ),
      GoRoute(
        path: '/income-statement',
        builder: (_, _) => const FinanceReportScreen(),
      ),
      GoRoute(
        path: '/reports/accounts',
        builder: (_, _) => const AccountsReportScreen(),
      ),
      GoRoute(
        path: '/reports/inventory',
        builder: (_, _) => const InventoryReportScreen(),
      ),
      GoRoute(
        path: '/reports/profit',
        builder: (_, _) => const ProfitReportScreen(),
      ),
    ],
    redirect: (context, state) {
      final status = ref.read(authControllerProvider).status;
      final loc = state.matchedLocation;

      switch (status) {
        case AuthStatus.loading:
          return loc == '/' ? null : '/';
        case AuthStatus.unauthenticated:
          return loc == '/login' ? null : '/login';
        case AuthStatus.needsCompany:
          return loc == '/select-company' ? null : '/select-company';
        case AuthStatus.authenticated:
          if (loc == '/' || loc == '/login' || loc == '/select-company') {
            return '/home';
          }
          return null;
      }
    },
  );
});

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
