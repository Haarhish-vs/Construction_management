import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../customers/pickers.dart';
import '../expenses/expense_models.dart' hide Supplier;
import '../expenses/expense_widgets.dart';
import 'supplier_detail_screen.dart' show PaymentCard;
import 'supplier_models.dart';
import 'supplier_providers.dart';

/// Every supplier payment, newest first, with search, supplier, status and date filters. Cancelled ones stay listed.
class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});

  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  final _search = TextEditingController();
  Timer? _typing;
  PaymentQuery _query = allPayments;
  String? _supplierName;
  var _period = Period.all;
  var _pages = 1;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _show({String? search, String? status, Object? supplierId = _keep, Object? from = _keep, Object? to = _keep}) {
    setState(() {
      _query = (
        search: search ?? _query.search,
        status: status ?? _query.status,
        supplierId: identical(supplierId, _keep) ? _query.supplierId : supplierId as String?,
        from: identical(from, _keep) ? _query.from : from as String?,
        to: identical(to, _keep) ? _query.to : to as String?,
      );
      _pages = 1;
    });
  }

  static const _keep = Object();

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () => _show(search: text.trim()));
  }

  Future<void> _pickSupplier() async {
    final api = ref.read(suppliersApiProvider);
    final supplier = await pickFrom<Supplier>(
      context,
      title: 'Choose a supplier',
      find: (search) async =>
          SupplierList.fromJson(await api.list((search: search, status: 'all', owing: false), 1)).items,
      name: (s) => s.name,
      detail: (s) => s.roleLabel,
    );
    if (supplier == null) return;
    setState(() => _supplierName = supplier.name);
    _show(supplierId: supplier.id);
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(paymentsProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final list = first.value?.data;
    final today = isoDate(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Payment history')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              controller: _search,
              onChanged: _typed,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Search number, supplier or reference',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          PeriodBar(
            period: _period,
            today: today,
            from: _query.from,
            to: _query.to,
            onChanged: (period, from, to) {
              setState(() => _period = period);
              final range = rangeOf(period, today, from: from, to: to);
              _show(from: range.from, to: range.to);
            },
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(
              children: [
                for (final MapEntry(:key, :value) in paymentStatuses.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(value),
                      selected: _query.status == key,
                      onSelected: (_) => _show(status: key),
                    ),
                  ),
                InputChip(
                  label: Text(_query.supplierId == null ? 'Supplier: all' : 'Supplier: ${_supplierName ?? ''}'),
                  onPressed: _pickSupplier,
                  onDeleted: _query.supplierId == null ? null : () => _show(supplierId: null),
                ),
              ],
            ),
          ),
          Expanded(
            child: CachedDataView<PaymentList>(
              value: first,
              online: online,
              onRefresh: () {
                ref.read(connectionProvider.notifier).check();
                setState(() => _pages = 1);
                ref.invalidate(paymentsProvider);
              },
              builder: (context, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  if (list != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '${list.total} ${list.total == 1 ? 'payment' : 'payments'} · ${formatMoney(list.amount)}',
                        style: text.titleSmall,
                      ),
                    ),
                  if (items.isEmpty && list != null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No payments match.', textAlign: TextAlign.center),
                    ),
                  for (final payment in items) ...[PaymentCard(payment), const SizedBox(height: 8)],
                  if (last.hasError && !last.isLoading)
                    ErrorView(error: last.error!, onRetry: () => ref.invalidate(paymentsProvider))
                  else if (last.value == null)
                    const AppLoader()
                  else if (items.length < (list?.total ?? 0)) ...[
                    Text('Showing ${items.length} of ${list?.total}', textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
