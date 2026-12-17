import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum ConnectionStatus { checking, online, noNetwork, serverUnreachable }

/// Whether the phone has any network. That alone does not mean the server can be reached.
abstract interface class NetworkSource {
  Future<bool> hasNetwork();
  Stream<bool> get changes;
}

class DeviceNetworkSource implements NetworkSource {
  DeviceNetworkSource([Connectivity? connectivity]) : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  static bool _any(List<ConnectivityResult> results) => results.any((r) => r != ConnectivityResult.none);

  @override
  Future<bool> hasNetwork() async => _any(await _connectivity.checkConnectivity());

  @override
  Stream<bool> get changes => _connectivity.onConnectivityChanged.map(_any);
}

final networkSourceProvider = Provider<NetworkSource>((ref) => DeviceNetworkSource());

/// Asks the server and its database whether they are there. Overridden in `app_providers`.
final serverPingProvider = Provider<Future<void> Function()>((ref) => throw UnimplementedError('serverPingProvider'));

final connectionProvider = NotifierProvider<ConnectionController, ConnectionStatus>(ConnectionController.new);

final isOnlineProvider = Provider<bool>((ref) => ref.watch(connectionProvider) == ConnectionStatus.online);

/// Only an answer from the server counts as online. While offline it asks again every [retryEvery].
class ConnectionController extends Notifier<ConnectionStatus> {
  static const retryEvery = Duration(seconds: 30);

  Timer? _retry;
  Future<bool>? _checking;

  @override
  ConnectionStatus build() {
    final changes = ref.watch(networkSourceProvider).changes.listen((_) => check(), onError: (_) {});
    ref.onDispose(() {
      changes.cancel();
      _retry?.cancel();
      _retry = null;
    });
    Future.microtask(check);
    return ConnectionStatus.checking;
  }

  Future<bool> check() => _checking ??= _check().whenComplete(() => _checking = null);

  /// Used before every write.
  Future<bool> ensureOnline() async => state == ConnectionStatus.online || await check();

  Future<bool> _check() async {
    if (!ref.mounted) return false;
    final network = ref.read(networkSourceProvider);
    var status = ConnectionStatus.online;
    try {
      await ref.read(serverPingProvider)();
    } catch (_) {
      var hasNetwork = true;
      try {
        hasNetwork = await network.hasNetwork();
      } catch (_) {
        // Unknown: blame the server rather than the phone.
      }
      status = hasNetwork ? ConnectionStatus.serverUnreachable : ConnectionStatus.noNetwork;
    }
    if (!ref.mounted) return false;
    state = status;
    if (status == ConnectionStatus.online) {
      _retry?.cancel();
      _retry = null;
    } else {
      _retry ??= Timer.periodic(retryEvery, (_) => check());
    }
    return status == ConnectionStatus.online;
  }
}
