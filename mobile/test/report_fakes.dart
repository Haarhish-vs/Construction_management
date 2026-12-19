import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/reports_api.dart';

Map<String, Object?> accountRow(
  String id,
  String name,
  String type,
  String opening,
  String moneyIn,
  String moneyOut,
  String closing, {
  String transferIn = '0.00',
  String transferOut = '0.00',
}) => {
  'id': id,
  'name': name,
  'type': type,
  'isActive': true,
  'opening': opening,
  'moneyIn': moneyIn,
  'moneyOut': moneyOut,
  'transferIn': transferIn,
  'transferOut': transferOut,
  'adjustments': '0.00',
  'closing': closing,
  'balanceAtEnd': closing,
  'balance': closing,
};

/// The report endpoints with fixed, hand-checked figures.
class FakeReportsApi implements ReportsApi {
  ApiException? failure;
  bool reconciled = true;

  /// Makes the last statement entry a posted money-in, which can be cancelled.
  bool cancellable = false;
  final calls = <String>[];

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (failure case final error?) throw error;
    return value;
  }

  @override
  Future<Object?> series(String by, String? plotId, String? from, String? to) =>
      _answer('series $by $plotId $from $to', {
        'scope': {'by': by, 'plotId': plotId, 'from': from, 'to': to},
        'total': '5500.00',
        'count': 2,
        'items': by == 'day'
            ? [
                {'period': '2026-12-16', 'amount': '1500.00', 'count': 1},
                {'period': '2026-12-18', 'amount': '4000.00', 'count': 1},
              ]
            : [
                {'period': '2026-12', 'amount': '5500.00', 'count': 2},
              ],
      });

  @override
  Future<Object?> reconciliation(String? from, String? to) => _answer('reconciliation $from $to', {
    'scope': {'from': from, 'to': to},
    'expenses': {
      'overall': '8250.00',
      'count': 3,
      'plots': '8000.00',
      'general': '250.00',
      'difference': reconciled ? '0.00' : '1.00',
      'byPlot': <Object?>[],
    },
    'labour': {'days': 1, 'dayTotals': '600.00', 'workerWages': '600.00', 'difference': '0.00'},
    'suppliers': {'billed': '9500.00', 'paid': '3000.00', 'outstanding': '6500.00', 'suppliersToPay': 1},
    'wages': {'wages': '600.00', 'paid': '0.00', 'unpaid': '600.00'},
    'accounts': {'total': '49000.00', 'fromLedger': '49000.00', 'difference': '0.00'},
    'reconciled': reconciled,
  });

  @override
  Future<Object?> accounts(String? from, String? to) => _answer('accounts $from $to', {
    'scope': {'from': from ?? '2026-12-01', 'to': to ?? '2026-12-18'},
    'totals': {
      'opening': '60000.00',
      'moneyIn': '3000.00',
      'moneyOut': '14000.00',
      'adjustments': '0.00',
      'closing': '49000.00',
      'balance': '49000.00',
    },
    'items': [
      accountRow('acc1', 'Cash in hand', 'cash', '10000.00', '0.00', '6000.00', '4200.00', transferOut: '1000.00'),
      accountRow('acc2', 'Business bank', 'bank', '50000.00', '4000.00', '8000.00', '44800.00', transferIn: '1000.00'),
    ],
  });

  @override
  Future<Object?> statement(String id, String? from, String? to, int page) => _answer('statement $id $from $to $page', {
    'account': {'id': id, 'name': 'Cash in hand', 'type': 'cash', 'openingBalance': '10000.00'},
    'scope': {'from': from ?? '2026-12-01', 'to': to ?? '2026-12-18'},
    'total': 3,
    'items': [
      {
        'id': 'e1',
        'date': '2026-12-14',
        'direction': 'debit',
        'amount': '700.00',
        'number': 'TXN-000001',
        'kind': 'money_in',
        'description': null,
        'source': 'Own funds',
        'reversal': false,
        'transactionId': 't1',
        'status': 'reversed',
        'balance': '10700.00',
      },
      {
        'id': 'e2',
        'date': '2026-12-15',
        'direction': 'credit',
        'amount': '700.00',
        'number': 'TXN-000001',
        'kind': 'money_in',
        'description': null,
        'source': 'Own funds',
        'reversal': true,
        'transactionId': 't1',
        'status': 'reversed',
        'balance': '10000.00',
      },
      {
        'id': 'e3',
        'date': '2026-12-18',
        'direction': 'credit',
        'amount': '4000.00',
        'number': 'TXN-000002',
        'kind': cancellable ? 'money_in' : 'expense_payment',
        'description': 'Cement',
        'source': null,
        'reversal': false,
        'transactionId': 't2',
        'status': 'posted',
        'balance': '6000.00',
      },
    ],
  });
}
