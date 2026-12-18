import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/api_client.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/core/storage/token_storage.dart';
import 'package:construction_management/data/remote/api/auth_api.dart';
import 'package:construction_management/data/remote/api/dashboard_api.dart';
import 'package:construction_management/features/dashboard/dashboard_models.dart';
import 'package:dio/dio.dart';

class FakeNetwork implements NetworkSource {
  FakeNetwork([this.available = true]);

  bool available;
  final _changes = StreamController<bool>.broadcast();

  void set(bool value) {
    available = value;
    _changes.add(value);
  }

  @override
  Future<bool> hasNetwork() async => available;

  @override
  Stream<bool> get changes => _changes.stream;
}

class MemoryTokens implements TokenStorage {
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async => token = value;

  @override
  Future<void> clear() async => token = null;
}

/// Answers requests without a network, and records what was sent.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.reply);

  final ResponseBody Function(RequestOptions request) reply;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async {
    requests.add(options);
    return reply(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

final testConfig = AppConfig.parse(
  environment: 'development',
  apiBaseUrl: AppConfig.emulatorApiUrl,
  releaseBuild: false,
);

(ApiClient, FakeAdapter, MemoryTokens) fakeClient(
  ResponseBody Function(RequestOptions) reply, {
  Future<bool> Function()? canWrite,
}) {
  final tokens = MemoryTokens();
  final adapter = FakeAdapter(reply);
  final dio = createDio(testConfig, tokens, canWrite: canWrite ?? () async => true)..httpClientAdapter = adapter;
  return (ApiClient(dio), adapter, tokens);
}

/// A token that expires [left] from now. Only its expiry matters to the app.
String testToken([Duration left = const Duration(hours: 1)]) {
  final expires = DateTime.now().add(left).millisecondsSinceEpoch ~/ 1000;
  return 'h.${base64Url.encode(utf8.encode(jsonEncode({'exp': expires}))).replaceAll('=', '')}.s';
}

const testAdmin = Admin(id: 'admin-1', email: 'admin@example.test');

/// Stands in for the auth endpoints in screen tests.
class FakeAuthApi implements AuthApi {
  ApiException? loginFailure;
  ApiException? meFailure;
  Future<void>? loginDelay;
  final calls = <String>[];

  @override
  Future<({String token, Admin admin})> login(String email, String password) async {
    calls.add('login $email');
    await loginDelay;
    if (loginFailure case final error?) throw error;
    return (token: testToken(), admin: testAdmin);
  }

  @override
  Future<Admin> me() async {
    calls.add('me');
    if (meFailure case final error?) throw error;
    return testAdmin;
  }

  @override
  Future<void> logout() async => calls.add('logout');
}

/// Replies shaped like the dashboard endpoints'. The figures are only what the screen tests look for.
Map<String, dynamic> overviewJson({String total = '240000.00', String today = '2026-12-18', bool empty = false}) {
  String money(String value) => empty ? '0.00' : value;
  int count(int value) => empty ? 0 : value;
  return {
    'today': today,
    'period': {'key': 'all', 'from': null, 'to': null},
    'expenses': {
      'total': money(total),
      'today': money('8000.00'),
      'thisMonth': money('75000.00'),
      'byCategory': empty
          ? <Object>[]
          : [
              {'id': 'c1', 'name': 'Cement', 'type': 'material', 'amount': '150000.00'},
            ],
    },
    'money': {
      'received': money('300000.00'),
      'paidOut': money('123000.00'),
      'balance': money('177000.00'),
      'balanceByType': empty
          ? <Object>[]
          : [
              {'type': 'cash', 'amount': '12000.50'},
            ],
    },
    'plots': {'total': count(14), 'active': count(12), 'onHold': count(1), 'completed': count(1), 'cancelled': 0},
    'projects': {
      'total': count(3),
      'notStarted': 0,
      'inProgress': count(3),
      'onHold': 0,
      'completed': 0,
      'cancelled': 0,
    },
    'progress': {
      'stages': count(4),
      'pending': count(1),
      'inProgress': count(2),
      'onHold': 0,
      'completed': count(1),
      'averagePercent': empty ? null : 45,
    },
    'suppliers': {'outstanding': money('45000.00'), 'count': count(2)},
    'wages': {'unpaid': money('7000.00'), 'workers': count(1)},
    'labour': {
      'total': money('62000.00'),
      'wages': money('50000.00'),
      'contractorBills': money('12000.00'),
      'daysWorked': empty ? '0.0' : '41.5',
      'activeWorkers': count(6),
      'presentToday': count(4),
    },
  };
}

Map<String, dynamic> transactionJson(int n) => {
  'kind': 'expense',
  'id': 't$n',
  'date': '2026-12-18',
  'amount': '${n * 100}.00',
  'title': 'Bill $n',
  'plot': 'Plot 7',
  'party': null,
  'account': 'Cash in hand',
  'status': n.isEven ? 'paid' : 'unpaid',
};

const upcomingJson = {
  'kind': 'payment',
  'id': 'u1',
  'date': '2026-12-17',
  'title': 'Sri Murugan Traders',
  'detail': 'Cement bill',
  'amount': '18000.00',
  'status': 'pending',
  'overdue': true,
};

/// Stands in for the dashboard endpoints in screen tests.
class FakeDashboardApi implements DashboardApi {
  bool empty = false;
  int transactionCount = 3;
  ApiException? failure;
  final calls = <String>[];

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (failure case final error?) throw error;
    return value;
  }

  @override
  Future<Object?> overview(Period period) => _answer(
    'overview ${period.cacheKey}',
    overviewJson(empty: empty, total: period.key == 'today' ? '8000.00' : '240000.00'),
  );

  @override
  Future<Object?> transactions(Period period, int page) {
    final total = empty ? 0 : transactionCount;
    final first = (page - 1) * DashboardApi.pageSize;
    return _answer('transactions ${period.cacheKey} $page', {
      'items': [for (var n = first; n < total && n < first + DashboardApi.pageSize; n++) transactionJson(n + 1)],
      'total': total,
    });
  }

  @override
  Future<Object?> upcoming(int page) => _answer('upcoming $page', {
    'items': empty ? <Object>[] : [upcomingJson],
    'total': empty ? 0 : 1,
  });
}
