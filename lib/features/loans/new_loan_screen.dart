import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/app_toast.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../clients/clients_screen.dart';
import '../products/products_screen.dart';
import 'loans_repository.dart';

/// Prestar repuestos: quién se los lleva, cuáles y hasta cuándo.
/// El stock sale del almacén del usuario al guardar.
class NewLoanScreen extends ConsumerStatefulWidget {
  const NewLoanScreen({super.key});

  @override
  ConsumerState<NewLoanScreen> createState() => _NewLoanScreenState();
}

class _NewLoanScreenState extends ConsumerState<NewLoanScreen> {
  Borrower? _borrower;
  final List<({Product product, int qty})> _lines = [];
  DateTime _due = DateTime.now().add(const Duration(days: 1));
  final _notes = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickBorrower() async {
    final b = await Navigator.of(context).push<Borrower>(
      MaterialPageRoute(builder: (_) => const BorrowerPickerScreen()),
    );
    if (b != null && mounted) setState(() => _borrower = b);
  }

  Future<void> _addProduct() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => ProductsScreen(
          onPick: (p) {
            Navigator.pop(ctx);
            setState(() {
              final i = _lines.indexWhere((l) => l.product.id == p.id);
              if (i >= 0) {
                final l = _lines[i];
                final max = p.currentStock.floor();
                _lines[i] = (
                  product: l.product,
                  qty: (l.qty + 1).clamp(1, max < 1 ? 1 : max),
                );
              } else {
                _lines.add((product: p, qty: 1));
              }
            });
          },
        ),
      ),
    );
  }

  void _setQty(int i, int qty) {
    final l = _lines[i];
    final max = l.product.currentStock.floor();
    setState(
      () => _lines[i] = (
        product: l.product,
        qty: qty.clamp(1, max < 1 ? 1 : max),
      ),
    );
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Devolver hasta',
    );
    if (d != null && mounted) setState(() => _due = d);
  }

  Future<void> _save() async {
    if (_borrower == null) {
      AppToast.error(
        context,
        'Elige quién se lleva el repuesto.',
        title: 'Falta quién',
      );
      return;
    }
    if (_lines.isEmpty) {
      AppToast.error(
        context,
        'Agrega al menos un repuesto.',
        title: 'Sin repuestos',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final loan = await ref
          .read(loansRepositoryProvider)
          .create(
            borrower: _borrower!,
            items: {for (final l in _lines) l.product.id: l.qty},
            dueDate: _due,
            notes: _notes.text,
          );
      if (!mounted) return;
      AppToast.success(context, 'Préstamo ${loan.code} registrado.');
      Navigator.pop(context, loan);
    } on ApiException catch (e) {
      if (mounted) AppToast.apiError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _borrower;
    return Scaffold(
      appBar: AppBar(title: const Text('Prestar repuesto')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
        children: [
          const Text(
            '¿Quién se lo lleva?',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              onTap: _pickBorrower,
              leading: Icon(
                b == null
                    ? Icons.person_search_outlined
                    : (b.isMechanic ? Icons.build_outlined : Icons.person),
                color: b == null ? Colors.black45 : Colors.orange.shade800,
              ),
              title: Text(
                b?.name ?? 'Elegir mecánico o cliente',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: b == null ? Colors.black54 : null),
              ),
              subtitle: b == null
                  ? null
                  : Text(
                      [b.detail, b.phone]
                          .whereType<String>()
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Repuestos',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                onPressed: _addProduct,
                icon: const Icon(Icons.add),
                label: const Text('Agregar'),
              ),
            ],
          ),
          if (_lines.isEmpty)
            Card(
              margin: EdgeInsets.zero,
              child: InkWell(
                onTap: _addProduct,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.handyman_outlined,
                        color: Colors.black38,
                        size: 32,
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Toca para buscar el repuesto',
                        style: TextStyle(color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          for (var i = 0; i < _lines.length; i++) _lineCard(i),
          const SizedBox(height: 16),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              onTap: _pickDue,
              leading: const Icon(Icons.event_outlined),
              title: const Text('Devolver hasta'),
              subtitle: const Text('Pasada la fecha, sale como vencido'),
              trailing: Text(
                '${_due.day.toString().padLeft(2, '0')}/${_due.month.toString().padLeft(2, '0')}/${_due.year}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Nota (opcional)',
              hintText: 'Ej. para la moto de don Juan',
              border: OutlineInputBorder(),
              counterText: '',
            ),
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
            onPressed: _saving ? null : _save,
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
            label: const Text('Registrar préstamo'),
          ),
        ),
      ),
    );
  }

  Widget _lineCard(int i) {
    final l = _lines[i];
    final p = l.product;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [
                      if (p.code != null) p.code!,
                      'Stock ${qty(p.currentStock)}',
                      if (p.location != null) p.location!,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: l.qty > 1 ? () => _setQty(i, l.qty - 1) : null,
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text(
              '${l.qty}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            IconButton(
              onPressed: l.qty < p.currentStock
                  ? () => _setQty(i, l.qty + 1)
                  : null,
              icon: const Icon(Icons.add_circle_outline),
            ),
            IconButton(
              onPressed: () => setState(() => _lines.removeAt(i)),
              icon: const Icon(Icons.close, color: Colors.red),
              tooltip: 'Quitar',
            ),
          ],
        ),
      ),
    );
  }
}

/// Buscador de mecánicos y clientes; permite registrar un cliente nuevo.
class BorrowerPickerScreen extends ConsumerStatefulWidget {
  const BorrowerPickerScreen({super.key});

  @override
  ConsumerState<BorrowerPickerScreen> createState() =>
      _BorrowerPickerScreenState();
}

class _BorrowerPickerScreenState extends ConsumerState<BorrowerPickerScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Borrower> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final items = await ref
          .read(loansRepositoryProvider)
          .borrowers(_search.text.trim());
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppToast.apiError(context, e);
    }
  }

  Future<void> _newClient() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => ClientsScreen(
          onPick: (Client c) {
            Navigator.pop(ctx);
            Navigator.pop(
              context,
              Borrower(
                type: 'client',
                id: c.id,
                name: c.fullName,
                phone: c.phone,
                detail: 'Cliente',
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('¿Quién se lo lleva?')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(
                hintText: 'Nombre, CI o teléfono',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 300), _load);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.person_add_alt_1_outlined),
            title: const Text('Cliente nuevo o buscar en Clientes'),
            onTap: _newClient,
          ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                ? const Center(
                    child: Text(
                      'Sin resultados',
                      style: TextStyle(color: Colors.black54),
                    ),
                  )
                : ListView.separated(
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final b = _items[i];
                      return ListTile(
                        leading: Icon(
                          b.isMechanic
                              ? Icons.build_outlined
                              : Icons.person_outline,
                          color: b.isMechanic
                              ? Colors.orange.shade800
                              : Colors.blue,
                        ),
                        title: Text(
                          b.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [b.detail, b.phone]
                              .whereType<String>()
                              .where((s) => s.isNotEmpty)
                              .join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.pop(context, b),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
