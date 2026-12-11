import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_toast.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/module_colors.dart';
import '../../core/image_disk_cache.dart';
import '../pos/pos_repository.dart';
import 'new_product_screen.dart';
import 'product_detail_screen.dart';
import 'product_photo.dart';

/// Buscador de productos reutilizable. Si [onPick] está definido, al tocar un
/// producto lo devuelve (para el POS); si no, es solo consulta.
class ProductsScreen extends ConsumerStatefulWidget {
  final void Function(Product)? onPick;
  // Exige stock > 0 para elegir (POS). En false permite elegir sin stock
  // (p. ej. al crear una orden de compra).
  final bool requireStock;

  /// Oculta el "Stock inicial" en el alta de producto (flujos de compra).
  final bool hideInitialStock;

  /// Tab del hub "Inventario": sin AppBar propio.
  final bool embedded;

  /// POS: si lo buscado no está en el inventario, ofrece venderlo como
  /// "venta rápida" con ese nombre (lo abre quien llama).
  final ValueChanged<String>? onQuickSale;

  const ProductsScreen({
    super.key,
    this.onPick,
    this.requireStock = true,
    this.hideInitialStock = false,
    this.embedded = false,
    this.onQuickSale,
  });

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<Product> _items = [];
  bool _loading = true;
  int _page = 1;
  int _lastPage = 1;
  int _total = 0;
  String _q = '';
  String? _error;
  Timer? _debounce;

  /// Producto cuya foto se está subiendo (para el spinner de esa fila).
  int? _photoBusyId;

  /// Fotos en el listado: se puede apagar donde la conexión es mala.
  bool _showPhotos = true;

