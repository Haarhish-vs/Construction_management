// The app's own category and material client and cache against a running backend and its real database.
// Skipped unless given:  --dart-define=CONNECT_URL=… --dart-define=TEST_EMAIL=… --dart-define=TEST_PASSWORD=…
// It writes records, so it is only for a test admin on a throwaway database.
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/data/local/daos/cache_store.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/data/repositories/cached_repository.dart';
import 'package:construction_management/features/catalog/catalog_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  const url = String.fromEnvironment('CONNECT_URL');
  const email = String.fromEnvironment('TEST_EMAIL');
  const password = String.fromEnvironment('TEST_PASSWORD');
  final skip = url.isEmpty || password.isEmpty ? 'no test backend and admin given' : false;

  test('categories and materials are written, switched off and saved', () async {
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
    final api = container.read(catalogApiProvider);

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final category = Category.fromJson(await api.createCategory({'name': 'Conn $stamp', 'type': 'material'}));
    await expectLater(
      api.createCategory({'name': 'conn $stamp', 'type': 'other'}),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );
    final material = Material.fromJson(
      await api.createMaterial({'name': 'Sand $stamp', 'categoryId': category.id, 'unit': 'units'}),
    );
    expect((material.categoryName, material.unit, material.isActive), ('Conn $stamp', 'units', true));
    await expectLater(
      api.createMaterial({'name': 'Bad', 'categoryId': '00000000-0000-4000-8000-000000000000'}),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 400)),
    );
    await api.updateMaterial(material.id, {'isActive': false});
    await api.updateCategory(category.id, {'name': 'Conn B $stamp'});

    final repository = CachedRepository.summary(
      store,
      'catalog.material.${material.id}',
      () => api.material(material.id),
    );
    await repository.refresh();
    final saved = Material.fromJson((await repository.cached())!.data);
    expect((saved.isActive, saved.categoryName), (false, 'Conn B $stamp'));

    final list = MaterialList.fromJson(
      await api.materials((search: '$stamp', status: 'inactive', categoryId: category.id), 1),
    );
    expect(list.items.single.id, material.id);
    expect(CategoryList.fromJson(await api.categories((search: '$stamp', status: 'all'), 1)).total, 1);
    expect(await api.units(), containsAll(['units', 'bags']));
  }, skip: skip);
}
