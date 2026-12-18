import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/labour_api.dart';
import 'package:construction_management/features/labour/labour_models.dart';

Map<String, Object?> workerJson(
  String id,
  String name, {
  String dailyWage = '800.00',
  String plotId = '1',
  String plotName = 'Plot 7',
  bool isActive = true,
  bool hasAttendance = true,
  String unpaid = '1200.00',
  String? skill = 'Mason',
}) => {
  'id': id,
  'code': 'WRK-0000000$id',
  'name': name,
  'phone': '9840011111',
  'address': null,
  'skill': skill,
  'dailyWage': dailyWage,
  'joiningDate': '2026-11-01',
  'isActive': isActive,
  'notes': null,
  'plotId': plotId,
  'plotName': plotName,
  'hasAttendance': hasAttendance,
  'days': 3,
  'wages': '2400.00',
  'paid': '1200.00',
  'unpaid': unpaid,
};

Map<String, Object?> totalsJson({
  int full = 2,
  int half = 1,
  int absent = 1,
  String wages = '2000.00',
  String paid = '800.00',
  String unpaid = '1200.00',
}) => {
  'full': full,
  'half': half,
  'absent': absent,
  'days': full + half * 0.5,
  'workers': full + half + absent,
  'wages': wages,
  'paid': paid,
  'unpaid': unpaid,
};

Map<String, Object?> dayRowJson(
  String id, {
  String status = 'posted',
  String terms = 'pay_later',
  String total = '2000.00',
  String paid = '0.00',
}) => {
  'id': id,
  'number': 'EXP-00002$id',
  'date': '2026-12-18',
  'plotId': '1',
  'plotName': 'Plot 7',
  'status': status,
  'paymentTerms': terms,
  'description': '',
  'category': 'Labour',
  'categoryId': 'c1',
  'total': total,
  'paid': paid,
  'unpaid': status == 'posted' ? (paid == '0.00' ? total : '0.00') : '0.00',
  'full': 2,
  'half': 1,
  'absent': 1,
};

Map<String, Object?> dayDetailJson(Map<String, Object?> row) => {
  ...row,
  'notes': null,
  'lines': [
    {
      'workerId': '1',
      'name': 'Murugan',
      'code': 'WRK-00000001',
      'skill': 'Mason',
      'status': 'full_day',
      'units': 1,
      'rate': '800.00',
      'wage': '800.00',
      'notes': null,
      'paid': '0.00',
      'unpaid': '800.00',
    },
    {
      'workerId': '2',
      'name': 'Selvi',
      'code': 'WRK-00000002',
      'skill': null,
      'status': 'half_day',
      'units': 0.5,
      'rate': '700.00',
      'wage': '350.00',
      'notes': null,
      'paid': '0.00',
      'unpaid': '350.00',
    },
    {
      'workerId': '3',
      'name': 'Kumar',
      'code': 'WRK-00000003',
      'skill': null,
      'status': 'absent',
      'units': 0,
      'rate': '600.00',
      'wage': '0.00',
      'notes': null,
      'paid': '0.00',
      'unpaid': '0.00',
    },
  ],
  'payments': <Object?>[],
};

Map<String, Object?> wagePaymentRowJson(String id, {String status = 'posted', String amount = '800.00'}) => {
  'id': id,
  'number': 'PAY-00000$id',
  'date': '2026-12-18',
  'status': status,
  'method': 'cash',
  'amount': amount,
  'accountName': 'Cash in hand',
  'workerName': 'Murugan',
  'wholeDay': false,
  'referenceNumber': null,
  'notes': null,
  'dayCount': 1,
};

Map<String, Object?> wagePaymentDetailJson(Map<String, Object?> row) => {
  ...row,
  'transactionNumber': 'TXN-000020',
  'allocations': [
    {
      'expenseId': 'd1',
      'number': 'EXP-000021',
      'date': '2026-12-17',
      'plotName': 'Plot 7',
      'total': '2000.00',
      'allocated': row['amount'],
    },
  ],
};

