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
import '../customers/pickers.dart';
import '../expenses/expense_providers.dart';
import '../plots/plot_widgets.dart';
import 'supplier_models.dart';
import 'supplier_providers.dart';

/// One payment: who, from which account, and exactly which bills it paid. It can be cancelled, never edited or deleted.
class PaymentDetailScreen extends ConsumerStatefulWidget {
  const PaymentDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<PaymentDetailScreen> createState() => _PaymentDetailScreenState();
}

class _PaymentDetailScreenState extends ConsumerState<PaymentDetailScreen> {
  var _busy = false;
  ApiException? _failure;
  String? _key;

  Future<void> _cancel() async {
    final sure = await confirm(
      context,
      title: 'Cancel this payment?',
      body: 'The money goes back to the account and its bills become unpaid again. This cannot be undone.',
      action: 'Cancel payment',
      dismiss: 'Keep payment',
    );
    if (!sure || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await ref.read(suppliersApiProvider).cancelPayment(widget.id, _key ??= newRequestKey());
      _key = null;
      if (!mounted) return;
      await suppliersChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Payment cancelled')));
    } on ApiException catch (error) {
      // A refusal means nothing was saved, so the next try is a new action.
      if (error.status != null) _key = null;
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(paymentProvider(widget.id));
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(value.value?.data.number ?? 'Payment')),
      body: CachedDataView<PaymentDetail>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(paymentProvider(widget.id));
        },
        builder: (context, payment) {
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
                        Expanded(child: Text(formatMoney(payment.amount), style: text.headlineSmall)),
                        StatusPill(payment.status, paymentStatusLabels),
                      ],
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: payment.supplierId == null
                          ? null
                          : () => context.push('/parties/suppliers/${payment.supplierId}'),
                      child: info('Supplier', payment.supplierName),
                    ),
                    info('Payment date', formatDate(payment.date)),
                    info('Account', payment.accountName),
                    info('Method', methodLabels[payment.method] ?? payment.method),
                    info('Reference', payment.referenceNumber),
                    info('Transaction', payment.transactionNumber),
                    if (payment.notes != null) info('Notes', payment.notes),
                  ],
                ),
              ),
              const Padding(padding: EdgeInsets.only(top: 20, bottom: 8), child: _Heading('Bills this paid')),
              for (final line in payment.allocations) ...[
                AppCard(
                  onTap: () => context.push('/expenses/${line.expenseId}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(line.description.isEmpty ? line.number : line.description, style: text.titleSmall),
                      Text([line.number, formatDate(line.date), ?line.plotName].join(' · '), style: text.bodySmall),
                      Text('Paid ${formatMoney(line.allocated)} of ${formatMoney(line.total)}', style: text.bodyMedium),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (payment.status == 'reversed')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'This payment is cancelled. The money is back in the account and no longer counts.',
                    style: text.bodyMedium,
                  ),
                ),
              if (_failure != null) ...[const SizedBox(height: 12), FormError(_failure!)],
              if (payment.status == 'posted') ...[
                const SizedBox(height: 16),
                if (!online) const OfflineNote(),
                AppButton.secondary(label: 'Cancel payment', loading: _busy, onPressed: online ? _cancel : null),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(label, style: Theme.of(context).textTheme.titleMedium);
}
