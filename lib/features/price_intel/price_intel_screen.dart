import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/app_toast.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import 'capture_price_screen.dart';
import 'price_intel_repository.dart';

/// Precios de mercado: alertas (estás caro, margen apretado, proveedor más
/// barato…) con el precio sugerido, y el botón para registrar precios.
class PriceIntelScreen extends ConsumerStatefulWidget {
  const PriceIntelScreen({super.key});

  @override
  ConsumerState<PriceIntelScreen> createState() => _PriceIntelScreenState();
}

class _PriceIntelScreenState extends ConsumerState<PriceIntelScreen> {
  List<PriceSummary> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final items = await ref.read(priceIntelRepositoryProvider).alerts();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _capture() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const CapturePriceScreen()));
    if (mounted) _load();
  }

  Future<void> _apply(PriceSummary s) async {
    final applied = await showApplyPriceDialog(context, ref, s);
    if (applied && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authControllerProvider).me;
    final canCapture = me?.can('price-intel.capture') ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Precios de mercado')),
      floatingActionButton: canCapture
          ? FloatingActionButton.extended(
              onPressed: _capture,
              icon: const Icon(Icons.sell_outlined),
              label: const Text('Registrar precio'),
            )
          : null,
      body: _loading && _items.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: _items.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 80),
                        Icon(
                          Icons.verified_outlined,
                          size: 48,
                          color: Colors.black26,
                        ),
                        SizedBox(height: 8),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 32),
                          child: Text(
                            'Sin alertas. Registra precios de la competencia o cotizaciones de proveedores para comparar.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.black54),
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 88),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) => _AlertTile(
                        s: _items[i],
                        onApply:
                            _items[i].canApply && _items[i].suggested != null
                            ? () => _apply(_items[i])
                            : null,
                      ),
                    ),
            ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  final PriceSummary s;
  final VoidCallback? onApply;
  const _AlertTile({required this.s, this.onApply});

  @override
  Widget build(BuildContext context) {
    final c = s.competition;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [for (final f in s.flags) PriceFlagChip(flag: f)],
          ),
          const SizedBox(height: 4),
          Text(
            [
              'Tu precio ${money(s.price)}',
              if (c != null)
                'Competencia ${money(c.avg)} (${_pct(s.positionPct)})',
              if (s.savings > 0 && s.cheapest != null)
                '${s.cheapest!.name} ${money(s.cheapest!.cost)}',
            ].join(' · '),
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          if (s.note != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                s.note!,
                style: const TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          if (s.suggested != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Sugerido ${money(s.suggested!)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (onApply != null)
                  TextButton(onPressed: onApply, child: const Text('Aplicar')),
              ],
            ),
        ],
      ),
    );
  }
}

String _pct(double? v) =>
    v == null ? '—' : '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)} %';

/// Chip de una alerta (estás caro, margen apretado…).
class PriceFlagChip extends StatelessWidget {
  final String flag;
  const PriceFlagChip({super.key, required this.flag});

  @override
  Widget build(BuildContext context) {
    final color = switch (flag) {
      'expensive' => Colors.red,
      'margin' => Colors.orange.shade800,
      'supplier' => Colors.green.shade700,
      _ => Colors.blue,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        kPriceFlags[flag] ?? flag,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Diálogo para aplicar el sugerido (editable) con el margen resultante.
/// Devuelve true si se aplicó.
Future<bool> showApplyPriceDialog(
  BuildContext context,
  WidgetRef ref,
  PriceSummary s,
) async {
  final ctrl = TextEditingController(
    text: (s.suggested ?? s.price).toStringAsFixed(2),
  );
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final v = double.tryParse(ctrl.text.replaceAll(',', '.')) ?? 0;
        final margin = s.cost > 0 ? (v - s.cost) / s.cost * 100 : null;
        return AlertDialog(
          title: Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                onChanged: (_) => setLocal(() {}),
                decoration: InputDecoration(
                  labelText: 'Nuevo precio',
                  prefixText: '$currencySymbol ',
                ),
              ),
              const SizedBox(height: 8),
              Text('Antes ${money(s.price)}'),
              if (margin != null)
                Text(
                  'Margen ${margin.toStringAsFixed(1)} %',
                  style: TextStyle(
                    color: margin < s.minMargin
                        ? Colors.red
                        : Colors.green.shade700,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: v > 0 ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Aplicar'),
            ),
          ],
        );
      },
    ),
  );
  final price = double.tryParse(ctrl.text.replaceAll(',', '.')) ?? 0;
  ctrl.dispose();
  if (ok != true || price <= 0 || !context.mounted) return false;
  try {
    await ref.read(priceIntelRepositoryProvider).apply(s.id, price);
    if (context.mounted) {
      AppToast.success(context, 'Precio actualizado a ${money(price)}.');
    }
    return true;
  } on ApiException catch (e) {
    if (context.mounted) AppToast.apiError(context, e);
    return false;
  }
}
