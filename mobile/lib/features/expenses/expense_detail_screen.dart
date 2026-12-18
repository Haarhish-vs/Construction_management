import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import '../customers/pickers.dart';
import '../plots/plot_widgets.dart';
import 'expense_models.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';

/// One expense in full: its items, payments and what can still be done with it.
class ExpenseDetailScreen extends ConsumerStatefulWidget {
  const ExpenseDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<ExpenseDetailScreen> createState() => _ExpenseDetailScreenState();
}

class _ExpenseDetailScreenState extends ConsumerState<ExpenseDetailScreen> {
  var _busy = false;
  ApiException? _failure;
  // One key per action, kept while the same action is retried after a doubtful answer.
  final _keys = <String, String>{};

  Future<void> _run(String action, Future<void> Function(String key) work, String done) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await work(_keys.putIfAbsent(action, newRequestKey));
      _keys.remove(action);
      if (!mounted) return;
      await expensesChanged(ref);
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on ApiException catch (error) {
      // A refusal means nothing was saved, so the next try is a new action.
      if (error.status != null) _keys.remove(action);
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _post(ExpenseDetail detail) async {
    String? account;
    String? method;
    if (detail.row.paymentTerms == 'paid_now') {
      final choice = await _chooseAccount(detail);
      if (choice == null) return;
      (account, method) = choice;
    }
    await _run(
      'post',
      (key) => ref.read(expensesApiProvider).post(widget.id, {'accountId': account, 'paymentMethod': method}, key),
      'Expense posted',
    );
  }

  Future<(String, String?)?> _chooseAccount(ExpenseDetail detail) async {
    // Watched by the screen, so it has loaded by now and is not discarded while waiting.
    final accounts = ref.read(expenseOptionsProvider).value?.data.accounts;
    if (accounts == null || accounts.isEmpty) {
      setState(
        () => _failure = ApiException(
          ApiFailure.server,
          accounts == null ? 'The accounts have not loaded yet. Try again.' : 'There is no account to pay from yet.',
          status: 422,
        ),
      );
      return null;
    }
    return showModalBottomSheet<(String, String?)>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (context) => _AccountSheet(accounts: accounts, amount: detail.row.total),
    );
  }

  Future<void> _cancel(ExpenseDetail detail) async {
    final sure = await confirm(
      context,
      title: 'Cancel this expense?',
      body: detail.row.paymentTerms == 'paid_now'
          ? 'The payment is cancelled and the money goes back to the account. This cannot be undone.'
          : 'It stops counting in the totals. This cannot be undone.',
      action: 'Cancel expense',
      dismiss: 'Keep expense',
    );
    if (!sure) return;
    await _run('cancel', (key) => ref.read(expensesApiProvider).cancel(widget.id, key), 'Expense cancelled');
  }

