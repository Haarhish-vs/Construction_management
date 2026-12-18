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

/// One supplier: what is owed, the bills behind it, and every payment made.
class SupplierDetailScreen extends ConsumerStatefulWidget {
  const SupplierDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<SupplierDetailScreen> createState() => _SupplierDetailScreenState();
}

class _SupplierDetailScreenState extends ConsumerState<SupplierDetailScreen> {
  var _tab = 'bills';
  var _billState = 'all';

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(supplierProvider(widget.id));
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(value.value?.data.name ?? 'Supplier')),
      body: CachedDataView<Supplier>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(supplierProvider(widget.id));
        },
        builder: (context, supplier) {
          Widget info(String label, String? v) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: Text(label, style: text.bodySmall)),
                Expanded(
                  flex: 3,
                  child: Text(v ?? 'Not set', textAlign: TextAlign.end, style: text.titleSmall),
                ),
              ],
            ),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(supplier.name, style: text.titleMedium)),
                        StatusPill(supplier.isActive ? 'active' : 'inactive', const {
                          'active': 'Active',
                          'inactive': 'Inactive',
                        }),
                      ],
                    ),
                    const SizedBox(height: 8),
                    info('Type', supplier.roleLabel),
                    info('Phone', supplier.phone),
                    if (supplier.alternatePhone != null) info('Other phone', supplier.alternatePhone),
                    info('Email', supplier.email),
                    info('Address', supplier.address),
                    if (supplier.notes != null) info('Notes', supplier.notes),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Owed to this supplier', style: text.bodySmall),
                    Text(formatMoney(supplier.outstanding), style: text.headlineSmall),
                    const SizedBox(height: 8),
                    info('Billed', formatMoney(supplier.billed)),
                    info('Paid', formatMoney(supplier.paid)),
                    info('Bills', '${supplier.billCount}'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (!online) const OfflineNote(),
              AppButton(
                label: 'Record payment',
                onPressed: online && supplier.isOwed
                    ? () => context.push('/parties/suppliers/${supplier.id}/pay')
                    : null,
              ),
              if (!supplier.isOwed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Nothing is owed, so there is nothing to pay.', style: text.bodySmall),
                ),
              const SizedBox(height: 8),
              AppButton.secondary(
                label: 'Edit supplier',
                onPressed: online ? () => context.push('/parties/suppliers/${supplier.id}/edit') : null,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Bills'),
                    selected: _tab == 'bills',
                    onSelected: (_) => setState(() => _tab = 'bills'),
                  ),
                  ChoiceChip(
                    label: const Text('Payments'),
                    selected: _tab == 'payments',
                    onSelected: (_) => setState(() => _tab = 'payments'),
                  ),
                ],
              ),
              if (_tab == 'bills') ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final MapEntry(:key, :value) in billStates.entries)
                      ChoiceChip(
                        label: Text(value),
                        selected: _billState == key,
                        onSelected: (_) => setState(() => _billState = key),
                      ),
                  ],
                ),
                _BillsSection(key: ValueKey('bills-$_billState'), supplierId: widget.id, state: _billState),
              ] else
                _PaymentsSection(supplierId: widget.id),
            ],
          );
        },
      ),
    );
  }
}

class _BillsSection extends ConsumerStatefulWidget {
  const _BillsSection({super.key, required this.supplierId, required this.state});

  final String supplierId, state;

  @override
  ConsumerState<_BillsSection> createState() => _BillsSectionState();
}

class _BillsSectionState extends ConsumerState<_BillsSection> {
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final values = [
      for (var page = 1; page <= _pages; page++)
        ref.watch(supplierBillsProvider((widget.supplierId, widget.state, page))),
    ];
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final total = values.first.value?.data.total ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        if (values.first.value != null && items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(widget.state == 'all' ? 'No bills yet.' : 'No bills here.', textAlign: TextAlign.center),
          ),
        for (final bill in items) ...[
          AppCard(
            onTap: () => context.push('/expenses/${bill.id}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(bill.description.isEmpty ? bill.number : bill.description, style: text.titleSmall),
                    ),
                    StatusPill(bill.paymentStatus, billPaymentLabels),
                  ],
                ),
                Text([bill.number, formatDate(bill.date), ?bill.plotName].join(' · '), style: text.bodySmall),
                Text(
                  bill.paymentStatus == 'paid'
                      ? 'Total ${formatMoney(bill.total)}'
                      : 'Total ${formatMoney(bill.total)} · left ${formatMoney(bill.balance)}',
                  style: text.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (last.hasError && !last.isLoading)
          ErrorView(error: last.error!, onRetry: () => ref.invalidate(supplierBillsProvider))
        else if (last.value == null)
          const AppLoader()
        else if (items.length < total) ...[
          Text('Showing ${items.length} of $total', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
        ],
      ],
    );
  }
}

class _PaymentsSection extends ConsumerStatefulWidget {
  const _PaymentsSection({required this.supplierId});

  final String supplierId;

  @override
  ConsumerState<_PaymentsSection> createState() => _PaymentsSectionState();
}

class _PaymentsSectionState extends ConsumerState<_PaymentsSection> {
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final values = [
      for (var page = 1; page <= _pages; page++) ref.watch(supplierPaymentsProvider((widget.supplierId, page))),
    ];
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final total = values.first.value?.data.total ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        if (values.first.value != null && items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No payments yet.', textAlign: TextAlign.center),
          ),
        for (final payment in items) ...[PaymentCard(payment), const SizedBox(height: 8)],
        if (last.hasError && !last.isLoading)
          ErrorView(error: last.error!, onRetry: () => ref.invalidate(supplierPaymentsProvider))
        else if (last.value == null)
          const AppLoader()
        else if (items.length < total) ...[
          Text('Showing ${items.length} of $total', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
        ],
      ],
    );
  }
}

/// One payment in a list. Cancelled ones are shown and marked, never hidden from the history.
class PaymentCard extends StatelessWidget {
  const PaymentCard(this.payment, {super.key});

  final PaymentRow payment;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      onTap: () => context.push('/parties/payments/${payment.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(payment.supplierName ?? payment.number, style: text.titleSmall)),
              StatusPill(payment.status, paymentStatusLabels),
            ],
          ),
          Text(
            [
              payment.number,
              formatDate(payment.date),
              payment.accountName,
              methodLabels[payment.method] ?? payment.method,
            ].join(' · '),
            style: text.bodySmall,
          ),
          Text(formatMoney(payment.amount), style: text.titleMedium),
        ],
      ),
    );
  }
}
