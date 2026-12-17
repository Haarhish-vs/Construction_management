import '../../core/errors/api_exception.dart';
import '../local/daos/cache_store.dart';
import '../local/daos/datasets.dart';
import '../remote/api/list_source.dart';

/// Data together with where it came from and when, so a saved copy is never taken for a live one.
class CacheSnapshot<T> {
  const CacheSnapshot({
    required this.data,
    required this.syncedAt,
    required this.fromServer,
    this.outdated = false,
    this.refreshing = false,
    this.error,
  });

  /// After this long, even freshly fetched data is shown with its time and no longer as up to date.
  static const liveFor = Duration(minutes: 5);

  final T data;
  final DateTime syncedAt;

  /// Fetched by this request, not read from the phone.
  final bool fromServer;

  /// Something has changed it on the server since it was fetched.
  final bool outdated;
  final bool refreshing;

  /// Why the latest refresh failed, when a saved copy is shown instead.
  final ApiException? error;

  bool isLive({required bool online, required DateTime now}) =>
      online && fromServer && !outdated && !refreshing && error == null && now.difference(syncedAt) < liveFor;
}

/// Server first, saved copy when the server cannot be used. Read only: writes go straight to the server.
class CachedRepository<T> {
  CachedRepository._(this._store, this.name, this._fetch, this._read, this._save, this._now);

  static CachedRepository<List<D>> list<D>(
    CacheStore store,
    Dataset<D> dataset,
    RemoteSource<D> remote, {
    DateTime Function() now = DateTime.now,
  }) => CachedRepository._(
    store,
    dataset.name,
    remote.fetchAll,
    () => store.read(dataset),
    (rows, at) => store.replace(dataset, rows, at),
    now,
  );

  /// For figures the server works out. They are stored and shown as sent, never recalculated.
  static CachedRepository<Object?> summary(
    CacheStore store,
    String key,
    Future<Object?> Function() fetch, {
    DateTime Function() now = DateTime.now,
  }) => CachedRepository._(
    store,
    key,
    fetch,
    () => store.readSummary(key),
    (data, at) => store.saveSummary(key, data, at),
    now,
  );

  final CacheStore _store;
  final String name;
  final Future<T> Function() _fetch;
  final Future<T> Function() _read;
  final Future<void> Function(T data, DateTime at) _save;
  final DateTime Function() _now;
  Future<CacheSnapshot<T>>? _inFlight;

  /// The saved copy, or null if this has never been fetched (which is not the same as an empty list).
  Future<CacheSnapshot<T>?> cached({bool refreshing = false, ApiException? error}) async {
    final state = await _store.state(name);
    final syncedAt = state?.syncedAt;
    if (syncedAt == null) return null;
    return CacheSnapshot(
      data: await _read(),
      syncedAt: syncedAt,
      fromServer: false,
      outdated: _changedSince(state?.invalidatedAt, syncedAt),
      refreshing: refreshing,
      error: error,
    );
  }

  /// Fetches and saves. Calls made while one is running share it.
  Future<CacheSnapshot<T>> refresh() => _inFlight ??= _refresh().whenComplete(() => _inFlight = null);

  /// The saved copy at once, then the result of refreshing it.
  Stream<CacheSnapshot<T>> load() async* {
    final saved = await cached(refreshing: true);
    if (saved != null) yield saved;
    yield await refresh();
  }

  Future<CacheSnapshot<T>> _refresh() async {
    final startedAt = _now();
    try {
      final data = await _fetch();
      await _save(data, startedAt);
      final state = await _store.state(name);
      return CacheSnapshot(
        data: data,
        syncedAt: startedAt,
        fromServer: true,
        outdated: _changedSince(state?.invalidatedAt, startedAt),
      );
    } on ApiException catch (error) {
      // A refused request (signed out, not allowed, not found) must not be answered from the phone.
      final status = error.status;
      final refused = status != null && status >= 400 && status < 500 && status != 429;
      if (refused || error.kind == ApiFailure.cancelled) rethrow;
      final saved = await cached(error: error);
      if (saved == null) rethrow;
      return saved;
    }
  }

  static bool _changedSince(DateTime? changed, DateTime fetched) => changed != null && !changed.isBefore(fetched);
}
