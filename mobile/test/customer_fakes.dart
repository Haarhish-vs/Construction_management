import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/customers_api.dart';
import 'package:construction_management/features/customers/customer_models.dart';

Map<String, Object?> customerJson(String id, String name, {bool isActive = true}) => {
  'id': id,
  'name': name,
  'phone': '984000000$id',
  'alternatePhone': null,
  'email': null,
  'address': 'Trichy',
  'notes': null,
  'isActive': isActive,
  'plots': [
    if (id == '1') {'name': 'Plot 7', 'location': 'Anna Nagar'},
  ],
};

class FakeCustomersApi implements CustomersApi {
  var customers = <Map<String, Object?>>[customerJson('1', 'Kumar'), customerJson('2', 'Lakshmi')];
  ApiException? failure;
  ApiException? refusal;
  final calls = <String>[];
  Map<String, Object?>? sent;

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (failure case final error?) throw error;
    return value;
  }

  Future<Object?> _write(String call, String id) async {
    calls.add(call);
    if (refusal case final error?) throw error;
    return detail(id);
  }

  Map<String, Object?> detail(String id) => {
    ...customers.firstWhere((c) => c['id'] == id),
    'plots': [
      if (id == '1') {'id': 'a', 'name': 'Plot 7', 'location': 'Anna Nagar', 'status': 'active', 'spent': '86000.00'},
    ],
  };

  @override
  Future<Object?> list(CustomerQuery query, int page) {
    final found = customers
        .where((c) => query.status == 'all' || c['isActive'] == (query.status == 'active'))
        .where((c) => (c['name']! as String).toLowerCase().contains(query.search.toLowerCase()))
        .toList();
    final first = (page - 1) * CustomersApi.pageSize;
    return _answer('list ${query.status} ${query.search} $page', {
      'items': found.skip(first).take(CustomersApi.pageSize).toList(),
      'total': found.length,
    });
  }

  @override
  Future<Object?> customer(String id) => _answer('customer $id', detail(id));

  @override
  Future<Object?> create(Map<String, Object?> body) {
    sent = body;
    if (refusal == null) customers.add(customerJson('3', body['name']! as String));
    return _write('create', '3');
  }

  @override
  Future<Object?> update(String id, Map<String, Object?> body) {
    sent = body;
    if (refusal == null) customers.firstWhere((c) => c['id'] == id).addAll(body);
    return _write('update $id', id);
  }

  @override
  Future<Object?> linkPlot(String id, String plotId) => _write('link $id $plotId', id);

  @override
  Future<Object?> unlinkPlot(String id, String plotId, String newCustomerId) =>
      _write('unlink $id $plotId $newCustomerId', id);
}