  Future<void> _delete() async {
    final sure = await confirm(
      context,
      title: 'Delete this draft?',
      body: 'A draft has not counted for anything, so nothing else changes.',
      action: 'Delete draft',
    );
    if (!sure || !mounted) return;
    final router = GoRouter.of(context);
    var deleted = false;
    await _run('delete', (_) async {
      await ref.read(expensesApiProvider).discard(widget.id);
      deleted = true;
    }, 'Draft deleted');
    if (deleted && mounted) router.pop();
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(expenseProvider(widget.id));
    ref.watch(expenseOptionsProvider);
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(value.value?.data.row.number ?? 'Expense')),
      body: CachedDataView<ExpenseDetail>(
        value: value,
        online: online,
        onRefresh: () => ref.invalidate(expenseProvider(widget.id)),
        builder: (context, detail) {
          final row = detail.row;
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
                        Expanded(child: Text(row.description, style: text.titleMedium)),
                        StatusPill(row.status, expenseStatusLabels),
                      ],
                    ),
                    const SizedBox(height: 8),
                    info('Expense date', formatDate(row.date)),
                    InkWell(
                      onTap: row.plotId == null ? null : () => context.push('/plots/${row.plotId}'),
                      child: info(
                        row.plotId == null ? 'For' : 'Plot',
                        row.plotId == null ? 'Company (no plot)' : row.where,
                      ),
                    ),
                    info('Supplier', row.partyName),
                    info('Invoice', detail.invoiceNumber),
                    if (detail.invoiceDate != null) info('Invoice date', formatDate(detail.invoiceDate!)),
                    info('Terms', paymentTermLabels[row.paymentTerms]),
                    if (detail.notes != null) info('Notes', detail.notes),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    info('Total', formatMoney(row.total)),
                    if (row.status == 'posted') ...[
                      info('Paid', formatMoney(row.paid)),
                      info('Balance', formatMoney(detail.balance)),
                      info('Payment', switch (detail.paymentStatus) {
                        'paid' => 'Paid',
                        'part_paid' => 'Part paid',
                        _ => 'Unpaid',
                      }),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 20, bottom: 8),
                child: Text(detail.isLabour ? 'Labour day' : 'Items', style: text.titleMedium),
              ),
              if (detail.isLabour)
                const AppCard(child: Text('Wages from attendance. The total above is the sum of the wages.'))
              else
                AppCard(
                  child: Column(
                    children: [
                      for (final line in detail.items) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(line.description, style: text.titleSmall),
                                  Text(
                                    [
                                      line.categoryName,
                                      if (line.materialName != null && line.materialName != line.description)
                                        line.materialName,
                                    ].join(' · '),
                                    style: text.bodySmall,
                                  ),
                                  Text(
                                    '${trimQuantity(line.quantity)} ${line.unit ?? ''} × ${formatMoney(line.rate)}'
                                        .replaceAll('  ', ' '),
                                    style: text.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Text(formatMoney(line.lineTotal), style: text.titleSmall),
                          ],
                        ),
                        if (line != detail.items.last) const Divider(height: 20),
                      ],
                    ],
                  ),
                ),
              if (detail.payments.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 20, bottom: 8),
                  child: Text('Payments', style: text.titleMedium),
                ),
                AppCard(
                  child: Column(
                    children: [
                      for (final payment in detail.payments)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(payment.accountName, style: text.titleSmall),
                                    Text(
                                      '${formatDate(payment.date)} · ${payment.method}'
                                      '${payment.status == 'reversed' ? ' · cancelled' : ''}',
                                      style: text.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                formatMoney(payment.amount),
                                style: text.titleSmall?.copyWith(
                                  decoration: payment.status == 'reversed' ? TextDecoration.lineThrough : null,
                                  color: payment.status == 'reversed' ? AppColors.muted : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (_failure != null) ...[FormError(_failure!), const SizedBox(height: 12)],
              if (!online) const OfflineNote(),
              if (row.status == 'draft') ...[
                AppButton(label: 'Post expense', loading: _busy, onPressed: online ? () => _post(detail) : null),
                const SizedBox(height: 8),
                AppButton.secondary(
                  label: 'Edit draft',
                  onPressed: online ? () => context.push('/expenses/${widget.id}/edit') : null,
                ),
                const SizedBox(height: 8),
                AppButton.secondary(label: 'Delete draft', onPressed: online && !_busy ? _delete : null),
              ] else if (row.status == 'posted') ...[
                AppButton.secondary(
                  label: 'Edit description and notes',
                  onPressed: online ? () => context.push('/expenses/${widget.id}/edit') : null,
                ),
                const SizedBox(height: 8),
                AppButton.secondary(
                  label: 'Cancel expense',
                  loading: _busy,
                  onPressed: online ? () => _cancel(detail) : null,
                ),
              ] else
                Text('This expense is cancelled and no longer counts.', style: text.bodySmall),
            ],
          );
        },
      ),
    );
  }
}

/// Chooses the account a bill is paid from, and for a bank account whether by transfer or cheque.
class _AccountSheet extends StatefulWidget {
  const _AccountSheet({required this.accounts, required this.amount});

  final List<Account> accounts;
  final String amount;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  Account? _account;
  var _method = 'bank';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final account = _account;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Pay ${formatMoney(widget.amount)} from', style: text.titleMedium),
            const SizedBox(height: 8),
            for (final a in widget.accounts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                selected: a.id == account?.id,
                title: Text(a.name),
                subtitle: Text('${a.type} · balance ${formatMoney(a.balance)}'),
                trailing: a.id == account?.id ? const Icon(Icons.check_circle) : null,
                onTap: () => setState(() => _account = a),
              ),
            if (account?.type == 'bank')
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Bank transfer'),
                    selected: _method == 'bank',
                    onSelected: (_) => setState(() => _method = 'bank'),
                  ),
                  ChoiceChip(
                    label: const Text('Cheque'),
                    selected: _method == 'cheque',
                    onSelected: (_) => setState(() => _method = 'cheque'),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            AppButton(
              label: 'Pay and post',
              onPressed: account == null
                  ? null
                  : () => Navigator.pop(context, (account.id, account.type == 'bank' ? _method : null)),
            ),
          ],
        ),
      ),
    );
  }
}
