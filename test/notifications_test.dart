import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:rodex_movil/core/api_client.dart';
import 'package:rodex_movil/core/theme.dart';
import 'package:rodex_movil/features/notifications/notification_bell.dart';
import 'package:rodex_movil/features/notifications/notifications_repository.dart';
import 'package:rodex_movil/features/notifications/notifications_screen.dart';

class _FakeRepo extends NotificationsRepository {
  _FakeRepo(this.data) : super(ApiClient());
  NotificationsData data;
  int seenCalls = 0;

  @override
  Future<NotificationsData> fetch() async => data;

  @override
  Future<void> markUpdatesSeen() async {
    seenCalls++;
    data = NotificationsData(
      alerts: data.alerts,
      updates: [
        for (final u in data.updates)
          SystemUpdateItem(
            id: u.id,
            title: u.title,
            kind: u.kind,
            kindLabel: u.kindLabel,
            version: u.version,
            body: u.body,
            ago: u.ago,
            unread: false,
          ),
      ],
      unreadUpdates: 0,
    );
  }
}

const _alerts = [
  AppAlert(
    key: 'stock_out',
    icon: 'bi-box-seam',
    severity: 'danger',
    title: 'Productos agotados',
    text: '48 productos sin stock',
    count: 48,
    appRoute: '/products',
  ),
  AppAlert(
    key: 'credit_overdue',
    icon: 'bi-calendar-x',
    severity: 'danger',
    title: 'Cuotas de crédito vencidas',
    text:
        '3 cuotas vencidas · Bs 1,250.00 con un texto largo para probar que no se desborda',
    count: 3,
  ),
  AppAlert(
    key: 'appointments_today',
    icon: 'bi-calendar-event',
    severity: 'info',
    title: 'Citas de hoy',
    text: '2 citas programadas para hoy',
    count: 2,
    appRoute: '/agenda',
  ),
];

const _updates = [
  SystemUpdateItem(
    id: 1,
    title: 'Nuevo: campanita de notificaciones',
    kind: 'feature',
    kindLabel: 'Nueva función',
    version: '2.4',
    body:
        'Arriba a la derecha tienes una campanita.\nCada aviso te lleva a la pantalla para resolverlo.',
    ago: 'hace 1 hora',
    unread: true,
  ),
  SystemUpdateItem(
    id: 2,
    title: 'Más seguridad al iniciar sesión',
    kind: 'improvement',
    kindLabel: 'Mejora',
    body: 'Si alguien intenta adivinar contraseñas, se frena.',
    ago: 'hace 8 días',
    unread: false,
  ),
];

Widget _app(_FakeRepo repo) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          appBar: AppBar(actions: const [NotificationBell()]),
          body: const Text('INICIO'),
        ),
      ),
      GoRoute(
        path: '/notifications',
        builder: (_, _) => const NotificationsScreen(),
      ),
      GoRoute(
        path: '/products',
        builder: (_, _) => const Scaffold(body: Text('PANTALLA PRODUCTOS')),
      ),
      GoRoute(
        path: '/agenda',
        builder: (_, _) => const Scaffold(body: Text('PANTALLA AGENDA')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [notificationsRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  );
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('Campanita: badge, avisos y navegación a la pantalla', (
    tester,
  ) async {
    _phone(tester);
    final repo = _FakeRepo(
      const NotificationsData(
        alerts: _alerts,
        updates: _updates,
        unreadUpdates: 1,
      ),
    );
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    // 3 avisos + 1 novedad sin leer.
    expect(find.text('4'), findsOneWidget);

    await tester.tap(find.byKey(const Key('notificationBell')));
    await tester.pumpAndSettle();
    expect(find.text('Productos agotados'), findsOneWidget);
    expect(find.text('Citas de hoy'), findsOneWidget);
    // Sin pantalla en la app: invita a revisarlo en la web.
    expect(find.textContaining('Revísalo en la web.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('alert-stock_out')));
    await tester.pumpAndSettle();
    expect(find.text('PANTALLA PRODUCTOS'), findsOneWidget);
  });

  testWidgets('Novedades: se marcan como vistas al abrir la pestaña', (
    tester,
  ) async {
    _phone(tester);
    final repo = _FakeRepo(
      const NotificationsData(
        alerts: _alerts,
        updates: _updates,
        unreadUpdates: 1,
      ),
    );
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notificationBell')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Novedades'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo: campanita de notificaciones'), findsOneWidget);
    expect(find.text('Mejora'), findsOneWidget);
    expect(repo.seenCalls, 1);
    // Tras marcar, ya no quedan novedades sin leer: el badge del tab desaparece.
    expect(find.text('Nuevo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sin avisos: "Todo en orden" y abre directo en Novedades', (
    tester,
  ) async {
    _phone(tester);
    final repo = _FakeRepo(
      const NotificationsData(updates: _updates, unreadUpdates: 1),
    );
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notificationBell')));
    await tester.pumpAndSettle();
    // Abrió en Novedades y las marcó como vistas.
    expect(find.text('Nuevo: campanita de notificaciones'), findsOneWidget);
    expect(repo.seenCalls, 1);

    await tester.tap(find.text('Avisos'));
    await tester.pumpAndSettle();
    expect(find.text('Todo en orden'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
