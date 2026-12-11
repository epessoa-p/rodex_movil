import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/providers.dart';

/// Análisis de precios (`/price-intel`): captura rápida de precios de la
/// competencia o cotizaciones de proveedores y resumen por producto.

double _d(dynamic v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
double? _dn(dynamic v) => v == null ? null : _d(v);

/// Tienda de la competencia o proveedor (id + nombre).
class PriceSource {
  final int id;
  final String name;
  const PriceSource(this.id, this.name);

  factory PriceSource.fromJson(Map<String, dynamic> j) =>
      PriceSource(j['id'] as int, (j['name'] as String?) ?? '');
}

class CompetitionStats {
  final double min, avg, max;
  final int count;
  final List<({String name, double price, String date})> stores;

  const CompetitionStats({
    required this.min,
    required this.avg,
    required this.max,
    required this.count,
    this.stores = const [],
  });

  factory CompetitionStats.fromJson(Map<String, dynamic> j) => CompetitionStats(
    min: _d(j['min']),
    avg: _d(j['avg']),
    max: _d(j['max']),
    count: (j['count'] as num?)?.toInt() ?? 0,
    stores: ((j['stores'] as List?) ?? [])
        .map(
          (s) => (
            name: '${(s as Map)['name'] ?? ''}',
            price: _d(s['price']),
            date: '${s['date'] ?? ''}',
          ),
        )
        .toList(),
  );
}

/// Resumen de precios de mercado de un producto (también fila de alertas).
class PriceSummary {
  final int id;
  final String name;
  final double price;
  final double cost;
  final double? marginPct;
  final double minMargin;
  final CompetitionStats? competition;
  final double? positionPct;
  final ({String name, double cost, String origin})? cheapest;
  final double savings;
  final double? suggested;
  final double? suggestedMarginPct;
  final List<String> flags;
  final String? note;
  final bool canApply;

  const PriceSummary({
    required this.id,
    required this.name,
    required this.price,
    required this.cost,
    this.marginPct,
    this.minMargin = 15,
    this.competition,
    this.positionPct,
    this.cheapest,
    this.savings = 0,
    this.suggested,
    this.suggestedMarginPct,
    this.flags = const [],
    this.note,
    this.canApply = false,
  });

  factory PriceSummary.fromJson(Map<String, dynamic> j, {bool? canApply}) {
    final ch = j['cheapest'] as Map<String, dynamic>?;
    return PriceSummary(
      id: j['id'] as int,
      name: (j['name'] as String?) ?? '',
      price: _d(j['price']),
      cost: _d(j['cost']),
      marginPct: _dn(j['margin_pct']),
      minMargin: _d(j['min_margin'] ?? 15),
      competition: j['competition'] is Map<String, dynamic>
          ? CompetitionStats.fromJson(j['competition'] as Map<String, dynamic>)
          : null,
      positionPct: _dn(j['position_pct']),
      cheapest: ch == null
          ? null
          : (
              name: '${ch['name'] ?? ''}',
              cost: _d(ch['cost']),
              origin: '${ch['origin'] ?? ''}',
            ),
      savings: _d(j['savings']),
      suggested: _dn(j['suggested']),
      suggestedMarginPct: _dn(j['suggested_margin_pct']),
      flags: ((j['flags'] as List?) ?? []).map((e) => '$e').toList(),
      note: j['note'] as String?,
      canApply: canApply ?? (j['can_apply'] as bool?) ?? false,
    );
  }
}

/// Etiqueta y color de cada alerta (igual que la web).
const kPriceFlags = {
  'expensive': 'Estás caro',
  'cheap': 'Podrías subir',
  'margin': 'Margen apretado',
  'supplier': 'Proveedor más barato',
};

class PriceIntelRepository {
  final ApiClient _api;
  PriceIntelRepository(this._api);

  Future<
    ({
      List<PriceSource> competitors,
      List<PriceSource> suppliers,
      List<PriceSource> brands,
    })
  >
  sources() async {
    final d = await _api.get('/price-intel/sources') as Map<String, dynamic>;
    List<PriceSource> list(String k) => ((d[k] as List?) ?? [])
        .map((e) => PriceSource.fromJson(e as Map<String, dynamic>))
        .toList();
    return (
      competitors: list('competitors'),
      suppliers: list('suppliers'),
      brands: list('brands'),
    );
  }

  Future<PriceSource> createCompetitor(String name) async {
    final d =
        await _api.post('/price-intel/competitors', body: {'name': name})
            as Map<String, dynamic>;
    return PriceSource.fromJson(d['data'] as Map<String, dynamic>);
  }

  /// [type]: competitor | supplier_quote. Devuelve el resumen actualizado.
  Future<PriceSummary> createObservation({
    required int productId,
    required String type,
    required int sourceId,
    required double price,
    String? notes,
    int? brandId,
    String? photoPath,
  }) async {
    final fields = <String, dynamic>{
      'product_id': productId,
      'source_type': type,
      type == 'competitor' ? 'competitor_id' : 'supplier_id': sourceId,
      'price': price,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'brand_id': ?brandId,
    };
    Object body = fields;
    if (photoPath != null) {
      final form = FormData.fromMap(fields);
      form.files.add(
        MapEntry(
          'photo',
          await MultipartFile.fromFile(
            photoPath,
            filename: photoPath.split(RegExp(r'[\\/]')).last,
          ),
        ),
      );
      body = form;
    }
    final d =
        await _api.post('/price-intel/observations', body: body)
            as Map<String, dynamic>;
    return PriceSummary.fromJson(d['data'] as Map<String, dynamic>);
  }

  Future<PriceSummary> product(int id) async {
    final d =
        await _api.get('/price-intel/products/$id') as Map<String, dynamic>;
    return PriceSummary.fromJson(d['data'] as Map<String, dynamic>);
  }

  Future<List<PriceSummary>> alerts() async {
    final d = await _api.get('/price-intel/alerts') as Map<String, dynamic>;
    final canApply = (d['can_apply'] as bool?) ?? false;
    return ((d['data'] as List?) ?? [])
        .map(
          (e) => PriceSummary.fromJson(
            e as Map<String, dynamic>,
            canApply: canApply,
          ),
        )
        .toList();
  }

  Future<PriceSummary> apply(int productId, double price) async {
    final d =
        await _api.post(
              '/price-intel/products/$productId/apply',
              body: {'price': price},
            )
            as Map<String, dynamic>;
    return PriceSummary.fromJson(d['data'] as Map<String, dynamic>);
  }
}

final priceIntelRepositoryProvider = Provider<PriceIntelRepository>(
  (ref) => PriceIntelRepository(ref.read(apiClientProvider)),
);
