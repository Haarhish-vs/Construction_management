// The app's own expense client and cache against a running backend and its real database.
// Skipped unless given:  --dart-define=CONNECT_URL=… --dart-define=TEST_EMAIL=… --dart-define=TEST_PASSWORD=…
// It writes records and moves money in test accounts, so it is only for a test admin on a throwaway database that
// has the 16 standard categories, a cash account, a supplier and an OPC cement material (see the phone-test setup).
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/data/local/daos/cache_store.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/data/repositories/cached_repository.dart';
import 'package:construction_management/features/catalog/catalog_models.dart';
import 'package:construction_management/features/expenses/expense_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  const url = String.fromEnvironment('CONNECT_URL');
  const email = String.fromEnvironment('TEST_EMAIL');
  const password = String.fromEnvironment('TEST_PASSWORD');
  final skip = url.isEmpty || password.isEmpty ? 'no test backend and admin given' : false;

  test('expenses are written, paid, cancelled, totalled and saved', () async {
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
    final api = container.read(expensesApiProvider);

    final options = ExpenseOptions.fromJson(await api.options());
    final cash = options.accounts.firstWhere((a) => a.type == 'cash');
    final supplier = options.suppliers.first;
    final categories = CategoryList.fromJson(
      await container.read(catalogApiProvider).categories((search: '', status: 'active'), 1, limit: 100),
    );
    expect(categories.total, greaterThanOrEqualTo(16), reason: 'the standard categories are in the database');
    final cement = categories.items.firstWhere((c) => c.name == 'Cement');
    final today = isoDate(DateTime.now());
    final stamp = DateTime.now().millisecondsSinceEpoch;

    Map<String, Object?> body(String text, {String terms = 'paid_now', bool company = true}) => {
      'plotId': null,
      'expenseDate': today,
      'description': '$text $stamp',
      'partyId': terms == 'pay_later' ? supplier.id : null,
      'paymentTerms': terms,
      'accountId': terms == 'paid_now' ? cash.id : null,
      'items': [
        {'categoryId': cement.id, 'quantity': '2.5', 'rate': '100.10', 'unit': 'bags'},
      ],
      'action': 'post',
    };

    final key = 'conn-$stamp-a';
    final paid = ExpenseDetail.fromJson(await api.create(body('Company tools'), key));
    expect((paid.row.total, paid.row.paid, paid.paymentStatus, paid.row.plotId), ('250.25', '250.25', 'paid', null));
    final again = ExpenseDetail.fromJson(await api.create(body('Company tools'), key));
    expect(again.row.id, paid.row.id, reason: 'the same key makes one expense');
    await expectLater(
      api.create(body('Different'), key),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );

    final later = ExpenseDetail.fromJson(await api.create(body('Sand', terms: 'pay_later'), 'conn-$stamp-b'));
    expect((later.paymentStatus, later.balance), ('unpaid', '250.25'));
    await expectLater(
      api.create({...body('Bad', terms: 'pay_later'), 'partyId': null}, 'conn-$stamp-c'),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 422)),
    );

    final summary = ExpenseSummary.fromJson(await api.summary((plotId: generalPlot, from: today, to: today)));
    expect(summary.byCategory.firstWhere((c) => c.name == 'Cement').amount, isNot('0.00'));
    expect(summary.byPlot, isNull);

    final list = ExpenseList.fromJson(
      await api.list((
        search: '$stamp',
        status: 'posted',
        plotId: null,
        categoryId: null,
        materialId: null,
        from: null,
        to: null,
      ), 1),
    );
    expect(list.items.map((e) => e.id), containsAll([paid.row.id, later.row.id]));
    expect(list.amount, '500.50');

    final repository = CachedRepository.summary(
      store,
      'expenses.detail.${paid.row.id}',
      () => api.expense(paid.row.id),
    );
    await repository.refresh();
    final cancelled = ExpenseDetail.fromJson(await api.cancel(paid.row.id, 'conn-$stamp-d'));
    expect((cancelled.row.status, cancelled.payments.single.status), ('reversed', 'reversed'));
    final saved = ExpenseDetail.fromJson((await repository.cached())!.data);
    expect(saved.row.status, 'posted', reason: 'the saved copy is what was last fetched until it is refreshed');
    await repository.refresh();
    expect(ExpenseDetail.fromJson((await repository.cached())!.data).row.status, 'reversed');
  }, skip: skip);
}