  @override
  void initState() {
    super.initState();
    // Paginado de 30 por página con paginador al pie (anterior / siguiente).
    _load('');
    _loadPhotoPref();
    pruneThumbCache();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Búsqueda al dejar de escribir (o con Enter).
  void _onSearchChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      if (mounted && v.trim() != _q) _load(v);
    });
  }

  /// Va a la página [page] (reemplaza la lista y vuelve arriba).
  Future<void> _goTo(int page) => _load(_q, page: page);

  /// Selección directa desde la lista (POS/compra): agrega el producto sin abrir
  /// la ficha. Respeta el requisito de stock del modo actual.
  void _pick(Product p) {
    if (widget.requireStock && p.currentStock <= 0) {
      AppToast.error(context, '${p.name}: sin stock disponible.');
      return;
    }
    widget.onPick!(p);
  }

  /// Abre la ficha del producto (stock por almacén, ajustar, atributos). En modo
  /// "picking" la ficha también ofrece "Agregar" y devuelve el Product al POS.
  Future<void> _openDetail(Product p) async {
    final picking = widget.onPick != null;
    final picked = await Navigator.of(context).push<Product>(
      MaterialPageRoute(
        builder: (_) => ProductDetailScreen(
          productId: p.id,
          productName: p.name,
          showAdd: picking,
          requireStock: widget.requireStock,
        ),
      ),
    );
    if (picked != null && widget.onPick != null) widget.onPick!(picked);
  }

  /// Alta rápida de producto. Si se abrió desde el POS, el producto creado se
  /// agrega al carrito; si es consulta, refresca la lista.
  Future<void> _newProduct() async {
    final product = await Navigator.of(context).push<Product>(
      MaterialPageRoute(
        builder: (_) =>
            NewProductScreen(hideInitialStock: widget.hideInitialStock),
      ),
    );
    if (product == null) return;
    if (widget.onPick != null) {
      widget.onPick!(product);
    } else {
      _load(_search.text);
    }
  }

  /// Preferencia guardada en el dispositivo (por defecto: con fotos).
  Future<void> _loadPhotoPref() async {
    try {
      final show = await ref.read(secureStoreProvider).readShowProductPhotos();
      if (mounted && show != _showPhotos) setState(() => _showPhotos = show);
    } catch (_) {
      // Sin almacenamiento disponible: se queda con el valor por defecto.
    }
  }

  void _togglePhotos() {
    final show = !_showPhotos;
    setState(() => _showPhotos = show);
    // Si no se puede guardar, el cambio vale para esta sesión igual.
    ref
        .read(secureStoreProvider)
        .saveShowProductPhotos(show)
        .catchError((_) {});
  }

  /// Atajo del listado: tocar la miniatura cambia la foto sin abrir el
  /// formulario (cámara, galería o quitar). Al volver se refresca solo esa fila.
  /// Toque en la miniatura: con foto, el visor con todas las fotos (y "Cambiar
  /// foto" si puede editar); sin foto, agregar una.
  Future<void> _onThumbTap(Product p, bool canEditPhoto) async {
    // Sin foto, o con las fotos ocultas (modo ahorro de datos: no se descarga
    // nada): el toque sigue siendo el atajo para cambiarla.
    if (p.imageUrl == null || !_showPhotos) {
      if (canEditPhoto) _changePhoto(p);
      return;
    }
    if (_photoBusyId != null) return;
    setState(() => _photoBusyId = p.id);
    List<String> photos;
    try {
      final d = await ref.read(posRepositoryProvider).productDetail(p.id);
      photos = d.photos.isNotEmpty ? d.photos : [p.imageUrl!];
    } catch (_) {
      photos = [p.imageUrl!]; // sin red: al menos la miniatura
    }
    if (!mounted) return;
    setState(() => _photoBusyId = null);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PhotoViewerScreen(
          photos: photos,
          title: p.name,
          onChangePhoto: canEditPhoto ? () => _changePhoto(p) : null,
        ),
      ),
    );
  }

  Future<void> _changePhoto(Product p) async {
    if (_photoBusyId != null) return;
    final updated = await pickAndUpdateProductPhoto(
      context,
      ref,
      productId: p.id,
      productName: p.name,
      hasPhoto: p.imageUrl != null,
      onUploadStart: () {
        if (mounted) setState(() => _photoBusyId = p.id);
      },
    );
    if (!mounted) return;
    setState(() {
      _photoBusyId = null;
      if (updated != null) {
        final i = _items.indexWhere((e) => e.id == p.id);
        if (i >= 0) _items[i] = updated.toProduct();
      }
    });
  }

  Future<void> _load(String q, {int page = 1}) async {
    _debounce?.cancel();
    _q = q.trim();
    setState(() => _loading = true);
    try {
      final res = await ref
          .read(posRepositoryProvider)
          .productsPage(q: _q, page: page);
      if (mounted) {
        setState(() {
          _items = res.items;
          _page = res.page;
          _lastPage = res.lastPage;
          _total = res.total;
          _loading = false;
          _error = null;
        });
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final picking = widget.onPick != null;
    final me = ref.watch(authControllerProvider).me;
    final canCreate = me?.can('products.create') ?? false;
    final canEditPhoto = !picking && (me?.can('products.edit') ?? false);
    final cardFields = me?.company?.posCardFields ?? Company.posCardDefault;
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(title: Text(picking ? 'Agregar producto' : 'Productos')),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              heroTag: 'fab-products',
              backgroundColor: ModuleColors.soft(ModuleColors.products),
              foregroundColor: ModuleColors.onSoft(ModuleColors.products),
              onPressed: _newProduct,
              icon: const Icon(Icons.add),
              label: const Text('Nuevo'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
            child: Row(
              children: [
                Expanded(child: _searchField()),
                if (!picking)
                  IconButton(
                    tooltip: _showPhotos ? 'Ocultar fotos' : 'Mostrar fotos',
                    onPressed: _togglePhotos,
                    icon: Icon(
                      _showPhotos
                          ? Icons.image_outlined
                          : Icons.hide_image_outlined,
                      color: _showPhotos
                          ? ModuleColors.products
                          : Colors.black38,
                    ),
                  ),
              ],
            ),
          ),
          if (!_loading && _error == null && _items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${_rangeLabel()} de $_total producto${_total == 1 ? '' : 's'}'
                  '${_q.isNotEmpty ? ' para «$_q»' : ''}',
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _items.isEmpty
                ? _emptyState()
                : ListView.separated(
                    controller: _scroll,
                    // Espacio final para que el FAB no tape el último ítem.
                    padding: const EdgeInsets.only(bottom: 80),
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final p = _items[i];
                      final low = p.currentStock <= 0;
                      final busy = _photoBusyId == p.id;
                      return ListTile(
                        leading: picking
                            ? null
                            : Tooltip(
                                message: p.imageUrl != null && _showPhotos
                                    ? 'Ver foto'
                                    : (canEditPhoto
                                          ? (p.imageUrl == null
                                                ? 'Agregar foto'
                                                : 'Cambiar foto')
                                          : p.name),
                                child: InkWell(
                                  onTap:
                                      !busy &&
                                          (p.imageUrl != null || canEditPhoto)
                                      ? () => _onThumbTap(p, canEditPhoto)
                                      : null,
                                  // Mantener presionado: cambiar la foto directo.
                                  onLongPress: canEditPhoto && !busy
                                      ? () => _changePhoto(p)
                                      : null,
                                  borderRadius: BorderRadius.circular(12),
                                  child: ProductThumb(
                                    // Apagadas: marcador, sin descargar nada,
                                    // pero el atajo de la foto sigue vivo.
                                    imageUrl: _showPhotos ? p.imageUrl : null,
                                    // Aunque no se muestre, se distingue con
                                    // color cuál tiene foto y cuál no.
                                    hasPhoto: p.imageUrl != null,
                                    showBadge: canEditPhoto,
                                    busy: busy,
                                  ),
                                ),
                              ),
                        title: Text(p.name),
                        // POS: los datos que eligió la empresa. Inventario:
                        // los mismos, pero el stock siempre.
                        subtitle: ProductInfoLines(
                          product: p,
                          fields: cardFields,
                          alwaysStock: !picking,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              money(p.price),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (picking) ...[
                              const SizedBox(width: 2),
                              IconButton(
                                tooltip: 'Ver ficha y foto',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.info_outline,
                                  color: Colors.black45,
                                ),
                                onPressed: () => _openDetail(p),
                              ),
                              IconButton(
                                tooltip: 'Agregar',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  Icons.add_circle,
                                  color: low && widget.requireStock
                                      ? Colors.black26
                                      : Theme.of(context).colorScheme.primary,
                                ),
                                onPressed: () => _pick(p),
                              ),
                            ] else ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.chevron_right,
                                color: low ? Colors.red : Colors.black26,
                              ),
                            ],
                          ],
                        ),
                        // En POS/compra: tocar agrega directo; mantener
                        // pulsado abre la ficha (stock, ajustar, etc.).
                        onTap: () => picking ? _pick(p) : _openDetail(p),
                        onLongPress: picking ? () => _openDetail(p) : null,
                      );
                    },
                  ),
          ),
        ],
      ),
      // Paginador como barra inferior: el FAB queda por encima y no lo tapa.
      bottomNavigationBar: !_loading && _error == null && _lastPage > 1
          ? _Pager(page: _page, lastPage: _lastPage, onChanged: _goTo)
          : null,
    );
  }

  Widget _searchField() => TextField(
    controller: _search,
    decoration: InputDecoration(
      hintText: 'Buscar por nombre, código o SKU',
      prefixIcon: const Icon(Icons.search),
      suffixIcon: IconButton(
        icon: const Icon(Icons.clear),
        onPressed: () {
          _search.clear();
          _load('');
        },
      ),
    ),
    textInputAction: TextInputAction.search,
    onChanged: _onSearchChanged,
    onSubmitted: _load,
  );

  /// Sin resultados. En el POS, si buscó algo, ofrece la venta rápida.
  Widget _emptyState() {
    final quick = widget.onQuickSale;
    if (quick == null || _q.isEmpty) {
      return const Center(child: Text('Sin productos.'));
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off, size: 40, color: Colors.black26),
            const SizedBox(height: 8),
            Text(
              '«$_q» no está en el inventario.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              'Si lo tienes en físico, véndelo igual:',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54, fontSize: 13),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              icon: const Icon(Icons.bolt),
              label: const Text('Venta rápida'),
              onPressed: () => quick(_q),
            ),
          ],
        ),
      ),
    );
  }

  String _rangeLabel() {
    if (_items.isEmpty) return '0';
    final start = (_page - 1) * 30 + 1;
    return '$start–${start + _items.length - 1}';
  }
}

