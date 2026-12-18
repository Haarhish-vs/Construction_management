import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/connection.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../../data/repositories/cached_repository.dart';
import 'dashboard_models.dart';
import 'dashboard_providers.dart';
import 'dashboard_screen.dart';
import 'dashboard_widgets.dart';

class TransactionsScreen extends ConsumerWidget {
  const TransactionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(periodProvider);
    return _PagedList<Transaction>(
      title: 'Transactions',
      subtitle: periodLabel(period),
      empty: 'No transactions in this period.',
      page: (ref, page) => ref.watch(transactionsProvider((period, page))),
      row: (item) => TransactionRow(item, today: indiaToday()),
      onRefresh: (ref) => ref.invalidate(transactionsProvider),
    );
  }
}

class UpcomingScreen extends StatelessWidget {
  const UpcomingScreen({super.key});

  @override
  Widget build(BuildContext context) => _PagedList<Upcoming>(
    title: 'Upcoming',
    subtitle: 'Payment reminders and planned work',
    empty: 'No payment reminders or planned work.',
    page: (ref, page) => ref.watch(upcomingProvider(page)),
    row: (item) => UpcomingRow(item, today: indiaToday()),
    onRefresh: (ref) => ref.invalidate(upcomingProvider),
  );
}

/// Every page fetched so far, one after the other, with a button for the next.
class _PagedList<T> extends ConsumerStatefulWidget {
  const _PagedList({
    required this.title,
    required this.subtitle,
    required this.empty,
    required this.page,
    required this.row,
    required this.onRefresh,
  });

  final String title, subtitle, empty;
  final AsyncValue<CacheSnapshot<DashboardPage<T>>> Function(WidgetRef ref, int page) page;
  final Widget Function(T item) row;
  final void Function(WidgetRef ref) onRefresh;

  @override
  ConsumerState<_PagedList<T>> createState() => _PagedListState<T>();
}

class _PagedListState<T> extends ConsumerState<_PagedList<T>> {
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final values = [for (var page = 1; page <= _pages; page++) widget.page(ref, page)];
    final first = values.first;
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final total = first.value?.data.total ?? 0;
    void refresh() {
      ref.read(connectionProvider.notifier).check();
      setState(() => _pages = 1);
      widget.onRefresh(ref);
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: CachedDataView<DashboardPage<T>>(
        value: first,
        online: ref.watch(isOnlineProvider),
        onRefresh: refresh,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text(widget.subtitle, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: items.isEmpty ? [Text(widget.empty)] : [for (final item in items) widget.row(item)],
              ),
            ),
            const SizedBox(height: 12),
            if (last.hasError && !last.isLoading)
              ErrorView(error: last.error!, onRetry: () => widget.onRefresh(ref))
            else if (last.value == null)
              const AppLoader()
            else if (items.length < total) ...[
              Text('Showing ${items.length} of $total', textAlign: TextAlign.center),
              const SizedBox(height: 8),
              AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
            ],
          ],
        ),
      ),
    );
  }
}