class FakeLabourApi implements LabourApi {
  var workerRows = <Map<String, Object?>>[
    workerJson('1', 'Murugan'),
    workerJson('2', 'Selvi', dailyWage: '700.00', unpaid: '0.00', skill: null),
    workerJson('3', 'Kumar', dailyWage: '0.00', hasAttendance: false, unpaid: '0.00', plotId: '2', plotName: 'Plot 9'),
  ];
  var openDays = <Map<String, Object?>>[
    {
      'expenseId': 'd1',
      'number': 'EXP-000021',
      'date': '2026-12-16',
      'plotName': 'Plot 7',
      'wage': '800.00',
      'paid': '0.00',
      'unpaid': '800.00',
    },
    {
      'expenseId': 'd2',
      'number': 'EXP-000022',
      'date': '2026-12-17',
      'plotName': 'Plot 7',
      'wage': '800.00',
      'paid': '400.00',
      'unpaid': '400.00',
    },
  ];
  var dayRows = <Map<String, Object?>>[dayRowJson('1'), dayRowJson('2', status: 'draft', total: '0.00')];
  var paymentRows = <Map<String, Object?>>[
    wagePaymentRowJson('1'),
    wagePaymentRowJson('2', status: 'reversed', amount: '300.00'),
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
  Future<Object?> summary(LabourScope scope) => _answer('summary ${scope.plotId} ${scope.from} ${scope.to}', {
    'asOf': '2026-12-18',
    'workers': {'total': 3, 'active': 3},
    'today': {...totalsJson(), 'notMarked': 0},
    'thisMonth': totalsJson(wages: '9000.00', paid: '4000.00', unpaid: '5000.00'),
    'all': totalsJson(wages: '12000.00'),
    'range': totalsJson(wages: '12000.00', paid: '5000.00', unpaid: '7000.00'),
    'byPlot': scope.plotId != null
        ? <Object?>[]
        : [
            {'plotId': '1', 'plotName': 'Plot 7', ...totalsJson(wages: '9000.00')},
            {'plotId': '2', 'plotName': 'Plot 9', ...totalsJson(wages: '3000.00')},
          ],
    'byWorker': scope.plotId == null
        ? <Object?>[]
        : [
            {'workerId': '1', 'name': 'Murugan', 'code': 'WRK-00000001', ...totalsJson(wages: '5000.00')},
          ],
  });

  @override
  Future<Object?> wages(WageQuery query, int page) => _answer('wages ${query.by} ${query.plotId} $page', {
    'items': [
      {'period': query.by == 'month' ? '2026-12' : '2026-12-18', 'cumulative': '12000.00', ...totalsJson()},
    ],
    'total': 1,
  });

  @override
  Future<Object?> workers(WorkerQuery query, int page, {int limit = LabourApi.pageSize}) {
    final term = query.search.toLowerCase();
    final found = workerRows
        .where((w) => query.status == 'all' || (w['isActive'] == (query.status == 'active')))
        .where((w) => query.plotId == null || w['plotId'] == query.plotId)
        .where((w) => '${w['name']} ${w['skill'] ?? ''}'.toLowerCase().contains(term))
        .where((w) => !query.owed || w['unpaid'] != '0.00')
        .toList();
    return _answer('workers ${query.status} ${query.plotId} ${query.owed} ${query.search} $page $limit', {
      'items': found,
      'total': found.length,
      'unpaid': '1200.00',
    });
  }

  @override
  Future<Object?> movableWorkers(String search) {
    final found = workerRows.where((w) => w['hasAttendance'] == false).toList();
    return _answer('movable $search', {'items': found, 'total': found.length, 'unpaid': '0.00'});
  }

  @override
  Future<Object?> worker(String id) => _answer('worker $id', workerRows.firstWhere((w) => w['id'] == id));

  @override
  Future<Object?> createWorker(Map<String, Object?> body) => _write(
    'createWorker',
    body,
    null,
    workerJson('9', body['name']! as String, hasAttendance: false, unpaid: '0.00'),
  );

  @override
  Future<Object?> updateWorker(String id, Map<String, Object?> body) =>
      _write('updateWorker $id', body, null, workerRows.firstWhere((w) => w['id'] == id));

  @override
  Future<Object?> attendance(String workerId, String state, int page) => _answer('attendance $workerId $state $page', {
    'items': [
      {
        'id': 'a1',
        'expenseId': 'd1',
        'number': 'EXP-000021',
        'date': '2026-12-16',
        'dayStatus': 'posted',
        'plotName': 'Plot 7',
        'category': 'Labour',
        'status': 'full_day',
        'units': 1,
        'rate': '800.00',
        'wage': '800.00',
        'paid': '0.00',
        'unpaid': '800.00',
      },
    ],
    'total': 1,
    'totals': totalsJson(),
  });

  @override
  Future<Object?> owed(String workerId) => _answer('owed $workerId', {'days': openDays, 'owed': '1200.00'});

  @override
  Future<Object?> days(DayQuery query, int page) {
    final found = dayRows.where((d) => query.status == 'all' || d['status'] == query.status).toList();
    return _answer('days ${query.status} ${query.plotId} $page', {
      'items': found,
      'total': found.length,
      'wages': '2000.00',
      'paid': '0.00',
    });
  }

  @override
  Future<Object?> day(String id) =>
      _answer('day $id', dayDetailJson(dayRows.firstWhere((d) => d['id'] == id, orElse: () => dayRowJson(id))));

  @override
  Future<Object?> createDay(Map<String, Object?> body, String key) => _write(
    'createDay',
    body,
    key,
    dayDetailJson(dayRowJson('9', status: body['action'] == 'post' ? 'posted' : 'draft')),
  );

  @override
  Future<Object?> updateDay(String id, Map<String, Object?> body, String key) =>
      _write('updateDay $id', body, key, dayDetailJson(dayRowJson(id, status: 'draft')));

  @override
  Future<Object?> postDay(String id, Map<String, Object?> body, String key) =>
      _write('postDay $id', body, key, dayDetailJson(dayRowJson(id)));

  @override
  Future<Object?> cancelDay(String id, String key) =>
      _write('cancelDay $id', null, key, dayDetailJson(dayRowJson(id, status: 'reversed')));

  @override
  Future<void> discardDay(String id) async {
    calls.add('discardDay $id');
    if (refusal case final error?) throw error;
  }

  @override
  Future<Object?> payments(WagePaymentQuery query, int page) {
    final found = paymentRows
        .where((p) => query.status == 'all' || p['status'] == query.status)
        .where((p) => query.workerId == null || query.workerId == '1')
        .toList();
    return _answer('payments ${query.status} ${query.workerId} ${query.plotId} $page', {
      'items': found,
      'total': found.length,
      'amount': '800.00',
    });
  }

  @override
  Future<Object?> payment(String id) => _answer(
    'payment $id',
    wagePaymentDetailJson(paymentRows.firstWhere((p) => p['id'] == id, orElse: () => wagePaymentRowJson(id))),
  );

  @override
  Future<Object?> pay(Map<String, Object?> body, String key) => _write(
    'pay',
    body,
    key,
    wagePaymentDetailJson(wagePaymentRowJson('9', amount: (body['amount'] as String?) ?? '2000.00')),
  );

  @override
  Future<Object?> cancelPayment(String id, String key) => _write(
    'cancelPayment $id',
    null,
    key,
    wagePaymentDetailJson({...paymentRows.firstWhere((p) => p['id'] == id), 'status': 'reversed'}),
  );
}
