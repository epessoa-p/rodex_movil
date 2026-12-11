import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rodex_movil/core/api_client.dart';
import 'package:rodex_movil/core/models.dart';
import 'package:rodex_movil/core/providers.dart';
import 'package:rodex_movil/core/storage.dart';
import 'package:rodex_movil/core/theme.dart';
import 'package:rodex_movil/features/auth/auth_controller.dart';
import 'package:rodex_movil/features/price_intel/capture_price_screen.dart';
import 'package:rodex_movil/features/price_intel/market_price_card.dart';
import 'package:rodex_movil/features/price_intel/price_intel_repository.dart';
import 'package:rodex_movil/features/price_intel/price_intel_screen.dart';

class _FakeAuth extends AuthController {
  _FakeAuth(Ref ref) : super(ApiClient(), SecureStore(), ref) {
    state = AuthState(
      status: AuthStatus.authenticated,
      me: MeContext(
        user: AppUser(id: 1, name: 'Tester'),
        isSuperAdmin: false,
        company: Company(id: 1, name: 'VR MOTORS'),
        companies: [Company(id: 1, name: 'VR MOTORS')],
        permissions: const [
          'price-intel.view',
          'price-intel.capture',
          'price-intel.apply',
        ],
        planFeatures: const ['inventory'],
      ),
    );
  }
}

final _summary = PriceSummary(
  id: 7,
  name: 'PASTILLAS DE FRENO DELANTERAS CERÁMICAS HONDA CG 150 TITAN',
  price: 50,
  cost: 45,
  marginPct: 11.1,
  competition: const CompetitionStats(
    min: 40,
    avg: 42,
    max: 44,
    count: 2,
    stores: [
      (name: 'TIENDA A', price: 40, date: '2026-12-05'),
      (name: 'TIENDA B', price: 44, date: '2026-12-05'),
    ],
  ),
  positionPct: 19,
  cheapest: (name: 'PROVEEDOR Z MUY LARGO', cost: 42, origin: 'quote'),
  savings: 3,
  suggested: 52,
  flags: const ['expensive', 'margin', 'supplier'],
  note:
      'Para igualar el promedio de la competencia con tu margen mínimo necesitas un costo de hasta 36.52.',
  canApply: true,
);

class _FakeRepo extends PriceIntelRepository {
  final saved = <Map<String, dynamic>>[];
  double? applied;
  _FakeRepo() : super(ApiClient());

  @override
  Future<
    ({
      List<PriceSource> competitors,
      List<PriceSource> suppliers,
      List<PriceSource> brands,
    })
  >
  sources() async => (
    competitors: const [PriceSource(1, 'TIENDA A'), PriceSource(2, 'TIENDA B')],
    suppliers: const [PriceSource(9, 'PROV Z')],
    brands: const [PriceSource(5, 'MICHELIN'), PriceSource(6, 'PIRELLI')],
  );

  @override
  Future<PriceSummary> createObservation({
    required int productId,
    required String type,
    required int sourceId,
    required double price,
    String? notes,
    int? brandId,
    String? photoPath,
  }) async {
    saved.add({
      'product': productId,
      'type': type,
      'source': sourceId,
      'price': price,
      'brand': brandId,
    });
    return _summary;
  }

  @override
  Future<PriceSummary> product(int id) async => _summary;

  @override
  Future<List<PriceSummary>> alerts() async => [_summary];

  @override
  Future<PriceSummary> apply(int productId, double price) async {
    applied = price;
    return _summary;
  }
}

final _product = Product(
  id: 7,
  name: 'PASTILLAS DE FRENO',
  price: 50,
  currentStock: 3,
);

Widget _app(_FakeRepo repo, Widget home) => ProviderScope(
  overrides: [
    authControllerProvider.overrideWith((ref) => _FakeAuth(ref)),
    priceIntelRepositoryProvider.overrideWithValue(repo),
  ],
  child: MaterialApp(theme: AppTheme.light(), home: home),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('Captura: compara en vivo y guarda con la tienda elegida', (
    tester,
  ) async {
    _phone(tester);
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo, CapturePriceScreen(product: _product)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Tu precio: Bs 50.00'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'TIENDA A'));
    await tester.enterText(find.byType(TextField).first, '40');
    await tester.pumpAndSettle();
    // 50 vs 40 → 25 % más caro.
    expect(find.textContaining('estás 25.0 % más caro'), findsOneWidget);

    await tester.tap(find.text('Guardar precio'));
    await tester.pumpAndSettle();
    expect(repo.saved.single, {
      'product': 7,
      'type': 'competitor',
      'source': 1,
      'price': 40.0,
      'brand': null,
    });
    // Queda listo para registrar otro.
    expect(find.text('Registrar otro (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Captura: marca que ofrece la tienda (solo competencia)', (
    tester,
  ) async {
    _phone(tester);
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo, CapturePriceScreen(product: _product)));
    await tester.pumpAndSettle();
    expect(find.text('La del producto'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'TIENDA B'));
    await tester.tap(find.byKey(const Key('capture-brand')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PIRELLI').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '45');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar precio'));
    await tester.pumpAndSettle();
    expect(repo.saved.single['brand'], 6);
    expect(repo.saved.single['source'], 2);

    // En cotización de proveedor no se pide marca.
    await tester.tap(find.text('Proveedor'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('capture-brand')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Captura: proveedor muestra el margen que dejaría', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(_FakeRepo(), CapturePriceScreen(product: _product)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proveedor'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'PROV Z'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '40');
    await tester.pumpAndSettle();
    expect(find.textContaining('ganarías 25.0 %'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Alertas: chips, nota y aplicar el sugerido', (tester) async {
    _phone(tester);
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo, const PriceIntelScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Estás caro'), findsOneWidget);
    expect(find.text('Margen apretado'), findsOneWidget);
    expect(find.text('Sugerido Bs 52.00'), findsOneWidget);

    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Margen 15.6 %'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Aplicar').last);
    await tester.pumpAndSettle();
    expect(repo.applied, 52.0);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Ficha: tarjeta de precios de mercado sin overflow', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(
        _FakeRepo(),
        Scaffold(
          body: ListView(children: [MarketPriceCard(product: _product)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Competencia (2)'), findsOneWidget);
    expect(find.text('+19.0 %'), findsOneWidget);
    expect(find.textContaining('PROVEEDOR Z MUY LARGO'), findsOneWidget);
  });
}
