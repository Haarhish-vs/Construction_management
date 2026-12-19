import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/network/connection.dart';
import '../../data/repositories/cached_repository.dart';
import '../dashboard/dashboard_providers.dart';
import '../expenses/expense_providers.dart';
import '../plots/plot_providers.dart' show withData;
import '../reports/report_providers.dart';
import 'account_models.dart';

/// The accounts with their balances: the saved copy first, then the server's answer.
final accountsProvider = StreamProvider.autoDispose.family<CacheSnapshot<AccountList>, String>((ref, status) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(accountsApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'accounts.list.$status',
    () => api.list(status),
  );
  return repository.load().map((s) => withData(s, AccountList.fromJson(s.data)));
});

final accountProvider = StreamProvider.autoDispose.family<CacheSnapshot<FinanceAccount>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(accountsApiProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'accounts.item.$id', () => api.detail(id));
  return repository.load().map((s) => withData(s, FinanceAccount.fromJson(s.data)));
});

/// After the server accepted a change: everything that shows an account or its balance is asked for again, so a new
/// account appears in the expense and payment forms and every balance is the ledger's.
Future<void> accountsChanged(WidgetRef ref) async {
  final store = ref.read(cacheStoreProvider);
  final before = DateTime.now().subtract(const Duration(milliseconds: 1));
  for (final prefix in ['accounts.', 'expenses.options', 'dashboard.', 'reports.']) {
    await store.invalidatePrefix(prefix, before);
  }
  ref.invalidate(accountsProvider);
  ref.invalidate(accountProvider);
  ref.invalidate(expenseOptionsProvider);
  ref.invalidate(overviewProvider);
  ref.invalidate(accountsReportProvider);
  ref.invalidate(statementProvider);
  ref.invalidate(reconciliationProvider);
}
