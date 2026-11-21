import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import 'loan_detail_screen.dart';
import 'loans_repository.dart';
import 'new_loan_screen.dart';

/// Préstamos de repuestos: Pendientes / Vencidos / Cerrados.
class LoansScreen extends ConsumerStatefulWidget {
  const LoansScreen({super.key});

  @override
  ConsumerState<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends ConsumerState<LoansScreen>
    with SingleTickerProviderStateMixin {
  static const _statuses = ['pending', 'overdue', 'closed'];

  late final _tabs = TabController(length: 3, vsync: this);
  final _search = TextEditingController();
  Timer? _debounce;
  List<Loan> _items = [];
  LoanCounts _counts = const LoanCounts();
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging) _load();
    });
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final (items, counts) = await ref
          .read(loansRepositoryProvider)
          .list(status: _statuses[_tabs.index], q: _search.text.trim());
      if (!mounted) return;
      setState(() {
        _items = items;
        _counts = counts;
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

  Future<void> _open(Loan l) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => LoanDetailScreen(loanId: l.id)));
    if (mounted) _load();
  }

  Future<void> _new() async {
    final created = await Navigator.of(
      context,
    ).push<Loan>(MaterialPageRoute(builder: (_) => const NewLoanScreen()));
    if (!mounted) return;
    if (created != null) {
      _tabs.index = 0;
      await _load();
      if (mounted) _open(created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authControllerProvider).me;
    final canCreate = me?.can('loans.create') ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Préstamos'),
        // Sobre el color de la empresa: activa en blanco con barra gruesa,
        // inactivas atenuadas (como en Reportes).
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          indicatorSize: TabBarIndicatorSize.tab,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w400),
          tabs: [
            Tab(child: _tabLabel('Pendientes', _counts.pending)),
            Tab(child: _tabLabel('Vencidos', _counts.overdue, alert: true)),
            const Tab(text: 'Cerrados'),
          ],
        ),
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: _new,
              icon: const Icon(Icons.outbox_outlined),
              label: const Text('Prestar'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(
                hintText: 'Buscar mecánico, cliente o repuesto',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), _load);
              },
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  /// Texto del tab + contador (rojo si [alert] y hay alguno).
  static Widget _tabLabel(String text, int count, {bool alert = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
        if (count > 0) ...[
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: alert ? Colors.red : Colors.white24,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }
    if (_items.isEmpty) {
      final msg = switch (_tabs.index) {
        1 => 'No hay préstamos vencidos.',
        2 => 'Aún no hay préstamos cerrados.',
        _ => 'No hay repuestos prestados.',
      };
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            const SizedBox(height: 80),
            const Icon(Icons.inbox_outlined, size: 48, color: Colors.black26),
            const SizedBox(height: 8),
            Center(
              child: Text(msg, style: const TextStyle(color: Colors.black54)),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) => _LoanTile(loan: _items[i], onTap: _open),
      ),
    );
  }
}

class _LoanTile extends StatelessWidget {
  final Loan loan;
  final ValueChanged<Loan> onTap;
  const _LoanTile({required this.loan, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = loan;
    final shown = l.closed ? l.items : l.pendingItems;
    final parts = shown
        .map((i) => '${l.closed ? i.quantity : i.pendingQty} × ${i.name}')
        .join(' · ');
    final when = l.closed
        ? 'Cerrado ${_d(l.closedAt)}'
        : (l.daysOut == 0
              ? 'Hoy'
              : 'Hace ${l.daysOut} día${l.daysOut == 1 ? '' : 's'}');

    return ListTile(
      onTap: () => onTap(l),
      tileColor: l.overdue ? const Color(0xFFFFF5F5) : null,
      leading: CircleAvatar(
        backgroundColor: l.overdue ? Colors.red.shade50 : Colors.orange.shade50,
        child: Icon(
          l.borrowerType == 'mechanic' ? Icons.build_outlined : Icons.person,
          color: l.overdue ? Colors.red : Colors.orange.shade800,
        ),
      ),
      title: Text(
        l.borrowerName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(parts, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            l.overdue ? '$when · VENCIDO' : '$when · ${l.code}',
            style: TextStyle(
              fontSize: 12,
              color: l.overdue ? Colors.red : Colors.black54,
              fontWeight: l.overdue ? FontWeight.w700 : null,
            ),
          ),
        ],
      ),
      trailing: l.closed
          ? const Icon(Icons.check_circle, color: Colors.green)
          : Text(
              money(l.pendingValue),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
      isThreeLine: true,
    );
  }

  static String _d(DateTime? d) => d == null
      ? ''
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}
