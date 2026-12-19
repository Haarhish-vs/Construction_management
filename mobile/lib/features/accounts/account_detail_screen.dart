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
import '../../data/repositories/cached_repository.dart';
import '../customers/pickers.dart';
import '../expenses/expense_providers.dart' show newRequestKey;
import '../plots/plot_widgets.dart';
import '../reports/report_models.dart';
import '../reports/report_providers.dart';
import '../reports/report_widgets.dart' show ReportRange;
import 'account_models.dart';
import 'account_providers.dart';

/// One account: its balance, its details, the actions on it, and every entry with the balance after it. Money in,
/// transfers and adjustments can be cancelled here; payments are cancelled with the bill or payment they belong to.
class AccountDetailScreen extends ConsumerStatefulWidget {
  const AccountDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<AccountDetailScreen> createState() => _AccountDetailScreenState();
}

class _AccountDetailScreenState extends ConsumerState<AccountDetailScreen> {
  var _pages = 1;
  var _busy = false;
  ApiException? _failure;
  final _keys = <String, String>{};

  Future<void> _cancel(StatementEntry entry) async {
    final sure = await confirm(
      context,
      title: 'Cancel this entry?',
      body:
          '${entry.label} of ${formatMoney(entry.amount)} on ${formatDate(entry.date)} is reversed. The original entry stays in the history.',
      action: 'Cancel entry',
      dismiss: 'Keep it',
    );
    if (!sure || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await ref
          .read(accountsApiProvider)
          .cancel(entry.transactionId, _keys.putIfAbsent(entry.transactionId, newRequestKey));
      if (!mounted) return;
      await accountsChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Entry cancelled')));
    } on ApiException catch (error) {
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final value = ref.watch(accountProvider(widget.id));
    final account = value.value?.data;
    final text = Theme.of(context).textTheme;
    final statements = account == null
        ? const <AsyncValue<CacheSnapshot<Statement>>>[]
        : [
            for (var p = 1; p <= _pages; p++)
              ref.watch(statementProvider((id: widget.id, from: account.openingDate, to: ReportRange.today, page: p))),
          ];
    final entries = [for (final s in statements) ...?s.value?.data.items];
    final total = statements.isEmpty ? 0 : statements.first.value?.data.total ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(account?.name ?? 'Account')),
      body: CachedDataView<FinanceAccount>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(accountProvider(widget.id));
          ref.invalidate(statementProvider);
        },
        builder: (context, a) {
          final can = online && !_busy;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Balance', style: text.labelMedium),
                    Text(formatMoney(a.balance), style: text.headlineMedium),
                    const SizedBox(height: 4),
                    Text([a.typeLabel, ?a.institutionName, ?a.accountReference].join(' · '), style: text.bodyMedium),
                    Text(
                      'Opened ${formatDate(a.openingDate)} with ${formatMoney(a.openingBalance)}',
                      style: text.bodySmall,
                    ),
                    if (!a.isActive)
                      Text(
                        'Switched off: not offered for new payments.',
                        style: text.bodySmall?.copyWith(color: AppColors.warning),
                      ),
                    if (a.notes != null) Text(a.notes!, style: text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (!online) const OfflineNote(),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: 'Add money',
                      onPressed: can && a.isActive ? () => context.push('/accounts/money-in?accountId=${a.id}') : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppButton.secondary(
                      label: 'Transfer',
                      onPressed: can && a.isActive ? () => context.push('/accounts/transfer?from=${a.id}') : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: AppButton.secondary(
                      label: 'Adjust balance',
                      onPressed: can && a.isActive ? () => context.push('/accounts/adjust?accountId=${a.id}') : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppButton.secondary(
                      label: 'Edit',
                      onPressed: can ? () => context.push('/accounts/${a.id}/edit') : null,
                    ),
                  ),
                ],
              ),
              if (_failure != null) ...[
                const SizedBox(height: 12),
                Text(_failure!.message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 16),
              Text('Entries', style: text.titleMedium),
              const SizedBox(height: 8),
              if (entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No entries yet.', textAlign: TextAlign.center),
                ),
              for (final e in entries) ...[
                AppCard(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.label, style: text.titleSmall),
                            Text('${formatDate(e.date)} · ${e.number}', style: text.bodySmall),
                            if ((e.description ?? e.source) != null)
                              Text((e.description ?? e.source)!, style: text.bodySmall),
                            if (e.canCancel)
                              TextButton(
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(0, 32),
                                  alignment: Alignment.centerLeft,
                                ),
                                onPressed: can ? () => _cancel(e) : null,
                                child: const Text('Cancel entry'),
                              ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${e.isMoneyIn ? '+' : '−'}${formatMoney(e.amount)}',
                            style: text.titleSmall?.copyWith(color: e.isMoneyIn ? AppColors.success : AppColors.danger),
                          ),
                          Text('Balance ${formatMoney(e.balance)}', style: text.labelSmall),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (entries.length < total)
                AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
            ],
          );
        },
      ),
    );
  }
}
