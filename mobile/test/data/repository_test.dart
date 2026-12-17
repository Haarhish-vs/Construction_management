import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/local/daos/datasets.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/data/remote/api/list_source.dart';
import 'package:construction_management/data/repositories/cached_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'support.dart';

void main() {
  late DateTime now;
  late FakeSource<ExpenseCategory> source;
  late CachedRepository<List<ExpenseCategory>> repository;

  setUp(() {
    now = DateTime.utc(2026, 12, 18, 10);
    source = FakeSource([category('a')]);
    repository = CachedRepository.list(memoryStore(), Datasets.expenseCategories, source, now: () => now);
  });

  test('fresh data is live, saved data is not', () async {
    expect(await repository.cached(), isNull);
    final fresh = await repository.refresh();
    expect(fresh.fromServer, isTrue);
    expect(fresh.isLive(online: true, now: now), isTrue);
    expect(fresh.isLive(online: false, now: now), isFalse);
    expect(fresh.isLive(online: true, now: now.add(CacheSnapshot.liveFor)), isFalse);
    final saved = (await repository.cached())!;
    expect(saved.data, [category('a')]);
    expect(saved.isLive(online: true, now: now), isFalse);
  });

  test('offline, the last copy and its time are shown, and recovery replaces it', () async {
    await repository.refresh();
    final syncedAt = now;
    now = now.add(const Duration(hours: 3));
    source.failure = offline;
    final shown = await repository.refresh();
    expect(shown.data, [category('a')]);
    expect(shown.fromServer, isFalse);
    expect(shown.error, offline);
    expect(shown.syncedAt.isAtSameMomentAs(syncedAt), isTrue);

    source
      ..failure = null
      ..rows = [category('b', 'Steel')];
    final recovered = await repository.refresh();
    expect(recovered.data, [category('b', 'Steel')]);
    expect(recovered.syncedAt, now);
    expect((await repository.cached())!.data, [category('b', 'Steel')], reason: 'removed records are gone');
  });

  test('offline before any sync is an error, not an empty list', () async {
    source.failure = offline;
    await expectLater(repository.refresh(), throwsA(offline));
  });

  test('a synced empty list is remembered as empty', () async {
    source.rows = [];
    await repository.refresh();
    source.failure = offline;
    expect((await repository.refresh()).data, isEmpty);
  });

  test('a refusal is never answered from the phone', () async {
    await repository.refresh();
    for (final status in [401, 403, 404]) {
      source.failure = ApiException(ApiFailure.server, 'no', status: status);
      await expectLater(repository.refresh(), throwsA(source.failure), reason: '$status');
    }
    source.failure = const ApiException(ApiFailure.server, 'busy', status: 503);
    expect((await repository.refresh()).fromServer, isFalse);
  });

  test('load gives the saved copy first, then the fresh one', () async {
    await repository.refresh();
    source.rows = [category('b')];
    final seen = await repository.load().toList();
    expect(seen.map((s) => (s.data.single.id, s.fromServer, s.refreshing)), [('a', false, true), ('b', true, false)]);
  });

  test('refreshes made together share one request', () async {
    await Future.wait([repository.refresh(), repository.refresh()]);
    expect(source.calls, 1);
  });

  test('invalidation marks the copy out of date until fetched again', () async {
    final shared = memoryStore();
    final repo = CachedRepository.list(shared, Datasets.expenseCategories, source, now: () => now);
    await repo.refresh();
    now = now.add(const Duration(milliseconds: 5));
    await shared.invalidate(['expense_categories'], now);
    expect((await repo.cached())!.outdated, isTrue);
    now = now.add(const Duration(milliseconds: 5));
    expect((await repo.refresh()).outdated, isFalse);
    expect((await repo.cached())!.outdated, isFalse);
  });

  test("a server figure is kept exactly as sent", () async {
    Object? figure = {'balance': '-1234567.05'};
    ApiException? failure;
    final repo = CachedRepository.summary(
      memoryStore(),
      'account:1',
      () async => failure != null ? throw failure : figure,
    );
    await repo.refresh();
    failure = offline;
    expect((await repo.refresh()).data, {'balance': '-1234567.05'});
  });

  test('a list is read page by page', () async {
    final (client, adapter, _) = fakeClient((request) {
      final page = request.queryParameters['page'] as int;
      final count = page == 1 ? ApiListSource.pageSize : 1;
      return json({
        'success': true,
        'data': [for (var i = 0; i < count; i++) category('$page-$i').toJson()],
      });
    });
    final rows = await ApiListSource(client, '/expense-categories', ExpenseCategory.fromJson).fetchAll();
    expect(rows, hasLength(101));
    expect(adapter.requests.map((r) => r.uri.query), ['page=1&limit=100', 'page=2&limit=100']);
  });
}
