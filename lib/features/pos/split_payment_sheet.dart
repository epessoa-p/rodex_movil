import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/payment_methods.dart';
import '../../core/sheet_focus.dart';

/// Valor de la forma de pago "Mixto" en el POS (no es un método del backend).
const kSplitPayment = 'mixto';

/// Pide un pago mixto: parte en efectivo y parte con otra forma (QR,
/// transferencia o tarjeta). Al escribir un monto, el otro se completa con lo
/// que falta; solo deja confirmar si suman exacto el total. Devuelve los
/// pagos, o null si se cancela.
Future<List<({String method, double amount})>?> showSplitPaymentSheet(
  BuildContext context, {
  required double total,
  required List<String> methods,
}) {
  return showModalBottomSheet<List<({String method, double amount})>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SplitPaymentSheet(total: total, methods: methods),
  );
}

class _SplitPaymentSheet extends StatefulWidget {
  final double total;
  final List<String> methods;
  const _SplitPaymentSheet({required this.total, required this.methods});

  @override
  State<_SplitPaymentSheet> createState() => _SplitPaymentSheetState();
}

class _SplitPaymentSheetState extends State<_SplitPaymentSheet> {
  final _cash = TextEditingController();
  final _other = TextEditingController();
  // Foco diferido (sin autofocus en hojas: evita el cuelgue en algunos Android).
  late final _focus = SheetFocus(this);
  late String _otherMethod = _others.first;

  List<String> get _others =>
      widget.methods.where((m) => !isCashMethod(m)).toList();

  static double _parse(String s) =>
      double.tryParse(s.trim().replaceAll(',', '.')) ?? 0;

  double get _cashAmount => _round(_parse(_cash.text));
  double get _otherAmount => _round(_parse(_other.text));
  double get _diff => _round(widget.total - _cashAmount - _otherAmount);
  bool get _ok => _cashAmount > 0 && _otherAmount > 0 && _diff.abs() < 0.005;

  static double _round(double v) => (v * 100).roundToDouble() / 100;

  @override
  void dispose() {
    _cash.dispose();
    _other.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Escribió en uno: el otro se completa con lo que falta.
  void _fill(TextEditingController typed, TextEditingController rest) {
    final v = _parse(typed.text);
    final r = _round(widget.total - v);
    rest.text = typed.text.trim().isEmpty
        ? ''
        : (r < 0 ? 0 : r).toStringAsFixed(2);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final inputFmt = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Pago mixto',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Text(
              'Total a cobrar: ${money(widget.total)}',
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _cash,
              focusNode: _focus.node,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: inputFmt,
              onChanged: (_) => _fill(_cash, _other),
              decoration: InputDecoration(
                labelText: 'Efectivo',
                prefixIcon: Icon(paymentMethodIcon('efectivo')),
                prefixText: '$currencySymbol ',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            if (_others.length > 1) ...[
              Wrap(
                spacing: 6,
                children: [
                  for (final m in _others)
                    ChoiceChip(
                      avatar: Icon(paymentMethodIcon(m), size: 18),
                      label: Text(paymentMethodLabel(m)),
                      selected: _otherMethod == m,
                      onSelected: (_) => setState(() => _otherMethod = m),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _other,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: inputFmt,
              onChanged: (_) => _fill(_other, _cash),
              decoration: InputDecoration(
                labelText: paymentMethodLabel(_otherMethod),
                prefixIcon: Icon(paymentMethodIcon(_otherMethod)),
                prefixText: '$currencySymbol ',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(
                  _ok ? Icons.check_circle : Icons.error_outline,
                  size: 18,
                  color: _ok ? Colors.green : Colors.red,
                ),
                const SizedBox(width: 4),
                Text(
                  _ok
                      ? 'Cuadra con el total'
                      : (_diff > 0
                            ? 'Falta ${money(_diff)}'
                            : 'Sobra ${money(-_diff)}'),
                  style: TextStyle(
                    color: _ok ? Colors.green : Colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _ok
                  ? () => Navigator.pop(context, [
                      (method: 'efectivo', amount: _cashAmount),
                      (method: _otherMethod, amount: _otherAmount),
                    ])
                  : null,
              icon: const Icon(Icons.check),
              label: Text(
                _ok
                    ? 'Cobrar · Efectivo ${money(_cashAmount)} + ${paymentMethodLabel(_otherMethod)} ${money(_otherAmount)}'
                    : 'Confirmar cobro',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
