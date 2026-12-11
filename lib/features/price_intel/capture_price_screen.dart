import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_client.dart';
import '../../core/app_toast.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../products/products_screen.dart';
import 'price_intel_repository.dart';

/// Captura rápida de un precio: de la competencia (lo viste o te lo contaron)
/// o la cotización de un proveedor. Muestra al instante cómo queda tu precio.
/// Tras guardar se queda en la pantalla para "registrar otro".
class CapturePriceScreen extends ConsumerStatefulWidget {
  /// Producto ya elegido (desde la ficha del producto).
  final Product? product;
  const CapturePriceScreen({super.key, this.product});

  @override
  ConsumerState<CapturePriceScreen> createState() => _CapturePriceScreenState();
}

class _CapturePriceScreenState extends ConsumerState<CapturePriceScreen> {
  late Product? _product = widget.product;
  String _type = 'competitor';
  List<PriceSource> _competitors = [];
  List<PriceSource> _suppliers = [];
  List<PriceSource> _brands = [];
  int? _brandId; // null = la marca del producto
  PriceSource? _source;
  final _price = TextEditingController();
  final _notes = TextEditingController();
  String? _photo;
  bool _loading = true;
  bool _saving = false;
  int _saved = 0;

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  @override
  void dispose() {
    _price.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    try {
      final s = await ref.read(priceIntelRepositoryProvider).sources();
      if (!mounted) return;
      setState(() {
        _competitors = s.competitors;
        _suppliers = s.suppliers;
        _brands = s.brands;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppToast.apiError(context, e);
    }
  }

  List<PriceSource> get _options =>
      _type == 'competitor' ? _competitors : _suppliers;

  double get _value =>
      double.tryParse(_price.text.trim().replaceAll(',', '.')) ?? 0;

  Future<void> _pickProduct() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => ProductsScreen(
          requireStock: false,
          onPick: (p) {
            Navigator.pop(ctx);
            setState(() => _product = p);
          },
        ),
      ),
    );
  }

  Future<void> _newCompetitor() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nueva tienda'),
        content: TextField(
          controller: ctrl,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Nombre de la tienda'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Agregar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final c = await ref
          .read(priceIntelRepositoryProvider)
          .createCompetitor(name.toUpperCase());
      if (!mounted) return;
      setState(() {
        _competitors = [c, ..._competitors];
        _source = c;
      });
    } on ApiException catch (e) {
      if (mounted) AppToast.apiError(context, e);
    }
  }

  Future<void> _takePhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (picked != null && mounted) setState(() => _photo = picked.path);
  }

  Future<void> _save() async {
    final p = _product;
    if (p == null) {
      AppToast.error(context, 'Elige el producto.', title: 'Falta el producto');
      return;
    }
    if (_source == null) {
      AppToast.error(
        context,
        _type == 'competitor'
            ? 'Elige la tienda de la competencia.'
            : 'Elige el proveedor.',
        title: 'Falta dónde',
      );
      return;
    }
    if (_value <= 0) {
      AppToast.error(context, 'Escribe el precio.', title: 'Falta el precio');
      return;
    }
    setState(() => _saving = true);
    try {
      final s = await ref
          .read(priceIntelRepositoryProvider)
          .createObservation(
            productId: p.id,
            type: _type,
            sourceId: _source!.id,
            price: _value,
            notes: _notes.text,
            brandId: _type == 'competitor' ? _brandId : null,
            photoPath: _photo,
          );
      if (!mounted) return;
      final comp = s.competition;
      AppToast.success(
        context,
        comp == null
            ? 'Precio registrado.'
            : 'Competencia: promedio ${money(comp.avg)} (${comp.count} tienda${comp.count == 1 ? '' : 's'}).',
        title: 'Guardado',
      );
      // Listo para registrar otro: queda el producto, el tipo y la tienda.
      setState(() {
        _saved++;
        _price.clear();
        _notes.clear();
        _photo = null;
      });
    } on ApiException catch (e) {
      if (mounted) AppToast.apiError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _product;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _saved == 0 ? 'Registrar precio' : 'Registrar otro ($_saved)',
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    onTap: _pickProduct,
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(
                      p?.name ?? 'Elegir producto',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p == null ? Colors.black54 : null,
                      ),
                    ),
                    subtitle: p == null
                        ? null
                        : Text('Tu precio: ${money(p.price)}'),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'competitor',
                      label: Text('Competencia'),
                      icon: Icon(Icons.storefront_outlined),
                    ),
                    ButtonSegment(
                      value: 'supplier_quote',
                      label: Text('Proveedor'),
                      icon: Icon(Icons.local_shipping_outlined),
                    ),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() {
                    _type = s.first;
                    _source = null;
                  }),
                ),
                const SizedBox(height: 10),
                Text(
                  _type == 'competitor' ? '¿En qué tienda?' : '¿Qué proveedor?',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final o in _options.take(12))
                      ChoiceChip(
                        label: Text(o.name),
                        selected: _source?.id == o.id,
                        onSelected: (_) => setState(() => _source = o),
                      ),
                    if (_type == 'competitor')
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 18),
                        label: const Text('Nueva tienda'),
                        onPressed: _newCompetitor,
                      ),
                  ],
                ),
                if (_type == 'supplier_quote' && _suppliers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Aún no hay proveedores. Créalos en Compras → Proveedores.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ),
                if (_type == 'competitor' && _brands.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    key: const Key('capture-brand'),
                    initialValue: _brandId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Marca que ofrece la tienda',
                      prefixIcon: Icon(Icons.sell_outlined),
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('La del producto'),
                      ),
                      for (final b in _brands)
                        DropdownMenuItem<int?>(
                          value: b.id,
                          child: Text(b.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _brandId = v),
                  ),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    labelText: _type == 'competitor'
                        ? 'Precio en esa tienda'
                        : 'Costo cotizado',
                    prefixText: '$currencySymbol ',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (p != null && _value > 0) _comparison(p),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'Nota (opcional)',
                    hintText: 'Ej. me lo dijo un cliente, promoción',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                if (_photo == null)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: _takePhoto,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Foto de la etiqueta (opcional)'),
                  )
                else
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          File(_photo!),
                          width: 64,
                          height: 64,
                          fit: BoxFit.cover,
                          cacheWidth: 192,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(child: Text('Foto lista')),
                      TextButton(
                        onPressed: () => setState(() => _photo = null),
                        child: const Text('Quitar'),
                      ),
                    ],
                  ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _saving || _loading ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check),
            label: const Text('Guardar precio'),
          ),
        ),
      ),
    );
  }

  /// "Tu precio 50 · estás +12 % más caro" (o cuánto ganarías con el proveedor).
  Widget _comparison(Product p) {
    final v = _value;
    if (_type == 'supplier_quote') {
      final margin = (p.price - v) / v * 100;
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          'Con este costo ganarías ${margin.toStringAsFixed(1)} % vendiendo a ${money(p.price)}',
          style: TextStyle(
            color: margin < 15 ? Colors.red : Colors.green.shade700,
          ),
        ),
      );
    }
    final diff = (p.price - v) / v * 100;
    final same = diff.abs() < 0.5;
    final color = same
        ? Colors.black54
        : (diff > 0 ? Colors.red : Colors.green.shade700);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(
            same
                ? Icons.drag_handle
                : (diff > 0 ? Icons.arrow_upward : Icons.arrow_downward),
            size: 18,
            color: color,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              same
                  ? 'Tu precio ${money(p.price)} · igual que esa tienda'
                  : 'Tu precio ${money(p.price)} · estás ${diff.abs().toStringAsFixed(1)} % más ${diff > 0 ? 'caro' : 'barato'}',
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
