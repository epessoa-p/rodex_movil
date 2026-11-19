import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/providers.dart';

/// Préstamos de repuestos a mecánicos o clientes (`/loans`). El stock sale al
/// prestar; cada repuesto se cierra como "Devolvió" (vuelve al stock) o
/// "Lo usó" (venta que no vuelve a descontar).
class LoanItem {
  final int id;
  final int productId;
  final String name;
  final String? code;
  final int quantity;
  final int returnedQty;
  final int soldQty;
  final int pendingQty;
  final double unitPrice;

  LoanItem({
    required this.id,
    required this.productId,
    required this.name,
    this.code,
    required this.quantity,
    required this.returnedQty,
    required this.soldQty,
    required this.pendingQty,
    required this.unitPrice,
  });

  factory LoanItem.fromJson(Map<String, dynamic> j) => LoanItem(
    id: j['id'] as int,
    productId: j['product_id'] as int,
    name: (j['name'] as String?) ?? '—',
    code: j['code'] as String?,
    quantity: _int(j['quantity']),
    returnedQty: _int(j['returned_qty']),
    soldQty: _int(j['sold_qty']),
    pendingQty: _int(j['pending_qty']),
    unitPrice: _num(j['unit_price']),
  );
}

class LoanSettlement {
  final String type; // return | sale
  final int quantity;
  final String? product;
  final String? saleCode;
  final DateTime? createdAt;

  LoanSettlement({
    required this.type,
    required this.quantity,
    this.product,
    this.saleCode,
    this.createdAt,
  });

  factory LoanSettlement.fromJson(Map<String, dynamic> j) => LoanSettlement(
    type: j['type'] as String,
    quantity: _int(j['quantity']),
    product: j['product'] as String?,
    saleCode: j['sale_code'] as String?,
    createdAt: DateTime.tryParse((j['created_at'] as String?) ?? '')?.toLocal(),
  );
}

class Loan {
  final int id;
  final String code;
  final String borrowerType; // client | mechanic
  final String borrowerLabel; // Cliente | Mecánico
  final String borrowerName;
  final String? borrowerPhone;
  final int? clientId;
  final String status; // open | partial | closed
  final String statusLabel;
  final bool overdue;
  final DateTime? loanDate;
  final DateTime? dueDate;
  final DateTime? closedAt;
  final int daysOut;
  final int pendingQty;
  final double pendingValue;
  final String? notes;
  final String? warehouse;
  final List<LoanItem> items;
  final List<LoanSettlement> settlements;

  Loan({
    required this.id,
    required this.code,
    required this.borrowerType,
    required this.borrowerLabel,
    required this.borrowerName,
    this.borrowerPhone,
    this.clientId,
    required this.status,
    required this.statusLabel,
    required this.overdue,
    this.loanDate,
    this.dueDate,
    this.closedAt,
    required this.daysOut,
    required this.pendingQty,
    required this.pendingValue,
    this.notes,
    this.warehouse,
    required this.items,
    this.settlements = const [],
  });

  bool get closed => status == 'closed';
  List<LoanItem> get pendingItems =>
      items.where((i) => i.pendingQty > 0).toList();

