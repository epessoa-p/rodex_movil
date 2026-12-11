import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/providers.dart';

/// Acceso a los endpoints del POS (productos, clientes, caja, ventas).
class PosRepository {
  final ApiClient _api;
  PosRepository(this._api);

  Future<List<Product>> products({String q = ''}) async =>
      (await productsPage(q: q)).items;

  /// Página de productos (30 por defecto); `hasMore` para cargar la siguiente.
  Future<ProductPage> productsPage({
    String q = '',
    int page = 1,
    int perPage = 30,
  }) async {
    final data = await _api.get(
      '/products',
      query: {'q': q, 'page': page, 'per_page': perPage},
    );
    final meta =
        (data as Map<String, dynamic>)['meta'] as Map<String, dynamic>?;
    final items = _list(data).map((e) => Product.fromJson(e)).toList();

    // Backend sin paginar (sin `meta`): devuelve todo de una vez. Se pagina
    // aquí para que la lista respete igual el tope de 30 por página.
    if (meta == null) {
      final total = items.length;
      final start = ((page - 1) * perPage).clamp(0, total);
      final end = (start + perPage).clamp(0, total);
      return ProductPage(
        items: items.sublist(start, end),
        page: page,
        lastPage: total == 0 ? 1 : (total / perPage).ceil(),
        total: total,
      );
    }

    return ProductPage(
      items: items,
      page: (meta['current_page'] as int?) ?? page,
      lastPage: (meta['last_page'] as int?) ?? page,
      total: (meta['total'] as int?) ?? items.length,
    );
  }

  /// Catálogos para el alta rápida de producto (categorías, marcas, almacenes).
  Future<ProductCatalogs> productFormData() async {
    final data = await _api.get('/product-form-data');
    final d = (data as Map<String, dynamic>)['data'] as Map<String, dynamic>;
    List<IdName> opts(String k) => ((d[k] as List?) ?? [])
        .map((e) => IdName.fromJson(e as Map<String, dynamic>))
        .toList();
    return ProductCatalogs(
      categories: opts('categories'),
      brands: opts('brands'),
      warehouses: opts('warehouses'),
      units: ((d['units'] as List?) ?? [])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(),
      defaultUnit: (d['default_unit'] as String?) ?? 'Unidad',
    );
  }