/// Barra de paginación: progreso, ⏮ ‹ píldora "Página X de Y" › ⏭.
/// La píldora abre un selector para saltar a cualquier página (útil con
/// muchos productos). Toma el color del módulo Inventario.
class _Pager extends StatelessWidget {
  final int page;
  final int lastPage;
  final ValueChanged<int> onChanged;
  const _Pager({
    required this.page,
    required this.lastPage,
    required this.onChanged,
  });

  static const _color = ModuleColors.products;

  Future<void> _jump(BuildContext context) async {
    final target = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ir a la página',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              const SizedBox(height: 10),
              // Rejilla de números: con pocas páginas entran todas de un vistazo.
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 1; i <= lastPage; i++)
                        ChoiceChip(
                          label: Text('$i'),
                          selected: i == page,
                          selectedColor: ModuleColors.soft(_color),
                          labelStyle: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: i == page
                                ? ModuleColors.onSoft(_color)
                                : Colors.black87,
                          ),
                          onSelected: (_) => Navigator.pop(ctx, i),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (target != null && target != page) onChanged(target);
  }

  @override
  Widget build(BuildContext context) {
    final onColor = ModuleColors.onSoft(_color);
    final first = page <= 1;
    final last = page >= lastPage;

    Widget arrow(
      String tooltip,
      IconData icon,
      bool disabled,
      VoidCallback onTap, {
      bool filled = false,
    }) => IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      style: filled
          ? IconButton.styleFrom(
              backgroundColor: disabled
                  ? Colors.black.withValues(alpha: .05)
                  : ModuleColors.soft(_color),
              foregroundColor: disabled ? Colors.black26 : onColor,
              shape: const CircleBorder(),
            )
          : null,
      color: disabled ? Colors.black26 : onColor.withValues(alpha: .8),
      icon: Icon(icon, size: filled ? 22 : 20),
      onPressed: disabled ? null : onTap,
    );

    return Material(
      elevation: 6,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Progreso: qué parte del listado se está viendo.
            LinearProgressIndicator(
              value: lastPage <= 0 ? 0 : page / lastPage,
              minHeight: 3,
              backgroundColor: ModuleColors.soft(_color),
              color: _color,
            ),
            // Compacto: a 360 dp caben los 4 botones + la píldora; esta va en
            // Expanded para que nunca desborde (ver rodex-debug-overflow-anr).
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: [
                  arrow('Primera', Icons.first_page, first, () => onChanged(1)),
                  arrow(
                    'Anterior',
                    Icons.chevron_left,
                    first,
                    () => onChanged(page - 1),
                    filled: true,
                  ),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: lastPage > 1 ? () => _jump(context) : null,
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: BoxDecoration(
                          color: ModuleColors.soft(_color),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                'Página $page de $lastPage',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: onColor,
                                ),
                              ),
                            ),
                            if (lastPage > 1) ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.unfold_more,
                                size: 16,
                                color: onColor.withValues(alpha: .7),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  arrow(
                    'Siguiente',
                    Icons.chevron_right,
                    last,
                    () => onChanged(page + 1),
                    filled: true,
                  ),
                  arrow(
                    'Última',
                    Icons.last_page,
                    last,
                    () => onChanged(lastPage),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Datos de un producto en el listado según lo que eligió la empresa
/// (`posCardFields`): código · marca · categoría · modelos, la ubicación con
/// su ícono y el stock. "Sin stock" se avisa siempre.
class ProductInfoLines extends StatelessWidget {
  final Product product;
  final List<String> fields;

  /// Inventario: el stock se ve aunque la empresa no lo haya elegido.
  final bool alwaysStock;

  const ProductInfoLines({
    super.key,
    required this.product,
    required this.fields,
    this.alwaysStock = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = product;
    bool on(String f) => fields.contains(f);
    final parts = <String>[
      if (on('code')) p.code ?? p.sku ?? '',
      if (on('brand')) p.brand ?? '',
      if (on('category')) p.category ?? '',
      if (on('models')) p.modelsText ?? '',
    ].where((e) => e.isNotEmpty).toList();
    final noStock = p.currentStock <= 0;
    final stock = alwaysStock || on('stock')
        ? 'Stock: ${qty(p.currentStock)} ${p.unit ?? ''}'.trim()
        : (noStock ? 'Sin stock' : null);
    final location = on('location') ? p.location : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (parts.isNotEmpty)
          Text(
            parts.join('  ·  '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (location != null || stock != null)
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (location != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.place, size: 14, color: Colors.red),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Text(
                        location,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                  ],
                ),
              if (stock != null)
                Text(
                  stock,
                  style: noStock ? const TextStyle(color: Colors.red) : null,
                ),
            ],
          ),
      ],
    );
  }
}
