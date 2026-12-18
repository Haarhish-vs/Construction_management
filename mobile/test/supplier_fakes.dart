import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/suppliers_api.dart';
import 'package:construction_management/features/suppliers/supplier_models.dart';

Map<String, Object?> supplierJson(
  String id,
  String name, {
  String? phone = '9840033331',
  String outstanding = '6500.00',
  String billed = '9500.00',
  bool isActive = true,
  String role = 'supplier',
}) => {
  'id': id,
  'code': 'SUP-0000000$id',
  'name': name,
  'phone': phone,
  'alternatePhone': null,
  'email': null,
  'address': 'Salem',
  'notes': null,
  'isActive': isActive,
  'roles': [role],
  'billed': billed,
  'paid': '0.00',
  'outstanding': outstanding,
  'billCount': 3,
};

Map<String, Object?> billJson(String id, String number, String date, String total, String balance) => {
  'id': id,
  'number': number,
  'date': date,
  'description': 'Cement $number',
  'invoiceNumber': null,
  'paymentTerms': 'pay_later',
  'plotName': 'Plot 7',
  'total': total,
  'paid': '0.00',
  'balance': balance,
  'paymentStatus': balance == total ? 'unpaid' : (balance == '0.00' ? 'paid' : 'part_paid'),
};

Map<String, Object?> paymentRowJson(String id, {String status = 'posted', String amount = '2500.00'}) => {
  'id': id,
  'number': 'PAY-00000$id',
  'date': '2026-12-18',
  'status': status,
  'method': 'cash',
  'amount': amount,
  'accountName': 'Cash in hand',
  'billCount': 1,
  'supplierId': '1',
  'supplierName': 'Cauvery Traders',
  'referenceNumber': 'UTR1',
};

Map<String, Object?> paymentDetailJson(Map<String, Object?> row) => {
  ...row,
  'notes': null,
  'transactionNumber': 'TXN-000009',
  'accountType': 'cash',
  'allocations': [
    {
      'expenseId': 'b1',
      'number': 'EXP-000010',
      'date': '2026-12-08',
      'description': 'Cement EXP-000010',
      'paymentTerms': 'pay_later',
      'plotName': 'Plot 7',
      'total': '4000.00',
      'allocated': row['amount'],
    },
  ],
};

class FakeSuppliersApi implements SuppliersApi {
  var suppliers = <Map<String, Object?>>[
    supplierJson('1', 'Cauvery Traders'),
    supplierJson('2', 'Other Metals', phone: '9840033332', outstanding: '0.00', role: 'contractor'),
  ];
  var billRows = <Map<String, Object?>>[
    billJson('b1', 'EXP-000010', '2026-12-08', '4000.00', '1500.00'),
    billJson('b2', 'EXP-000011', '2026-12-13', '3000.00', '3000.00'),
    billJson('b3', 'EXP-000012', '2026-12-18', '2000.00', '2000.00'),
  ];
  var paymentRows = <Map<String, Object?>>[
    paymentRowJson('1'),
    paymentRowJson('2', status: 'reversed', amount: '800.00'),
  ];
  ApiException? failure;
  ApiException? refusal;
  final calls = <String>[];
  final keys = <String>[];
  Map<String, Object?>? sent;

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (failure case final error?) throw error;
    return value;
  }

  Future<Object?> _write(String call, Map<String, Object?>? body, String? key, Object? value) async {
    sent = body;
    calls.add(call);
    if (key != null) keys.add(key);
    if (refusal case final error?) throw error;
    return value;
  }

  @override
  Future<Object?> list(SupplierQuery query, int page) {
    final term = query.search.toLowerCase();
    final found = suppliers
        .where((s) => query.status == 'all' || (s['isActive'] == (query.status == 'active')))
        .where((s) => (s['name']! as String).toLowerCase().contains(term))
        .where((s) => !query.owing || s['outstanding'] != '0.00')
        .toList();
    return _answer('list ${query.status} ${query.owing} ${query.search} $page', {
      'items': found,
      'total': found.length,
      'due': '6500.00',
      'owing': 1,
    });
  }

  @override
  Future<Object?> supplier(String id) => _answer('supplier $id', suppliers.firstWhere((s) => s['id'] == id));

  @override
  Future<Object?> create(Map<String, Object?> body) =>
      _write('create', body, null, supplierJson('9', body['name']! as String, phone: null, outstanding: '0.00'));

  @override
  Future<Object?> update(String id, Map<String, Object?> body) =>
      _write('update $id', body, null, suppliers.firstWhere((s) => s['id'] == id));

  @override
  Future<Object?> bills(String id, String state, int page, {int limit = SuppliersApi.pageSize}) {
    final open = billRows.where((b) => b['balance'] != '0.00').toList();
    final shown = switch (state) {
      'open' => open,
      'paid' => billRows.where((b) => b['balance'] == '0.00').toList(),
      _ => billRows,
    };
    return _answer('bills $id $state $page $limit', {'items': shown, 'total': shown.length, 'outstanding': '6500.00'});
  }

  @override
  Future<Object?> supplierPayments(String id, int page) =>
      _answer('supplierPayments $id $page', {'items': paymentRows, 'total': paymentRows.length, 'amount': '2500.00'});

  @override
  Future<Object?> payments(PaymentQuery query, int page) {
    final term = query.search.toLowerCase();
    final found = paymentRows
        .where((p) => query.status == 'all' || p['status'] == query.status)
        .where((p) => '${p['number']} ${p['supplierName']} ${p['referenceNumber']}'.toLowerCase().contains(term))
        .toList();
    return _answer('payments ${query.status} ${query.supplierId} ${query.search} ${query.from} ${query.to} $page', {
      'items': found,
      'total': found.length,
      'amount': '2500.00',
    });
  }

  @override
  Future<Object?> payment(String id) => _answer(
    'payment $id',
    paymentDetailJson(paymentRows.firstWhere((p) => p['id'] == id, orElse: () => paymentRowJson(id))),
  );

  @override
  Future<Object?> pay(Map<String, Object?> body, String key) =>
      _write('pay', body, key, paymentDetailJson(paymentRowJson('9', amount: body['amount']! as String)));

  @override
  Future<Object?> cancelPayment(String id, String key) => _write(
    'cancelPayment $id',
    null,
    key,
    paymentDetailJson({...paymentRows.firstWhere((p) => p['id'] == id), 'status': 'reversed'}),
  );
}