  /// Alta rápida de producto. Devuelve el producto creado (para agregarlo al POS).
  /// Si [photoPath] está definido, se sube la foto (multipart) como principal.
  Future<Product> createProduct({
    required String name,
    required double price,
    double? cost,
    String? unit,
    String? barcode,
    int? categoryId,
    int? brandId,
    double? initialStock,
    int? warehouseId,
    String? photoPath,
    String? code,
    String? description,
    int? minStock,
    List<int> motoModelIds = const [],
    // Ubicación (ej. PA5-VI2) en [locationWarehouseId].
    String? location,
    int? locationWarehouseId,
  }) async {
    final hasLocation =
        location != null && location.isNotEmpty && locationWarehouseId != null;
    final fields = <String, dynamic>{
      'name': name,
      'price': price,
      'cost': ?cost,
      'unit': ?unit,
      'barcode': ?barcode,
      'code': ?code,
      'description': ?description,
      'min_stock': ?minStock,
      'category_id': ?categoryId,
      'brand_id': ?brandId,
      'initial_stock': ?initialStock,
      'warehouse_id': ?warehouseId,
    };

    Object body = {
      ...fields,
      'moto_models': ?(motoModelIds.isEmpty ? null : motoModelIds),
      if (hasLocation) 'locations': {'$locationWarehouseId': location},
    };
    if (photoPath != null) {
      final form = FormData.fromMap(fields);
      // Multipart: `locations[10]` llega a PHP como arreglo.
      if (hasLocation) {
        form.fields.add(MapEntry('locations[$locationWarehouseId]', location));
      }
      // Multipart: los arreglos van como `moto_models[]` repetido (PHP arma el
      // array con los corchetes; sin ellos solo llegaría el último).
      for (final id in motoModelIds) {
        form.fields.add(MapEntry('moto_models[]', '$id'));
      }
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

    final data = await _api.post('/products', body: body);
    return Product.fromJson((data as Map<String, dynamic>)['data']);
  }

  /// Ficha completa de un producto (precio, stock por almacén, origen, modelos).
  Future<ProductDetail> productDetail(int id) async {
    final data = await _api.get('/products/$id');
    return ProductDetail.fromJson((data as Map<String, dynamic>)['data']);
  }

  /// Edición de datos básicos/comerciales del producto (el stock va por
  /// ajuste). Devuelve la ficha actualizada.
  Future<ProductDetail> updateProduct(
    int id, {
    required String name,
    required double price,
    double? cost,
    String? unit,
    String? barcode,
    String? description,
    int? minStock,
    int? categoryId,
    int? brandId,
    bool active = true,
    String? code,
    // null = no tocar los modelos; lista vacía = quitarlos todos.
    List<int>? motoModelIds,
    // Ubicación por almacén (id → texto; vacío = quitarla). null = no tocar.
    Map<int, String>? locations,
  }) async {
    final data = await _api.put(
      '/products/$id',
      body: {
        'name': name,
        'code': code,
        'moto_models': ?motoModelIds,
        'price': price,
        'cost': cost,
        'unit': unit,
        'barcode': barcode,
        'description': description,
        'min_stock': minStock,
        'category_id': categoryId,
        'brand_id': brandId,
        'active': active,
        if (locations != null && locations.isNotEmpty)
          'locations': {for (final e in locations.entries) '${e.key}': e.value},
      },
    );
    return ProductDetail.fromJson((data as Map<String, dynamic>)['data']);
  }

  /// Sube (o reemplaza) la foto principal del producto. Multipart: el backend
  /// borra la anterior. Devuelve la ficha con `imageUrl` ya actualizado.
  Future<ProductDetail> updateProductPhoto(int id, String photoPath) async {
    final form = FormData.fromMap(<String, dynamic>{});
    form.files.add(
      MapEntry(
        'photo',
        await MultipartFile.fromFile(
          photoPath,
          filename: photoPath.split(RegExp(r'[\/]')).last,
        ),
      ),
    );
    final data = await _api.post('/products/$id/photo', body: form);
    return ProductDetail.fromJson((data as Map<String, dynamic>)['data']);
  }

  /// Quita la foto principal del producto.
  Future<ProductDetail> removeProductPhoto(int id) async {
    final data = await _api.delete('/products/$id/photo');
    return ProductDetail.fromJson((data as Map<String, dynamic>)['data']);
  }

  /// Ajuste rápido de stock: type = 'in' | 'out' | 'set'.
  Future<void> adjustStock({
    required int productId,
    required int warehouseId,
    required String type,
    required double quantity,
    String? reason,
  }) async {
    await _api.post(
      '/products/$productId/stock-adjust',
      body: {
        'warehouse_id': warehouseId,
        'type': type,
        'quantity': quantity,
        'reason': ?reason,
      },
    );
  }

  /// Busca un producto por código escaneado (barcode/sku). Devuelve el match
  /// EXACTO; si no hay exacto pero la búsqueda trae un único resultado, ese.
  Future<Product?> productByCode(String code) async {
    final term = code.trim();
    if (term.isEmpty) return null;
    final results = await products(q: term);
    if (results.isEmpty) return null;

    for (final p in results) {
      if (p.barcode != null && p.barcode!.trim() == term) return p;
    }
    for (final p in results) {
      if (p.sku != null && p.sku!.trim() == term) return p;
    }
    return results.length == 1 ? results.first : null;
  }

  Future<List<Client>> clients({String q = ''}) async {
    final data = await _api.get('/clients', query: {'q': q});
    return _list(data).map((e) => Client.fromJson(e)).toList();
  }

  Future<Client> createClient({
    required String fullName,
    String? idNumber,
    String? phone,
  }) async {
    final data = await _api.post(
      '/clients',
      body: {
        'full_name': fullName,
        if (idNumber != null && idNumber.isNotEmpty) 'id_number': idNumber,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
      },
    );
    return Client.fromJson((data as Map<String, dynamic>)['data']);
  }

  Future<CashSession?> currentSession() async {
    final data = await _api.get('/cash/current-session');
    final d = (data as Map<String, dynamic>)['data'];
    return d == null ? null : CashSession.fromJson(d as Map<String, dynamic>);
  }

  Future<List<CashRegisterOption>> registers() async {
    final data = await _api.get('/cash/registers');
    return _list(data).map((e) => CashRegisterOption.fromJson(e)).toList();
  }

  Future<CashSession> openSession({
    required int cashRegisterId,
    required double openingAmount,
  }) async {
    final data = await _api.post(
      '/cash/open',
      body: {
        'cash_register_id': cashRegisterId,
        'opening_amount': openingAmount,
      },
    );
    return CashSession.fromJson((data as Map<String, dynamic>)['data']);
  }

  Future<void> closeSession({required double closingAmount}) async {
    await _api.post('/cash/close', body: {'closing_amount': closingAmount});
  }

  /// Movimientos (ingresos/gastos) de la sesión de caja abierta.
  Future<List<CashMovement>> sessionMovements() async {
    final data = await _api.get('/cash/movements');
    return _list(data).map((e) => CashMovement.fromJson(e)).toList();
  }

  /// Registra un gasto simple contra la caja abierta. Devuelve la sesión
  /// actualizada (con el nuevo esperado).
  Future<CashSession> registerExpense({
    required double amount,
    required String
    category, // expense_operational | expense_service | expense_transport
    String? concept,
    String method = 'efectivo',
  }) async {
    final data = await _api.post(
      '/cash/expense',
      body: {
        'amount': amount,
        'category': category,
        'concept': ?concept,
        'method': method,
      },
    );
    return CashSession.fromJson((data as Map<String, dynamic>)['data']);
  }

  Future<Sale> createSale({
    int? clientId,
    required List<Map<String, dynamic>> items,
    double discount = 0,
    String method = 'efectivo',
    // Pago mixto: [(método, monto)] que suman el total (ej. efectivo 20 + qr 10).
    List<({String method, double amount})>? payments,
  }) async {
    final data = await _api.post(
      '/sales',
      body: {
        'sale_type': 'cash',
        'method': payments == null || payments.isEmpty
            ? method
            : payments.first.method,
        'client_id': ?clientId,
        'discount': discount,
        'items': items,
        if (payments != null && payments.isNotEmpty)
          'payments': [
            for (final p in payments) {'method': p.method, 'amount': p.amount},
          ],
      },
    );
    return Sale.fromJson((data as Map<String, dynamic>)['data']);
  }

  /// Historial de ventas (paginado). El backend aplica el scope de "solo las
  /// mías" salvo permiso 'sales.view-all-records'.
  Future<SalesPage> sales({
    int page = 1,
    String q = '',
    String? dateFrom,
    String? dateTo,
  }) async {
    final data =
        await _api.get(
              '/sales',
              query: {
                'page': page,
                if (q.isNotEmpty) 'q': q,
                'date_from': ?dateFrom,
                'date_to': ?dateTo,
              },
            )
            as Map<String, dynamic>;

    final items = _list(data).map((e) => Sale.fromJson(e)).toList();
    final meta = (data['meta'] as Map<String, dynamic>?) ?? const {};
    final current = (meta['current_page'] as int?) ?? page;
    final last = (meta['last_page'] as int?) ?? current;

    return SalesPage(items: items, page: current, hasMore: current < last);
  }

  /// Resumen de ventas del día (para el inicio).
  Future<DaySummary> todaySummary() async {
    final data = await _api.get('/sales/summary');
    return DaySummary.fromJson((data as Map<String, dynamic>)['data']);
  }

  /// Detalle completo de una venta (con items) para mostrar el recibo.
  Future<Sale> saleById(int id) async {
    final data = await _api.get('/sales/$id');
    return Sale.fromJson((data as Map<String, dynamic>)['data']);
  }

  List<Map<String, dynamic>> _list(dynamic data) =>
      (((data as Map<String, dynamic>)['data'] as List?) ?? [])
          .cast<Map<String, dynamic>>();
}

/// Catálogos para el alta rápida de producto.
/// Una página del listado de productos.
class ProductPage {
  final List<Product> items;
  final int page;
  final int lastPage;
  final int total;
  const ProductPage({
    required this.items,
    required this.page,
    required this.lastPage,
    required this.total,
  });
  bool get hasMore => page < lastPage;
}

class ProductCatalogs {
  final List<IdName> categories;
  final List<IdName> brands;
  final List<IdName> warehouses;