  factory Loan.fromJson(Map<String, dynamic> j) => Loan(
    id: j['id'] as int,
    code: j['code'] as String,
    borrowerType: (j['borrower_type'] as String?) ?? 'client',
    borrowerLabel: (j['borrower_label'] as String?) ?? 'Cliente',
    borrowerName: (j['borrower_name'] as String?) ?? '—',
    borrowerPhone: j['borrower_phone'] as String?,
    clientId: j['client_id'] as int?,
    status: (j['status'] as String?) ?? 'open',
    statusLabel: (j['status_label'] as String?) ?? '',
    overdue: (j['overdue'] as bool?) ?? false,
    loanDate: DateTime.tryParse((j['loan_date'] as String?) ?? '')?.toLocal(),
    dueDate: DateTime.tryParse((j['due_date'] as String?) ?? ''),
    closedAt: DateTime.tryParse((j['closed_at'] as String?) ?? '')?.toLocal(),
    daysOut: _int(j['days_out']),
    pendingQty: _int(j['pending_qty']),
    pendingValue: _num(j['pending_value']),
    notes: j['notes'] as String?,
    warehouse: j['warehouse'] as String?,
    items: ((j['items'] as List?) ?? [])
        .map((e) => LoanItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    settlements: ((j['settlements'] as List?) ?? [])
        .map((e) => LoanSettlement.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

/// Quién puede llevarse un repuesto: mecánico del taller o cliente.
class Borrower {
  final String type; // client | mechanic
  final int id;
  final String name;
  final String? phone;
  final String? detail;

  Borrower({
    required this.type,
    required this.id,
    required this.name,
    this.phone,
    this.detail,
  });

  bool get isMechanic => type == 'mechanic';

  factory Borrower.fromJson(Map<String, dynamic> j) => Borrower(
    type: j['type'] as String,
    id: j['id'] as int,
    name: (j['name'] as String?) ?? '',
    phone: j['phone'] as String?,
    detail: j['detail'] as String?,
  );
}

class LoanCounts {
  final int pending;
  final int overdue;
  const LoanCounts({this.pending = 0, this.overdue = 0});
}

class LoansRepository {
  final ApiClient _api;
  LoansRepository(this._api);

  /// [status]: pending | overdue | closed.
  Future<(List<Loan>, LoanCounts)> list({
    String status = 'pending',
    String q = '',
  }) async {
    final data =
        await _api.get('/loans', query: {'status': status, 'q': q})
            as Map<String, dynamic>;
    final c = (data['counts'] as Map<String, dynamic>?) ?? const {};
    return (
      ((data['data'] as List?) ?? [])
          .map((e) => Loan.fromJson(e as Map<String, dynamic>))
          .toList(),
      LoanCounts(pending: _int(c['pending']), overdue: _int(c['overdue'])),
    );
  }

  Future<Loan> detail(int id) async => _loan(await _api.get('/loans/$id'));

  Future<List<Borrower>> borrowers(String q) async {
    final data = await _api.get('/loans/borrowers', query: {'q': q});
    return (((data as Map<String, dynamic>)['data'] as List?) ?? [])
        .map((e) => Borrower.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// [items]: product_id → cantidad. Sale del almacén del usuario.
  Future<Loan> create({
    required Borrower borrower,
    required Map<int, int> items,
    DateTime? dueDate,
    String? notes,
  }) async => _loan(
    await _api.post(
      '/loans',
      body: {
        'borrower_type': borrower.type,
        'borrower_id': borrower.id,
        if (dueDate != null) 'due_date': _date(dueDate),
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        'items': [
          for (final e in items.entries)
            {'product_id': e.key, 'quantity': e.value},
        ],
      },
    ),
  );

  /// Devolvió: item_id → cantidad.
  Future<Loan> settleReturn(int loanId, Map<int, int> lines) async => _loan(
    await _api.post(
      '/loans/$loanId/return',
      body: {
        'items': [
          for (final e in lines.entries)
            if (e.value > 0) {'item_id': e.key, 'quantity': e.value},
        ],
      },
    ),
  );

  /// Lo usó: venta con lo indicado. Devuelve el préstamo y el código de venta.
  Future<(Loan, String?)> settleSale(
    int loanId, {
    required Map<int, ({int qty, double price})> lines,
    int? clientId,
    required String saleType,
    String method = 'efectivo',
    DateTime? dueDate,
  }) async {
    final data =
        await _api.post(
              '/loans/$loanId/sell',
              body: {
                'items': [
                  for (final e in lines.entries)
                    if (e.value.qty > 0)
                      {
                        'item_id': e.key,
                        'quantity': e.value.qty,
                        'unit_price': e.value.price,
                      },
                ],
                'client_id': clientId,
                'sale_type': saleType,
                'method': method,
                if (saleType == 'credit' && dueDate != null)
                  'due_date': _date(dueDate),
              },
            )
            as Map<String, dynamic>;
    return (
      _loan(data),
      (data['sale'] as Map<String, dynamic>?)?['code'] as String?,
    );
  }

  Loan _loan(dynamic data) => Loan.fromJson(
    (data as Map<String, dynamic>)['data'] as Map<String, dynamic>,
  );

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

int _int(dynamic v) => v is int ? v : (num.tryParse('${v ?? 0}') ?? 0).toInt();
double _num(dynamic v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? 0}') ?? 0);

final loansRepositoryProvider = Provider<LoansRepository>(
  (ref) => LoansRepository(ref.read(apiClientProvider)),
);
