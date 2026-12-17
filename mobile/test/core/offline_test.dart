import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/core/theme/app_theme.dart';
import 'package:construction_management/core/widgets/cached_data_view.dart';
import 'package:construction_management/data/repositories/cached_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  group('writes', () {
    test('are refused offline and never sent, while reads go through', () async {
      var online = false;
      final (client, adapter, _) = fakeClient(
        (_) => json({'success': true, 'data': null}),
        canWrite: () async => online,
      );
      for (final write in [
        () => client.post('/expenses', (d) => d, idempotencyKey: 'key-12345678'),
        () => client.patch('/expenses/1', (d) => d),
      ]) {
        await expectLater(
          write(),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('Nothing was saved'))),
        );
      }
      expect(adapter.requests, isEmpty);
      await client.get('/expenses', (d) => d);
      expect(adapter.requests, hasLength(1));

      online = true;
      await settle();
      expect(adapter.requests, hasLength(1), reason: 'a refused write is not kept and sent later');
    });

    test('that get no answer are reported as possibly saved', () async {
      final (client, adapter, _) = fakeClient(
        (request) => throw DioException(requestOptions: request, type: DioExceptionType.receiveTimeout),
      );
      await expectLater(
        client.post('/payments', (d) => d),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('may have been saved'))),
      );
      expect(adapter.requests, hasLength(1), reason: 'no automatic retry');
    });
  });

  group('connection', () {
    late FakeNetwork network;
    late bool reachable;
    late ProviderContainer container;

    setUp(() {
      network = FakeNetwork();
      reachable = true;
      container = ProviderContainer(
        overrides: [
          networkSourceProvider.overrideWithValue(network),
          serverPingProvider.overrideWithValue(() async {
            if (!reachable) throw StateError('down');
          }),
        ],
      );
      addTearDown(container.dispose);
      container.listen(connectionProvider, (_, _) {});
    });

    ConnectionStatus status() => container.read(connectionProvider);

    test('follows an interruption and the recovery', () async {
      expect(status(), ConnectionStatus.checking);
      await settle();
      expect(status(), ConnectionStatus.online);
      expect(container.read(isOnlineProvider), isTrue);

      reachable = false;
      network.set(false);
      await settle();
      expect(status(), ConnectionStatus.noNetwork);

      network.set(true);
      await settle();
      expect(status(), ConnectionStatus.serverUnreachable, reason: 'a network is not the same as a server');
      expect(await container.read(connectionProvider.notifier).ensureOnline(), isFalse);

      reachable = true;
      expect(await container.read(connectionProvider.notifier).ensureOnline(), isTrue);
      expect(status(), ConnectionStatus.online);
    });
  });

  group('what the screen says', () {
    final syncedAt = DateTime(2026, 12, 18, 14, 5);

    Future<void> show(WidgetTester tester, AsyncValue<CacheSnapshot<String>> value, {bool online = true}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: CachedDataView<String>(
                value: value,
                online: online,
                onRefresh: () {},
                builder: (context, data) => Text(data),
              ),
            ),
          ),
        );

    testWidgets('a saved copy is labelled with its time', (tester) async {
      final saved = CacheSnapshot(data: 'rows', syncedAt: syncedAt, fromServer: false);
      await show(tester, AsyncData(saved), online: false);
      expect(find.text('rows'), findsOneWidget);
      expect(find.text('Saved copy · last updated 18 Dec 2026, 2:05 PM'), findsOneWidget);
      expect(find.textContaining('Up to date'), findsNothing);
    });

    testWidgets('fresh data says up to date only while online', (tester) async {
      final fresh = CacheSnapshot(data: 'rows', syncedAt: DateTime.now(), fromServer: true);
      await show(tester, AsyncData(fresh));
      expect(find.textContaining('Up to date'), findsOneWidget);
      await show(tester, AsyncData(fresh), online: false);
      expect(find.textContaining('Up to date'), findsNothing);
      expect(find.textContaining('Saved copy'), findsOneWidget);
    });

    testWidgets('with nothing saved, a failure offers a retry', (tester) async {
      await show(tester, const AsyncError(ApiException(ApiFailure.network, 'Offline'), StackTrace.empty));
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });
}