  /// Unidades de medida de la empresa (mismo catálogo que la web).
  final List<String> units;
  final String defaultUnit;

  const ProductCatalogs({
    required this.categories,
    required this.brands,
    required this.warehouses,
    this.units = const [],
    this.defaultUnit = 'Unidad',
  });

  ProductCatalogs copyWith({List<IdName>? categories, List<IdName>? brands}) =>
      ProductCatalogs(
        categories: categories ?? this.categories,
        brands: brands ?? this.brands,
        warehouses: warehouses,
        units: units,
        defaultUnit: defaultUnit,
      );
}

/// Página de resultados del historial de ventas (para el scroll infinito).
class SalesPage {
  final List<Sale> items;
  final int page;
  final bool hasMore;
  const SalesPage({
    required this.items,
    required this.page,
    required this.hasMore,
  });
}

final posRepositoryProvider = Provider<PosRepository>(
  (ref) => PosRepository(ref.read(apiClientProvider)),
);

/// Sesión de caja actual (para la pantalla de inicio y el POS).
final cashSessionProvider = FutureProvider<CashSession?>(
  (ref) => ref.read(posRepositoryProvider).currentSession(),
);

/// Resumen de ventas del día (para la pantalla de inicio).
final todaySummaryProvider = FutureProvider<DaySummary>(
  (ref) => ref.read(posRepositoryProvider).todaySummary(),
);
