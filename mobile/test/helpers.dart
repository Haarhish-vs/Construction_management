import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/network/api_client.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/core/storage/token_storage.dart';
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
