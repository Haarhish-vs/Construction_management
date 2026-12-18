// The app's own plot client and cache against a running backend and its real database.
// Skipped unless given:  --dart-define=CONNECT_URL=… --dart-define=TEST_EMAIL=… --dart-define=TEST_PASSWORD=…
// It writes records, so it is only for a test admin on a throwaway database.
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/data/local/daos/cache_store.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/data/repositories/cached_repository.dart';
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

  test('a plot, its project and stages are written, read back and saved', () async {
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
    final api = container.read(plotsApiProvider);

    final name = 'Connect ${DateTime.now().millisecondsSinceEpoch}';
    final body = {
      'name': name,
      'ownerName': 'Connect Owner',
      'ownerPhone': '9840012345',
      'location': null,
      'areaValue': '2400.5',
      'areaUnit': 'sq ft',
      'constructionBudget': '500000',
      'finalEstimate': null,
      'status': 'active',
      'notes': null,
    };
    final id = PlotDetail.fromJson(await api.createPlot(body)).plot.id;
    await expectLater(api.createPlot(body), throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)));
    await api.updatePlot(id, {...body, 'location': 'KK Nagar'});

    await api.createProject({'plotId': id, 'name': 'House', 'description': '', 'status': 'not_started', 'notes': ''});
    var detail = PlotDetail.fromJson(await api.plot(id));
    final project = detail.project!;
    await api.updateProject(project.id, {'status': 'in_progress', 'startDate': '2026-02-01'});
    await api.addStage(project.id, {'title': 'Foundation', 'status': 'in_progress', 'progressPercent': 40});
    detail = PlotDetail.fromJson(await api.plot(id));
    await api.updateStage(project.id, detail.project!.stages.single.id, {'status': 'completed'});

    final repository = CachedRepository.summary(store, 'plots.detail.$id', () => api.plot(id));
    await repository.refresh();
    final saved = PlotDetail.fromJson((await repository.cached())!.data);
    expect(
      (saved.plot.location, saved.project!.status, saved.project!.progressPercent),
      ('KK Nagar', 'in_progress', 100),
    );
    expect(saved.areaValue, '2400.500');

    final list = PlotList.fromJson(await api.list((search: name, status: 'active', project: 'in_progress'), 1));
    expect((list.total, list.items.single.id), (1, id));
    expect((await api.owners('Connect Own')).single.phone, '9840012345');
  }, skip: skip);
}
