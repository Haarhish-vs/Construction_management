import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/accounts_api.dart';

Map<String, Object?> accountJson(
  String id,
  String name, {
  String type = 'cash',
  String balance = '5000.00',
  String opening = '5000.00',
  bool isActive = true,
  bool hasEntries = true,
  String? institution,
  String? reference,
}) => {
  'id': id,
  'name': name,
  'type': type,
  'institutionName': institution,
  'accountReference': reference,
  'notes': null,
  'isActive': isActive,
  'openingBalance': opening,
  'openingDate': '2026-12-01',
  'balance': balance,
  'hasEntries': hasEntries,
};

int _cents(String money) => (double.parse(money) * 100).round();
String _money(int cents) => (cents / 100).toStringAsFixed(2);

/// The accounts endpoints with accounts held in memory. Balances move the way the ledger would move them.
class FakeAccountsApi implements AccountsApi {
  var rows = <Map<String, Object?>>[
    accountJson('acc1', 'Cash in hand', balance: '4200.00', opening: '10000.00'),
    accountJson(
      'acc2',
      'Business bank',
      type: 'bank',
      balance: '44800.00',
      opening: '50000.00',
      institution: 'State Bank',
      reference: 'XX1234',
    ),
    accountJson('acc3', 'Old UPI', type: 'upi', balance: '0.00', opening: '0.00', isActive: false, hasEntries: false),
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

  Future<void> _write(String call, Map<String, Object?>? body, [String? key]) async {
    sent = body;
    calls.add(call);
    if (key != null) keys.add(key);
    if (refusal case final error?) throw error;
  }

  Map<String, Object?> _row(String id) => rows.firstWhere(
    (r) => r['id'] == id,
    orElse: () =>
        throw const ApiException(ApiFailure.server, 'The account was not found', code: 'NOT_FOUND', status: 404),
  );

  void _move(String id, int cents) {
    final row = _row(id);
    row['balance'] = _money(_cents(row['balance']! as String) + cents);
    row['hasEntries'] = true;
  }

  @override
  Future<Object?> list(String status) {
    final found = [
      for (final r in rows)
        if (status == 'all' || r['isActive'] == (status == 'active')) r,
    ];
    final total = rows.fold<int>(0, (sum, r) => sum + _cents(r['balance']! as String));
    final active = rows
        .where((r) => r['isActive'] == true)
        .fold<int>(0, (sum, r) => sum + _cents(r['balance']! as String));
    return _answer('list $status', {'items': found, 'balance': _money(total), 'activeBalance': _money(active)});
  }

  @override
  Future<Object?> detail(String id) => _answer('detail $id', _row(id));

  @override
  Future<Object?> create(Map<String, Object?> body) async {
    await _write('create', body);
    final row = accountJson(
      'acc9',
      body['name']! as String,
      type: body['type']! as String,
      balance: _money(_cents((body['openingBalance'] ?? '0') as String)),
      opening: _money(_cents((body['openingBalance'] ?? '0') as String)),
      hasEntries: false,
    );
    rows.add(row);
    return row;
  }

  @override
  Future<Object?> update(String id, Map<String, Object?> body) async {
    await _write('update $id', body);
    final row = _row(id);
    row.addAll({
      if (body['name'] != null) 'name': body['name'],
      if (body['isActive'] != null) 'isActive': body['isActive'],
    });
    return row;
  }

  @override
  Future<void> moneyIn(Map<String, Object?> body, String key) async {
    await _write('moneyIn', body, key);
    _move(body['accountId']! as String, _cents(body['amount']! as String));
  }

  @override
  Future<void> transfer(Map<String, Object?> body, String key) async {
    await _write('transfer', body, key);
    final cents = _cents(body['amount']! as String);
    _move(body['fromAccountId']! as String, -cents);
    _move(body['toAccountId']! as String, cents);
  }

  @override
  Future<void> adjust(Map<String, Object?> body, String key) async {
    await _write('adjust', body, key);
    final cents = _cents(body['amount']! as String);
    _move(body['accountId']! as String, body['direction'] == 'increase' ? cents : -cents);
  }

  @override
  Future<void> cancel(String transactionId, String key) => _write('cancel $transactionId', null, key);
}
