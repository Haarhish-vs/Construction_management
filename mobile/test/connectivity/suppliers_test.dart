// The app's own supplier and payment client and cache against a running backend and its real database.
// Skipped unless given:  --dart-define=CONNECT_URL=… --dart-define=TEST_EMAIL=… --dart-define=TEST_PASSWORD=…
// It writes records and moves money in test accounts, so it is only for a test admin on a throwaway database that
// has the 16 standard categories and a cash account (see the phone-test setup).
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/data/local/daos/cache_store.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/data/repositories/cached_repository.dart';
import 'package:construction_management/features/catalog/catalog_models.dart';
import 'package:construction_management/features/expenses/expense_models.dart' hide Supplier;
import 'package:construction_management/features/suppliers/supplier_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  const url = String.fromEnvironment('CONNECT_URL');
  const email = String.fromEnvironment('TEST_EMAIL');
  const password = String.fromEnvironment('TEST_PASSWORD');
  final skip = url.isEmpty || password.isEmpty ? 'no test backend and admin given' : false;

  test('suppliers are added, billed, paid in part, cancelled and saved', () async {
    final tokens = MemoryTokens();
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig.parse(environment: 'development', apiBaseUrl: url, releaseBuild: false),
        ),
        tokenStorageProvider.overrideWithValue(tokens),
        networkSourceProvider.overrideWithValue(FakeNetwork()),
        serverPingOverride,
      ],
    );
    addTearDown(container.dispose);
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = CacheStore(database, serverUrl: url);
    tokens.token = (await container.read(authApiProvider).login(email, password)).token;
    final api = container.read(suppliersApiProvider);
    final expenses = container.read(expensesApiProvider);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final today = isoDate(DateTime.now());

    final supplier = Supplier.fromJson(
      await api.create({'name': 'Conn Supplier $stamp', 'phone': '98400${stamp % 100000}', 'role': 'supplier'}),
    );
    expect(supplier.outstanding, '0.00');
    expect(supplier.roles, ['supplier']);
    expect(supplier.isActive, isTrue);
    await expectLater(
      api.create({'name': 'conn supplier $stamp'}),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );

    final options = ExpenseOptions.fromJson(await expenses.options());
    final cash = options.accounts.firstWhere((a) => a.type == 'cash');
    final categories = CategoryList.fromJson(
      await container.read(catalogApiProvider).categories((search: '', status: 'active'), 1, limit: 100),
    );
    final cement = categories.items.firstWhere((c) => c.name == 'Cement');
    Future<ExpenseDetail> bill(String text, String rate) async => ExpenseDetail.fromJson(
      await expenses.create({
        'plotId': null,
        'expenseDate': today,
        'description': '$text $stamp',
        'partyId': supplier.id,
        'paymentTerms': 'pay_later',
        'items': [
          {'categoryId': cement.id, 'quantity': '1', 'rate': rate},
        ],
        'action': 'post',
      }, 'conn-$stamp-$text'),
    );
    final first = await bill('first', '1000.00');
    final second = await bill('second', '500.00');

    var detail = Supplier.fromJson(await api.supplier(supplier.id));
    expect((detail.billed, detail.paid, detail.outstanding, detail.billCount), ('1500.00', '0.00', '1500.00', 2));

    final key = 'conn-$stamp-pay';
    final body = {
      'supplierId': supplier.id,
      'accountId': cash.id,
      'amount': '1200.00',
      'allocations': [
        {'expenseId': first.row.id, 'amount': '1000.00'},
        {'expenseId': second.row.id, 'amount': '200.00'},
      ],
    };
    final payment = PaymentDetail.fromJson(await api.pay(body, key));
    expect((payment.status, payment.amount, payment.allocations.length), ('posted', '1200.00', 2));
    expect(PaymentDetail.fromJson(await api.pay(body, key)).id, payment.id, reason: 'the same key makes one payment');
    await expectLater(
      api.pay({...body, 'amount': '1201.00'}, key),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );
    await expectLater(
      api.pay({'supplierId': supplier.id, 'accountId': cash.id, 'amount': '301.00'}, 'conn-$stamp-over'),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 422)),
      reason: 'more than the 300 still owed',
    );

    detail = Supplier.fromJson(await api.supplier(supplier.id));
    expect((detail.paid, detail.outstanding), ('1200.00', '300.00'));
    final open = BillList.fromJson(await api.bills(supplier.id, 'open', 1));
    expect(open.items.map((b) => (b.id, b.balance)), [(second.row.id, '300.00')]);
    final history = PaymentList.fromJson(await api.supplierPayments(supplier.id, 1));
    expect(history.items.single.id, payment.id);

    final repository = CachedRepository.summary(store, 'payments.detail.${payment.id}', () => api.payment(payment.id));
    await repository.refresh();
    final cancelled = PaymentDetail.fromJson(await api.cancelPayment(payment.id, 'conn-$stamp-cancel'));
    expect(cancelled.status, 'reversed');
    expect(
      PaymentDetail.fromJson((await repository.cached())!.data).status,
      'posted',
      reason: 'the saved copy is the last fetched',
    );
    await repository.refresh();
    expect(PaymentDetail.fromJson((await repository.cached())!.data).status, 'reversed');

    detail = Supplier.fromJson(await api.supplier(supplier.id));
    expect((detail.paid, detail.outstanding), ('0.00', '1500.00'));
    expect(
      PaymentList.fromJson(await api.payments(allPayments, 1)).items.where((p) => p.id == payment.id),
      isEmpty,
      reason: 'cancelled is not in the default history',
    );
  }, skip: skip);
}
