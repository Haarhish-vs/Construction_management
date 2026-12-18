import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../plots/plot_widgets.dart';
import 'supplier_models.dart';
import 'supplier_providers.dart';

/// The supplier list on the Parties tab, with search, status and "owed" filters and what is owed in total.
class SuppliersView extends ConsumerStatefulWidget {
  const SuppliersView({super.key});

  @override
  ConsumerState<SuppliersView> createState() => _SuppliersViewState();
}

class _SuppliersViewState extends ConsumerState<SuppliersView> {
  final _search = TextEditingController();
  Timer? _typing;
  SupplierQuery _query = allSuppliers;
  var _pages = 1;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _show(SupplierQuery query) => setState(() {
    _query = query;
    _pages = 1;
  });

  // Asked once typing pauses, not on every letter.
  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(
      const Duration(milliseconds: 400),
      () => _show((search: text.trim(), status: _query.status, owing: _query.owing)),
    );
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(suppliersProvider);
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(suppliersProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final list = first.value?.data;
    final total = list?.total ?? 0;
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;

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
              for (final MapEntry(:key, :value) in supplierStatuses.entries)
                ChoiceChip(
                  label: Text(value),
                  selected: _query.status == key,
                  onSelected: (_) => _show((search: _query.search, status: key, owing: _query.owing)),
                ),
              FilterChip(
                label: const Text('Owed money'),
                selected: _query.owing,
                onSelected: (value) => _show((search: _query.search, status: _query.status, owing: value)),
              ),
            ],
          ),
        ),
        Expanded(
          child: CachedDataView<SupplierList>(
            value: first,
            online: online,
            onRefresh: _refresh,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                if (list != null)
                  AppCard(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Due to suppliers', style: text.bodySmall),
                              Text(formatMoney(list.due), style: text.titleLarge),
                            ],
                          ),
                        ),
                        Text(
                          '${list.owing} ${list.owing == 1 ? 'supplier' : 'suppliers'} to pay',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _query == allSuppliers ? 'No suppliers yet.' : 'No suppliers match.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final supplier in items) ...[_SupplierCard(supplier), const SizedBox(height: 8)],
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
              AppButton.secondary(label: 'Payment history', onPressed: () => context.go('/parties/payments')),
              const SizedBox(height: 8),
              AppButton(label: 'Add supplier', onPressed: online ? () => context.go('/parties/suppliers/new') : null),
            ],
          ),
        ),
      ],
    );
  }
}

class _SupplierCard extends StatelessWidget {
  const _SupplierCard(this.supplier);

  final Supplier supplier;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      onTap: () => context.go('/parties/suppliers/${supplier.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(supplier.name, style: text.titleMedium)),
              if (!supplier.isActive) const StatusPill('inactive', {'inactive': 'Inactive'}),
            ],
          ),
          Text([supplier.roleLabel, ?supplier.phone].join(' · '), style: text.bodySmall),
          Text(
            supplier.isOwed ? 'Owed ${formatMoney(supplier.outstanding)}' : 'Nothing owed',
            style: supplier.isOwed ? text.titleSmall : text.bodySmall,
          ),
        ],
      ),
    );
  }
}
