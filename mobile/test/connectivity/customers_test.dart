// The app's own customer client and cache against a running backend and its real database.
// Skipped unless given:  --dart-define=CONNECT_URL=… --dart-define=TEST_EMAIL=… --dart-define=TEST_PASSWORD=…
// It writes records, so it is only for a test admin on a throwaway database.
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/data/local/daos/cache_store.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/data/repositories/cached_repository.dart';
import 'package:construction_management/features/customers/customer_models.dart';
import 'package:construction_management/features/plots/plot_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  const url = String.fromEnvironment('CONNECT_URL');
  const email = String.fromEnvironment('TEST_EMAIL');
  const password = String.fromEnvironment('TEST_PASSWORD');
  final skip = url.isEmpty || password.isEmpty ? 'no test backend and admin given' : false;

  test('customers are written, linked, unlinked, archived and saved', () async {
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
    final api = container.read(customersApiProvider);

    final stamp = DateTime.now().millisecondsSinceEpoch;
    Map<String, Object?> body(String name) => {
      'name': '$name $stamp',
      'phone': '9840054321',
      'alternatePhone': '',
      'email': '',
      'address': 'Trichy',
      'notes': '',
    };
    final first = CustomerDetail.fromJson(await api.create(body('First'))).id;
    final second = CustomerDetail.fromJson(await api.create(body('Second'))).id;
    await expectLater(api.create(body('First')), throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)));

    final plot = PlotDetail.fromJson(
      await container.read(plotsApiProvider).createPlot({
        'name': 'Owned $stamp',
        'ownerName': 'First $stamp',
        'ownerPhone': '9840054321',
        'status': 'active',
      }),
    ).plot;
    var detail = CustomerDetail.fromJson(await api.customer(first));
    expect(detail.plots.single.id, plot.id);
    detail = CustomerDetail.fromJson(await api.unlinkPlot(first, plot.id, second));
    expect(detail.plots, isEmpty);
    detail = CustomerDetail.fromJson(await api.linkPlot(first, plot.id));
    expect((detail.plots.single.name, detail.plots.single.spent), ('Owned $stamp', '0.00'));
    await api.update(first, {'isActive': false});

    final repository = CachedRepository.summary(store, 'customers.detail.$first', () => api.customer(first));
    await repository.refresh();
    final saved = CustomerDetail.fromJson((await repository.cached())!.data);
    expect((saved.isActive, saved.address, saved.email), (false, 'Trichy', null));

    final list = CustomerList.fromJson(await api.list((search: '$stamp', status: 'all'), 1));
    expect(list.total, 2);
    expect(CustomerList.fromJson(await api.list((search: '$stamp', status: 'active'), 1)).items.single.id, second);
  }, skip: skip);
}
