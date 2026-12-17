import 'dart:async';

import 'package:flutter/material.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_toast.dart';
import '../../core/providers.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;
  Timer? _lockTimer;

  @override
  void initState() {
    super.initState();
    // Si llegamos aquí por un cierre de sesión forzado (token vencido, usuario
    // desactivado), se muestra el motivo arriba una sola vez.
    final auth = ref.read(authControllerProvider.notifier);
    final reason = auth.sessionLostMessage;
    if (reason != null) {
      auth.sessionLostMessage = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) AppToast.info(context, reason, title: 'Sesión cerrada');
      });
    }
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Segundos que faltan del freno de intentos (0 = puede intentar).
  int _lockLeft(DateTime? until) {
    if (until == null) return 0;
    final ms = until.difference(clock.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  /// Refresca la cuenta regresiva cada segundo mientras dure el freno.
  /// Idempotente: se llama desde build y no hace setState en el momento.
  void _ensureLockTimer(DateTime? until) {
    if (_lockLeft(until) == 0 || _lockTimer != null) return;
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_lockLeft(until) == 0) {
        t.cancel();
        _lockTimer = null;
      }
      setState(() {});
    });
  }

  static String _fmt(int s) =>
      '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Future<void> _submit() async {
    if (_lockLeft(ref.read(authControllerProvider).lockedUntil) > 0) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    await ref
        .read(authControllerProvider.notifier)
        .login(_email.text.trim(), _password.text);
    if (mounted) setState(() => _submitting = false);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    _ensureLockTimer(auth.lockedUntil);
    final lockLeft = _lockLeft(auth.lockedUntil);
    // Terminada la espera, el aviso del freno ya no aplica.
    final showError =
        auth.error != null && !(auth.lockedUntil != null && lockLeft == 0);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Isologo de Rodex: símbolo + nombre.
                    Center(
                      child: Image.asset(
                        'assets/branding/isologo.png',
                        key: const Key('rodexIsologo'),
                        height: 96,
                        fit: BoxFit.contain,
                        semanticLabel: 'Rodex',
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'RODEX',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 6,
                        color: Color(0xFF1F1F22),
                        height: 1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Accede a tu negocio',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.outline),
                    ),
                    const SizedBox(height: 28),
                    if (showError)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.error_outline,
                              color: scheme.onErrorContainer,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                auth.error!,
                                style: TextStyle(
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    TextFormField(
                      controller: _email,
                      decoration: const InputDecoration(
                        labelText: 'Usuario o email',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Requerido' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Requerido' : null,
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('loginButton'),
                      onPressed: (_submitting || lockLeft > 0) ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : lockLeft > 0
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.hourglass_top, size: 18),
                                const SizedBox(width: 6),
                                Text('Espera ${_fmt(lockLeft)}'),
                              ],
                            )
                          : const Text('Iniciar sesión'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
