import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import '../plots/plot_widgets.dart';
import 'account_models.dart';
import 'account_providers.dart';

/// "No accounts yet", with a way to add one, shown where a form needs an account to pay from.
class NoAccountsNote extends StatelessWidget {
  const NoAccountsNote({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Expanded(child: Text('There is no account to pay from yet.', style: Theme.of(context).textTheme.bodySmall)),
        TextButton(onPressed: () => context.push('/accounts/new'), child: const Text('Add an account')),
      ],
    ),
  );
}

/// Every cash, bank and UPI account with its balance from the ledger, and the way to add money, move it between accounts
/// and correct a balance.
class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  var _status = 'all';

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final value = ref.watch(accountsProvider(_status));
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (key, label) in [('all', 'All'), ('active', 'Active'), ('inactive', 'Switched off')])
                  ChoiceChip(
                    label: Text(label),
                    selected: _status == key,
                    onSelected: (_) => setState(() => _status = key),
                  ),
              ],
            ),
          ),
          Expanded(
            child: CachedDataView<AccountList>(
              value: value,
              online: online,
              onRefresh: () {
                ref.read(connectionProvider.notifier).check();
                ref.invalidate(accountsProvider);
              },
              builder: (context, data) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total balance', style: text.labelMedium),
                        const SizedBox(height: 4),
                        Text(formatMoney(data.balance), style: text.headlineSmall),
                        Text(
                          'Every account, from the ledger. Moving money between accounts changes no total.',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (data.items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No accounts yet. Add your cash or bank account to start paying from it.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final a in data.items) ...[
                    AppCard(
                      onTap: () => context.push('/accounts/${a.id}'),
                      child: Row(
                        children: [
                          Icon(a.type == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.name, style: text.titleSmall),
                                Text(
                                  [a.typeLabel, ?a.institutionName, if (!a.isActive) 'Switched off'].join(' · '),
                                  style: text.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Text(
                            formatMoney(a.balance),
                            style: text.titleSmall?.copyWith(color: a.isActive ? null : AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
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
                AppButton(label: 'Add account', onPressed: online ? () => context.push('/accounts/new') : null),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: AppButton.secondary(
                        label: 'Add money',
                        onPressed: online ? () => context.push('/accounts/money-in') : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppButton.secondary(
                        label: 'Transfer',
                        onPressed: online ? () => context.push('/accounts/transfer') : null,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
