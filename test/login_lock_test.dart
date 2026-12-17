import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rodex_movil/core/api_client.dart';
import 'package:rodex_movil/core/providers.dart';
import 'package:rodex_movil/core/storage.dart';
import 'package:rodex_movil/core/theme.dart';
import 'package:rodex_movil/features/auth/auth_controller.dart';
import 'package:rodex_movil/features/auth/login_screen.dart';

/// API que responde como el servidor con el freno activo (429 + retry_after).
class _LockedApi extends ApiClient {
  int calls = 0;

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    calls++;
    throw ApiException(
      'Demasiados intentos fallidos. Espera 1 minuto e inténtalo de nuevo.',
      statusCode: 429,
      code: 'too_many_attempts',
      data: {'retry_after': 3},
    );
  }
}

void main() {
  testWidgets(
    'Freno de intentos: botón desactivado con cuenta regresiva y sin enviar',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final api = _LockedApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (ref) => AuthController(api, SecureStore(), ref),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LoginScreen(),
          ),
        ),
      );

      await tester.enterText(find.byType(TextFormField).at(0), 'demo');
      await tester.enterText(find.byType(TextFormField).at(1), 'incorrecta1');
      await tester.tap(find.byKey(const Key('loginButton')));
      await tester.pump();
      await tester.pump();
      expect(api.calls, 1);

      // Botón desactivado con la cuenta regresiva y el aviso visible.
      expect(find.text('Espera 0:03'), findsOneWidget);
      expect(find.textContaining('Demasiados intentos'), findsOneWidget);
      final btn = tester.widget<FilledButton>(
        find.byKey(const Key('loginButton')),
      );
      expect(btn.onPressed, isNull);

      // Ni tocar el botón ni "Enter" en la contraseña envían otra petición.
      await tester.tap(
        find.byKey(const Key('loginButton')),
        warnIfMissed: false,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(api.calls, 1);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Espera 0:02'), findsOneWidget);

      // Termina la espera: el botón vuelve y el aviso desaparece.
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.textContaining('Demasiados intentos'), findsNothing);
      final again = tester.widget<FilledButton>(
        find.byKey(const Key('loginButton')),
      );
      expect(again.onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );
}
