import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import 'capture_price_screen.dart';
import 'price_intel_repository.dart';
import 'price_intel_screen.dart';

/// Tarjeta "Precios de mercado" de la ficha del producto: competencia
/// (mín/prom/máx y tu posición), proveedor más barato, sugerido y accesos a
/// registrar un precio o aplicar el sugerido.
class MarketPriceCard extends ConsumerStatefulWidget {
  final Product product;

  /// Se llama cuando se aplicó un precio (para recargar la ficha).
  final VoidCallback? onPriceChanged;

  const MarketPriceCard({
    super.key,
    required this.product,
    this.onPriceChanged,
  });

  @override
  ConsumerState<MarketPriceCard> createState() => _MarketPriceCardState();
}

class _MarketPriceCardState extends ConsumerState<MarketPriceCard> {
  PriceSummary? _s;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await ref
          .read(priceIntelRepositoryProvider)
          .product(widget.product.id);
      if (!mounted) return;
      setState(() {
        _s = s;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _capture() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CapturePriceScreen(product: widget.product),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authControllerProvider).me;
    final canCapture = me?.can('price-intel.capture') ?? false;
    final s = _s;
    final c = s?.competition;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.query_stats, size: 20),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Precios de mercado',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (canCapture)
                  TextButton.icon(
                    onPressed: _capture,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Registrar'),
                  ),
              ],
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (s == null || (c == null && s.cheapest == null))
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Sin precios de la competencia ni de proveedores todavía.',
                  style: TextStyle(color: Colors.black54),
                ),
              )
            else ...[
              if (s.flags.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [for (final f in s.flags) PriceFlagChip(flag: f)],
                ),
              const SizedBox(height: 6),
              if (c != null) ...[
                _row(
                  'Competencia (${c.count})',
                  '${money(c.min)} · ${money(c.avg)} · ${money(c.max)}',
                ),
                _row(
                  'Tu posición',
                  s.positionPct == null
                      ? '—'
                      : '${s.positionPct! > 0 ? '+' : ''}${s.positionPct!.toStringAsFixed(1)} %',
                  color: (s.positionPct ?? 0) > 10
                      ? Colors.red
                      : ((s.positionPct ?? 0) < -10 ? Colors.blue : null),
                ),
              ],
              if (s.cheapest != null)
                _row(
                  'Proveedor más barato',
                  '${s.cheapest!.name} · ${money(s.cheapest!.cost)}',
                ),
              if (s.note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 6),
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
                    if (s.canApply)
                      TextButton(
                        onPressed: () async {
                          final ok = await showApplyPriceDialog(
                            context,
                            ref,
                            s,
                          );
                          if (ok && mounted) {
                            _load();
                            widget.onPriceChanged?.call();
                          }
                        },
                        child: const Text('Aplicar'),
                      ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(String k, String v, {Color? color}) => Padding(
    padding: const EdgeInsets.only(bottom: 2, right: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(k, style: const TextStyle(color: Colors.black54)),
        ),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.end,
            style: TextStyle(fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    ),
  );
}
