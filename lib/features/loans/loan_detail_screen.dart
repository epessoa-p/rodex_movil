import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/app_toast.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/payment_methods.dart';
import '../../core/providers.dart';
import '../../core/whatsapp.dart';
import '../clients/clients_screen.dart';
import 'loans_repository.dart';

/// Ficha del préstamo: qué sigue afuera y cerrar cada repuesto como
/// "Devolvió" (vuelve al stock) o "Lo usó" (se vende).
class LoanDetailScreen extends ConsumerStatefulWidget {
  final int loanId;
  const LoanDetailScreen({super.key, required this.loanId});

  @override
  ConsumerState<LoanDetailScreen> createState() => _LoanDetailScreenState();
}

class _LoanDetailScreenState extends ConsumerState<LoanDetailScreen> {
  Loan? _loan;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await ref.read(loansRepositoryProvider).detail(widget.loanId);
      if (!mounted) return;
      setState(() {
        _loan = l;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _remind() {
    final l = _loan!;
    final company = ref.read(authControllerProvider).me?.company?.name ?? '';
    final items = l.pendingItems
        .map((i) => '${i.pendingQty} x ${i.name}')
        .join(', ');
    final since = l.loanDate == null
        ? ''
        : ' desde el ${l.loanDate!.day.toString().padLeft(2, '0')}/${l.loanDate!.month.toString().padLeft(2, '0')}';
    WhatsApp.openChat(
      l.borrowerPhone,
      'Hola ${l.borrowerName}, te recordamos que tienes ${l.pendingQty} repuesto(s) prestado(s)$since: $items. '
      '¿Los devuelves o los usaste? Gracias.${company.isEmpty ? '' : ' — $company'}',
    ).then((ok) {
      if (!ok && mounted) {
        AppToast.error(
          context,
          'No hay un teléfono válido para WhatsApp.',
          title: 'Sin teléfono',
        );
      }
    });
  }

  Future<void> _settle({required bool sale, LoanItem? only}) async {
    final l = _loan!;
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => sale
          ? _SaleSheet(loan: l, only: only)
          : _ReturnSheet(loan: l, only: only),
    );
    if (done == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = _loan;
    final me = ref.watch(authControllerProvider).me;
    final canSettle = me?.can('loans.settle') ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l?.code ?? 'Préstamo'),
        actions: [
          if (l != null &&
              !l.closed &&
              WhatsApp.number(l.borrowerPhone) != null)
            IconButton(
              onPressed: _remind,
              icon: const Icon(Icons.chat_outlined, color: Colors.green),
              tooltip: 'Recordar por WhatsApp',
            ),
        ],
      ),
      body: l == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!),
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                children: [
                  _header(l),
                  const SizedBox(height: 12),
                  const Text(
                    'Repuestos',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  for (final i in l.items) _itemCard(i, canSettle && !l.closed),
                  if (l.settlements.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Historial',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final s in l.settlements)
                            ListTile(
                              dense: true,
                              leading: Icon(
                                s.type == 'sale'
                                    ? Icons.shopping_cart_checkout
                                    : Icons.undo,
                                color: s.type == 'sale'
                                    ? Colors.green
                                    : Colors.black54,
                              ),
                              title: Text(
                                '${s.type == 'sale' ? 'Vendido' : 'Devuelto'}: ${s.quantity} × ${s.product ?? ''}',
                              ),
                              subtitle: Text(
                                [
                                  if (s.saleCode != null) s.saleCode!,
                                  if (s.createdAt != null)
                                    '${s.createdAt!.day.toString().padLeft(2, '0')}/${s.createdAt!.month.toString().padLeft(2, '0')} ${s.createdAt!.hour.toString().padLeft(2, '0')}:${s.createdAt!.minute.toString().padLeft(2, '0')}',
                                ].join(' · '),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
      bottomNavigationBar: l == null || l.closed || !canSettle
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: () => _settle(sale: false),
                        icon: const Icon(Icons.undo),
                        label: const Text('Devolvió'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          backgroundColor: Colors.green.shade700,
                        ),
                        onPressed: () => _settle(sale: true),
                        icon: const Icon(Icons.shopping_cart_checkout),
                        label: const Text('Lo usó'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _header(Loan l) {
    final due = l.dueDate;
    return Card(
      margin: EdgeInsets.zero,
      color: l.overdue ? const Color(0xFFFFF5F5) : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  l.borrowerType == 'mechanic'
                      ? Icons.build_outlined
                      : Icons.person,
                  color: Colors.orange.shade800,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.borrowerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _chip(
                  l.overdue ? 'Vencido' : l.statusLabel,
                  l.overdue
                      ? Colors.red
                      : (l.closed ? Colors.green : Colors.orange),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                l.borrowerLabel,
                if (l.borrowerPhone != null && l.borrowerPhone!.isNotEmpty)
                  l.borrowerPhone!,
                if (l.warehouse != null) 'Desde ${l.warehouse}',
              ].join(' · '),
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _kv('Pendiente', '${l.pendingQty} unid.'),
                _kv('Valor', money(l.pendingValue)),
                if (due != null)
                  _kv(
                    'Devolver hasta',
                    '${due.day.toString().padLeft(2, '0')}/${due.month.toString().padLeft(2, '0')}',
                    danger: l.overdue,
                  ),
              ],
            ),
            if (l.notes != null && l.notes!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                l.notes!,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _itemCard(LoanItem i, bool canSettle) {
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    i.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (i.pendingQty > 0)
                  _chip('Pendiente ${i.pendingQty}', Colors.orange)
                else
                  const Icon(Icons.check_circle, color: Colors.green, size: 20),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Prestado ${i.quantity} · Devuelto ${i.returnedQty} · Vendido ${i.soldQty} · ${money(i.unitPrice)}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            if (canSettle && i.pendingQty > 0)
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => _settle(sale: false, only: i),
                      child: const Text('Devolvió'),
                    ),
                    TextButton(
                      onPressed: () => _settle(sale: true, only: i),
                      child: Text(
                        'Lo usó',
                        style: TextStyle(color: Colors.green.shade700),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static Widget _chip(String text, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: c.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );

  static Widget _kv(String k, String v, {bool danger = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(k, style: const TextStyle(fontSize: 11, color: Colors.black54)),
      Text(
        v,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: danger ? Colors.red : null,
        ),
      ),
    ],
  );
}

/// Cantidades a cerrar: todo lo pendiente, o solo el repuesto elegido.
Map<int, int> _initialQty(Loan loan, LoanItem? only) => {
  for (final i in loan.pendingItems)
    i.id: (only == null || only.id == i.id) ? i.pendingQty : 0,
};

class _QtyRow extends StatelessWidget {
  final LoanItem item;
  final int value;
  final ValueChanged<int> onChanged;
  final Widget? trailing;

  const _QtyRow({
    required this.item,
    required this.value,
    required this.onChanged,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(
                  'Pendiente ${item.pendingQty}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: value > 0 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          SizedBox(
            width: 26,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: value < item.pendingQty
                ? () => onChanged(value + 1)
                : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _ReturnSheet extends ConsumerStatefulWidget {
  final Loan loan;
  final LoanItem? only;
  const _ReturnSheet({required this.loan, this.only});

  @override
  ConsumerState<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends ConsumerState<_ReturnSheet> {
  late final Map<int, int> _qty = _initialQty(widget.loan, widget.only);
  bool _saving = false;

  Future<void> _save() async {
    if (_qty.values.every((q) => q <= 0)) {
      AppToast.error(context, 'Indica cuánto devolvió.', title: 'Sin cantidad');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(loansRepositoryProvider)
          .settleReturn(widget.loan.id, _qty);
      if (!mounted) return;
      AppToast.success(context, 'Devolución registrada: volvió al stock.');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) AppToast.apiError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
              'Devolvió',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const Text(
              'Vuelve al stock del almacén del préstamo.',
              style: TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 8),
            for (final i in widget.loan.pendingItems)
              _QtyRow(
                item: i,
                value: _qty[i.id] ?? 0,
                onChanged: (v) => setState(() => _qty[i.id] = v),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.undo),
              label: const Text('Registrar devolución'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SaleSheet extends ConsumerStatefulWidget {
  final Loan loan;
  final LoanItem? only;
  const _SaleSheet({required this.loan, this.only});

  @override
  ConsumerState<_SaleSheet> createState() => _SaleSheetState();
}

class _SaleSheetState extends ConsumerState<_SaleSheet> {
  late final Map<int, int> _qty = _initialQty(widget.loan, widget.only);
  late final Map<int, double> _price = {
    for (final i in widget.loan.pendingItems) i.id: i.unitPrice,
  };
  late int? _clientId = widget.loan.clientId;
  late String _clientName = widget.loan.clientId != null
      ? widget.loan.borrowerName
      : 'Cliente general';
  String _type = 'cash';
  String _method = 'efectivo';
  DateTime _due = DateTime.now().add(const Duration(days: 30));
  bool _saving = false;

  double get _total =>
      _qty.entries.fold(0, (s, e) => s + e.value * (_price[e.key] ?? 0));

  Future<void> _pickClient() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => ClientsScreen(
          onPick: (Client c) {
            Navigator.pop(ctx);
            setState(() {
              _clientId = c.id;
              _clientName = c.fullName;
            });
          },
        ),
      ),
    );
  }

  Future<void> _editPrice(LoanItem i) async {
    final ctrl = TextEditingController(
      text: (_price[i.id] ?? 0).toStringAsFixed(2),
    );
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(i.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Precio unitario',
            prefixText: '$currencySymbol ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(
              ctx,
              double.tryParse(ctrl.text.replaceAll(',', '.')),
            ),
            child: const Text('Aceptar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (v != null && v >= 0 && mounted) setState(() => _price[i.id] = v);
  }

  Future<void> _save() async {
    if (_qty.values.every((q) => q <= 0)) {
      AppToast.error(context, 'Indica cuánto usó.', title: 'Sin cantidad');
      return;
    }
    if (_type == 'credit' && _clientId == null) {
      AppToast.error(
        context,
        'Para vender a crédito elige un cliente registrado.',
        title: 'Falta el cliente',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final (_, code) = await ref
          .read(loansRepositoryProvider)
          .settleSale(
            widget.loan.id,
            lines: {
              for (final e in _qty.entries)
                e.key: (qty: e.value, price: _price[e.key] ?? 0),
            },
            clientId: _clientId,
            saleType: _type,
            method: _method,
            dueDate: _due,
          );
      if (!mounted) return;
      AppToast.success(
        context,
        'Venta ${code ?? ''} registrada con lo que usó.',
      );
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) AppToast.apiError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final methods =
        ref.watch(authControllerProvider).me?.company?.paymentMethods ??
        const ['efectivo'];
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
              'Lo usó: registrar venta',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const Text(
              'El stock ya salió al prestarlo: no se descuenta de nuevo.',
              style: TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 8),
            for (final i in widget.loan.pendingItems)
              _QtyRow(
                item: i,
                value: _qty[i.id] ?? 0,
                onChanged: (v) => setState(() => _qty[i.id] = v),
                trailing: TextButton(
                  onPressed: () => _editPrice(i),
                  child: Text(money(_price[i.id] ?? 0)),
                ),
              ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline),
              title: Text(
                _clientName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: const Text('Cliente de la venta (toca para cambiar)'),
              trailing: _clientId != null
                  ? IconButton(
                      onPressed: () => setState(() {
                        _clientId = null;
                        _clientName = 'Cliente general';
                      }),
                      icon: const Icon(Icons.close),
                      tooltip: 'Cliente general',
                    )
                  : const Icon(Icons.chevron_right),
              onTap: _pickClient,
            ),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'cash',
                  label: Text('Contado'),
                  icon: Icon(Icons.payments_outlined),
                ),
                ButtonSegment(
                  value: 'credit',
                  label: Text('A crédito'),
                  icon: Icon(Icons.schedule),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 8),
            if (_type == 'cash')
              PaymentMethodChips(
                methods: methods,
                value: _method,
                onChanged: (m) => setState(() => _method = m),
              )
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Pagar hasta'),
                trailing: Text(
                  '${_due.day.toString().padLeft(2, '0')}/${_due.month.toString().padLeft(2, '0')}/${_due.year}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _due,
                    firstDate: DateTime(now.year, now.month, now.day),
                    lastDate: now.add(const Duration(days: 365)),
                  );
                  if (d != null && mounted) setState(() => _due = d);
                },
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: Colors.green.shade700,
              ),
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check),
              label: Text('Registrar venta · ${money(_total)}'),
            ),
          ],
        ),
      ),
    );
  }
}
