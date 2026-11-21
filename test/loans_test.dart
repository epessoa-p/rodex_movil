import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rodex_movil/core/api_client.dart';
import 'package:rodex_movil/core/company_logo_avatar.dart';
import 'package:rodex_movil/core/models.dart';
import 'package:rodex_movil/core/providers.dart';
import 'package:rodex_movil/core/storage.dart';
import 'package:rodex_movil/core/theme.dart';
import 'package:rodex_movil/features/auth/auth_controller.dart';
import 'package:rodex_movil/features/loans/loan_detail_screen.dart';
import 'package:rodex_movil/features/loans/loans_repository.dart';
import 'package:rodex_movil/features/loans/loans_screen.dart';

class _FakeAuth extends AuthController {
  _FakeAuth(Ref ref) : super(ApiClient(), SecureStore(), ref) {
    state = AuthState(
      status: AuthStatus.authenticated,
      me: MeContext(
        user: AppUser(id: 1, name: 'Tester'),
        isSuperAdmin: false,
        company: Company(
          id: 1,
          name: 'VR MOTORS',
          paymentMethods: const ['efectivo', 'qr'],
        ),
        companies: [Company(id: 1, name: 'VR MOTORS')],
        permissions: const ['loans.view', 'loans.create', 'loans.settle'],
        planFeatures: const ['sales'],
      ),
    );
  }
}

/// Préstamo vencido de un mecánico con nombres largos (lo peor para el ancho).
Map<String, dynamic> _loanJson() => {
  'id': 5,
  'code': 'PRES-00005',
  'borrower_type': 'mechanic',
  'borrower_label': 'Mecánico',
  'borrower_name': 'JUAN CARLOS FERNÁNDEZ GUTIÉRREZ DEL TALLER EL TRIUNFO',
  'borrower_phone': '70011223',
  'client_id': null,
  'status': 'partial',
  'status_label': 'Parcial',
  'overdue': true,
  'loan_date': '2026-11-10T10:00:00-04:00',
  'due_date': '2026-11-12',
  'closed_at': null,
  'days_out': 8,
  'pending_qty': 3,
  'pending_value': 1234.5,
  'notes': 'PARA LA MOTO DE DON JUAN, LA ROJA',
  'warehouse': 'ALMACÉN CENTRAL LAS AMÉRICAS',
  'items': [
    {
      'id': 11,
      'product_id': 650,
      'name': 'PASTILLAS DE FRENO DELANTERAS CERÁMICAS HONDA CG 150 TITAN',
      'code': 'PF-CG150-DEL',
      'quantity': 4,
      'returned_qty': 1,
      'sold_qty': 0,
      'pending_qty': 3,
      'unit_price': 120.0,
    },
    {
      'id': 12,
      'product_id': 651,
      'name': 'BUJÍA NGK',
      'code': null,
      'quantity': 1,
      'returned_qty': 1,
      'sold_qty': 0,
      'pending_qty': 0,
      'unit_price': 25.0,
    },
  ],
  'settlements': [
    {
      'type': 'return',
      'quantity': 1,
      'product': 'BUJÍA NGK',
      'sale_code': null,
      'created_at': '2026-11-11T09:00:00-04:00',
    },
  ],
};

class _FakeRepo extends LoansRepository {
  Map<int, int>? returned;
  Map<int, ({int qty, double price})>? sold;
  String? saleType;
  int? saleClient = -1;

  _FakeRepo() : super(ApiClient());

  @override
  Future<(List<Loan>, LoanCounts)> list({
    String status = 'pending',
    String q = '',
  }) async =>
      ([Loan.fromJson(_loanJson())], const LoanCounts(pending: 1, overdue: 1));

  @override
  Future<Loan> detail(int id) async => Loan.fromJson(_loanJson());

  @override
  Future<Loan> settleReturn(int loanId, Map<int, int> lines) async {
    returned = lines;
    return Loan.fromJson(_loanJson());
  }

  @override
  Future<(Loan, String?)> settleSale(
    int loanId, {
    required Map<int, ({int qty, double price})> lines,
    int? clientId,
    required String saleType,
    String method = 'efectivo',
    DateTime? dueDate,
  }) async {
    sold = lines;
    this.saleType = saleType;
    saleClient = clientId;
    return (Loan.fromJson(_loanJson()), 'VEN-00099');
  }
}

Widget _app(_FakeRepo repo, Widget home) => ProviderScope(
  overrides: [
    authControllerProvider.overrideWith((ref) => _FakeAuth(ref)),
    loansRepositoryProvider.overrideWithValue(repo),
  ],
  child: MaterialApp(theme: AppTheme.light(), home: home),
);

void _smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('Logo de empresa: recuadro redondeado del tamaño pedido', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Center(
            child: CompanyLogoAvatar(
              logoUrl: null,
              radius: 24,
              fallback: Text('E'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(CompanyLogoAvatar)), const Size(48, 48));
    final box = tester.widget<Container>(
      find.descendant(
        of: find.byType(CompanyLogoAvatar),
        matching: find.byType(Container),
      ),
    );
    final deco = box.decoration as BoxDecoration;
    expect(deco.borderRadius, isNot(BorderRadius.zero));
    expect(deco.shape, BoxShape.rectangle);
    // La inicial queda centrada en el recuadro.
    expect(
      tester.getCenter(find.text('E')),
      tester.getCenter(find.byType(CompanyLogoAvatar)),
    );
  });

  testWidgets('Lista: vencido con conteos, sin overflow a 360x640', (
    tester,
  ) async {
    _smallPhone(tester);
    await tester.pumpWidget(_app(_FakeRepo(), const LoansScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(find.text('Pendientes'), findsOneWidget);
    expect(find.text('Vencidos'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(2)); // contadores de los tabs
    // Tab activo visible sobre el color de la empresa.
    final bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.labelColor, Colors.white);
    expect(bar.indicatorColor, Colors.white);
    expect(bar.unselectedLabelColor, Colors.white70);
    expect(find.textContaining('VENCIDO'), findsOneWidget);
    expect(find.text('Prestar'), findsOneWidget);
  });

  testWidgets('Ficha: Devolvió manda lo pendiente del repuesto elegido', (
    tester,
  ) async {
    _smallPhone(tester);
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo, const LoanDetailScreen(loanId: 5)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Vencido'), findsOneWidget);
    expect(find.text('Pendiente 3'), findsWidgets);

    // Barra inferior: Devolvió (todo lo pendiente).
    await tester.tap(find.widgetWithText(OutlinedButton, 'Devolvió'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Registrar devolución'));
    await tester.pumpAndSettle();
    expect(repo.returned, {11: 3});
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('Ficha: Lo usó vende al contado a Cliente general', (
    tester,
  ) async {
    _smallPhone(tester);
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo, const LoanDetailScreen(loanId: 5)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Lo usó'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Cliente general'), findsOneWidget);

    // Bajar 1 la cantidad (vende 2 de 3).
    await tester.tap(find.byIcon(Icons.remove_circle_outline).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining('Registrar venta'));
    await tester.tap(find.textContaining('Registrar venta'));
    await tester.pumpAndSettle();

    expect(repo.sold![11]!.qty, 2);
    expect(repo.sold![11]!.price, 120.0);
    expect(repo.saleType, 'cash');
    expect(repo.saleClient, isNull);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
