import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/expenses_api.dart';
import 'package:construction_management/features/expenses/expense_models.dart';

Map<String, Object?> expenseJson(
  String id,
  String description, {
  String? plotId = 'a',
  String? plotName = 'Plot 7',
  String status = 'posted',
  String terms = 'paid_now',
  String total = '4000.00',
  String amount = '4000.00',
  String paid = '4000.00',
  String? partyName,
  String date = '2026-12-18',
}) => {
  'id': id,
  'number': 'EXP-00000${id.replaceAll(RegExp('[^0-9]'), '')}',
  'date': date,
  'plotId': plotId,
  'plotName': plotName,
  'partyId': partyName == null ? null : 's1',
  'partyName': partyName,
  'description': description,
  'status': status,
  'paymentTerms': terms,
  'total': total,
  'amount': amount,
  'paid': paid,
  'isLabour': false,
};

Map<String, Object?> detailJson(Map<String, Object?> row) => {
  ...row,
  'invoiceNumber': null,
  'invoiceDate': null,
  'notes': null,
  'createdAt': '2026-12-18T05:00:00.000Z',
  'postedAt': null,
  'balance': '0.00',
  'paymentStatus': row['status'] == 'posted' ? 'paid' : null,
  'items': [
    {
      'id': 'i1',
      'categoryId': 'c1',
      'categoryName': 'Cement',
      'categoryType': 'material',
      'materialId': 'm1',
      'materialName': 'OPC cement',
      'description': 'OPC cement',
      'quantity': '10.000',
      'unit': 'bags',
      'rate': '400.00',
      'lineTotal': '4000.00',
    },
  ],
  'payments': row['status'] == 'draft'
      ? []
      : [
          {
            'id': 'pay1',
            'number': 'PAY-000001',
            'date': '2026-12-18',
            'status': 'posted',
            'method': 'cash',
            'accountId': 'acc1',
            'accountName': 'Cash in hand',
            'amount': '4000.00',
          },
        ],
};

class FakeExpensesApi implements ExpensesApi {
  var expenses = <Map<String, Object?>>[
    expenseJson('1', 'Cement for slab'),
    expenseJson('2', 'Office tools', plotId: null, plotName: null, total: '250.00', amount: '250.00', paid: '250.00'),
    expenseJson('3', 'Sand load', terms: 'pay_later', paid: '0.00', partyName: 'Cauvery Traders', date: '2026-12-10'),
  ];
  var draft = expenseJson('4', 'Draft bricks', status: 'draft', paid: '0.00', total: '1000.00', amount: '1000.00');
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
  Future<Object?> list(ExpenseQuery query, int page) {
    final term = query.search.toLowerCase();
    final found = [...expenses, draft]
        .where((e) => query.status == 'all' || e['status'] == query.status)
        .where((e) => (e['description']! as String).toLowerCase().contains(term))
        .where(
          (e) => switch (query.plotId) {
            null => true,
            generalPlot => e['plotId'] == null,
            final id => e['plotId'] == id,
          },
        )
        .toList();
    var sum = BigInt.zero;
    for (final e in found.where((e) => e['status'] == 'posted')) {
      sum += paiseOf(e['total']! as String);
    }
    return _answer('list ${query.status} ${query.plotId} ${query.search} ${query.from} ${query.to} $page', {
      'items': found,
      'total': found.length,
      'amount': paiseText(sum),
    });
  }

  @override
  Future<Object?> expense(String id) =>
      _answer('expense $id', detailJson([...expenses, draft].firstWhere((e) => e['id'] == id)));

  @override
  Future<Object?> summary(SummaryScope scope) => _answer('summary ${scope.plotId} ${scope.from} ${scope.to}', {
    'scope': {'plotId': scope.plotId, 'from': scope.from, 'to': scope.to},
    'asOf': '2026-12-18',
    'totals': {'all': '8250.00', 'today': '4250.00', 'thisMonth': '8250.00', 'range': '8250.00', 'count': 3},
    'byCategory': [
      {'id': 'c1', 'name': 'Cement', 'type': 'material', 'amount': '8000.00', 'count': 2},
      {'id': 'c2', 'name': 'Labour', 'type': 'labour', 'amount': '250.00', 'count': 1},
      {'id': 'c3', 'name': 'Tiles', 'type': 'material', 'amount': '0.00', 'count': 0},
    ],
    'byMaterial': [
      {
        'id': 'm1',
        'name': 'OPC cement',
        'categoryName': 'Cement',
        'amount': '4000.00',
        'quantities': [
          {'unit': 'bags', 'quantity': '10.000'},
        ],
      },
    ],
    'byPlot': scope.plotId == null
        ? [
            {'plotId': 'a', 'name': 'Plot 7', 'amount': '8000.00', 'count': 2},
            {'plotId': null, 'name': 'General company expenses', 'amount': '250.00', 'count': 1},
          ]
        : null,
  });

  /// The active accounts a bill can be paid from.
  var accountRows = <Map<String, Object?>>[
    {'id': 'acc1', 'name': 'Cash in hand', 'type': 'cash', 'balance': '9000.00'},
    {'id': 'acc2', 'name': 'Business bank', 'type': 'bank', 'balance': '40000.00'},
  ];

  @override
  Future<Object?> options() => _answer('options', {
    'accounts': accountRows,
    'suppliers': [
      {
        'id': 's1',
        'name': 'Cauvery Traders',
        'phone': null,
        'roles': ['supplier'],
      },
    ],
  });

  @override
  Future<Object?> create(Map<String, Object?> body, String key) =>
      _write('create', body, key, detailJson(expenseJson('9', body['description']! as String)));

  @override
  Future<Object?> update(String id, Map<String, Object?> body, String key) =>
      _write('update $id', body, key, detailJson([...expenses, draft].firstWhere((e) => e['id'] == id)));

  @override
  Future<Object?> post(String id, Map<String, Object?> body, String key) =>
      _write('post $id', body, key, detailJson({...draft, 'status': 'posted'}));

  @override
  Future<Object?> cancel(String id, String key) =>
      _write('cancel $id', null, key, detailJson({...expenses.first, 'status': 'reversed'}));

  @override
  Future<void> discard(String id) async {
    await _write('discard $id', null, null, null);
  }
}
