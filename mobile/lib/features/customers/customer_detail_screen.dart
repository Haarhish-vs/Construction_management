import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import '../plots/plot_models.dart';
import '../plots/plot_widgets.dart';
import 'customer_models.dart';
import 'customer_providers.dart';
import 'pickers.dart';

class CustomerDetailScreen extends ConsumerStatefulWidget {
  const CustomerDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends ConsumerState<CustomerDetailScreen> {
  /// A change is on its way; nothing else can be started.
  var _sending = false;

  Future<void> _send(Future<Object?> Function() write, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    try {
      final saved = await write();
      if (mounted) await customersChanged(ref, detail: saved);
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _link(CustomerDetail customer) async {
    final api = ref.read(plotsApiProvider);
    final mine = {for (final plot in customer.plots) plot.id};
    final plot = await pickFrom<Plot>(
      context,
      title: 'Link a plot',
      find: (search) async {
        final data = await api.list((search: search, status: null, project: null), 1);
        return PlotList.fromJson(data).items.where((p) => !mine.contains(p.id)).toList();
      },
      name: (p) => p.name,
      detail: (p) => 'Now owned by ${p.owner.name}',
    );
    if (plot == null || !mounted) return;
    final yes = await confirm(
      context,
      title: 'Link ${plot.name}?',
      body: '${plot.name} will move from ${plot.owner.name} to ${customer.name}.',
      action: 'Link',
    );
    if (!yes || !mounted) return;
    await _send(() => ref.read(customersApiProvider).linkPlot(customer.id, plot.id), '${plot.name} linked');
  }

  Future<void> _unlink(CustomerDetail customer, CustomerPlot plot) async {
    final api = ref.read(customersApiProvider);
    final owner = await pickFrom<Customer>(
      context,
      title: 'Who owns ${plot.name} now?',
      find: (search) async {
        final data = await api.list((search: search, status: 'active'), 1);
        return CustomerList.fromJson(data).items.where((c) => c.id != customer.id).toList();
      },
      name: (c) => c.name,
      detail: (c) => c.phone,
    );
    if (owner == null || !mounted) return;
    final yes = await confirm(
      context,
      title: 'Unlink ${plot.name}?',
      body: '${plot.name} will move from ${customer.name} to ${owner.name}.',
      action: 'Unlink',
    );
    if (!yes || !mounted) return;
    await _send(() => api.unlinkPlot(customer.id, plot.id!, owner.id), '${plot.name} unlinked');
  }

  Future<void> _setActive(CustomerDetail customer, bool active) async {
    if (!active) {
      final yes = await confirm(
        context,
        title: 'Archive ${customer.name}?',
        body: 'They are hidden from the customer list. Their plots stay linked, and you can restore them.',
        action: 'Archive',
      );
      if (!yes || !mounted) return;
    }
    await _send(
      () => ref.read(customersApiProvider).update(customer.id, {'isActive': active}),
      active ? 'Customer restored' : 'Customer archived',
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(customerProvider(widget.id));
    final online = ref.watch(isOnlineProvider);
    final name = value.value?.data.name;
    return Scaffold(
      appBar: AppBar(
        title: Text(name ?? 'Customer'),
        actions: [
          IconButton(
            tooltip: 'Edit customer',
            icon: const Icon(Icons.edit_outlined),
            onPressed: online && name != null ? () => context.go('/parties/customers/${widget.id}/edit') : null,
          ),
        ],
      ),
      body: CachedDataView<CustomerDetail>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(customerProvider(widget.id));
        },
        builder: (context, customer) => _body(customer, online),
      ),
    );
  }

  Widget _body(CustomerDetail customer, bool online) {
    final enabled = online && !_sending;
    final text = Theme.of(context).textTheme;
    Widget title(String label) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Text(label, style: text.titleMedium),
    );
    Widget info(String label, String? value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(label, style: text.bodySmall)),
          Expanded(
            flex: 3,
            child: Text(value ?? 'None', textAlign: TextAlign.end, style: text.titleSmall),
          ),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        if (!customer.isActive)
          const Align(alignment: Alignment.centerLeft, child: StatusPill('archived', {'archived': 'Archived'})),
        title('Details'),
        AppCard(
          child: Column(
            children: [
              info('Phone', customer.phone),
              info('Other phone', customer.alternatePhone),
              info('Email', customer.email),
              info('Address', customer.address),
              info('Notes', customer.notes),
            ],
          ),
        ),
        title('Plots'),
        if (customer.plots.isEmpty) const AppCard(child: Text('No plot linked.')),
        for (final plot in customer.plots) ...[
          AppCard(
            onTap: () => context.go('/plots/${plot.id}'),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(plot.name, style: text.titleMedium),
                      Text([?plot.location, plotStatuses[plot.status]].join(' · '), style: text.bodySmall),
                      Text('${formatMoney(plot.spent!)} spent', style: text.labelMedium),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Unlink ${plot.name}',
                  icon: const Icon(Icons.link_off),
                  onPressed: enabled ? () => _unlink(customer, plot) : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        if (customer.isActive) ...[
          AppButton(label: 'Link a plot', loading: _sending, onPressed: enabled ? () => _link(customer) : null),
          const SizedBox(height: 8),
        ],
        AppButton.secondary(
          label: customer.isActive ? 'Archive customer' : 'Restore customer',
          onPressed: enabled ? () => _setActive(customer, !customer.isActive) : null,
        ),
        if (!online) const Padding(padding: EdgeInsets.only(top: 12), child: OfflineNote()),
      ],
    );
  }
}
