import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../plots/plot_widgets.dart';
import 'customer_models.dart';
import 'customer_providers.dart';

/// The customer list, with search and the archive filter.
class CustomersView extends ConsumerStatefulWidget {
  const CustomersView({super.key});

  @override
  ConsumerState<CustomersView> createState() => _CustomersViewState();
}

class _CustomersViewState extends ConsumerState<CustomersView> {
  final _search = TextEditingController();
  Timer? _typing;
  CustomerQuery _query = allCustomers;
  var _pages = 1;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _show(CustomerQuery query) => setState(() {
    _query = query;
    _pages = 1;
  });

  // Asked once typing pauses, not on every letter.
  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () => _show((search: text.trim(), status: _query.status)));
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(customersProvider);
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(customersProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final total = first.value?.data.total ?? 0;
    final online = ref.watch(isOnlineProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _search,
            onChanged: _typed,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Search name, phone or email', prefixIcon: Icon(Icons.search)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(:key, :value) in customerStatuses.entries)
                ChoiceChip(
                  label: Text(value),
                  selected: _query.status == key,
                  onSelected: (_) => _show((search: _query.search, status: key)),
                ),
            ],
          ),
        ),
        Expanded(
          child: CachedDataView<CustomerList>(
            value: first,
            online: online,
            onRefresh: _refresh,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _query == allCustomers ? 'No customers yet.' : 'No customers match.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final customer in items) ...[_CustomerCard(customer), const SizedBox(height: 8)],
                if (last.hasError && !last.isLoading)
                  ErrorView(error: last.error!, onRetry: _refresh)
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
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!online) const OfflineNote(),
              AppButton(label: 'Add customer', onPressed: online ? () => context.go('/parties/customers/new') : null),
            ],
          ),
        ),
      ],
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard(this.customer);

  final Customer customer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // As on the reference screen: "Anna Nagar · Plot 7".
    final plots = customer.plots.map((p) => [?p.location, p.name].join(' · ')).join(', ');
    return AppCard(
      onTap: () => context.go('/parties/customers/${customer.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(customer.name, style: text.titleMedium)),
              if (!customer.isActive) const StatusPill('archived', {'archived': 'Archived'}),
            ],
          ),
          Text(customer.phone, style: text.bodySmall),
          Text(plots.isEmpty ? 'No plot linked' : plots, style: text.bodySmall),
        ],
      ),
    );
  }
}
