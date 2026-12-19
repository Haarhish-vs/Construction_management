import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/app_button.dart';
import '../auth/auth_controller.dart';

/// Who is signed in, and signing out.
class AccountButton extends ConsumerWidget {
  const AccountButton({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final auth = ref.read(authProvider);
    final email = auth is SignedIn ? auth.admin?.email : null;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Signed in', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(email ?? 'Not checked with the server yet'),
              const SizedBox(height: 16),
              const SizedBox(height: 4),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.category_outlined),
                title: const Text('Categories and materials'),
                subtitle: const Text('Master lists'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, 'catalog'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: const Text('Accounts'),
                subtitle: const Text('Cash, bank and UPI balances, money in, transfers'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, 'accounts'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_note_outlined),
                title: const Text('Schedules and reminders'),
                subtitle: const Text('Tasks, visits, inspections, due dates'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, 'schedules'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.menu_book_outlined),
                title: const Text('Construction diary'),
                subtitle: const Text('Daily notes for every plot'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, 'diary'),
              ),
              const SizedBox(height: 12),
              AppButton.secondary(label: 'Sign out', onPressed: () => Navigator.pop(context, 'signout')),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'catalog') {
      context.push('/catalog');
      return;
    }
    if (choice == 'accounts') {
      context.push('/accounts');
      return;
    }
    if (choice == 'schedules') {
      context.push('/schedules');
      return;
    }
    if (choice == 'diary') {
      context.push('/diary');
      return;
    }
    if (choice != 'signout') return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Data saved on this phone will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (sure == true) await ref.read(authProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'Account',
    icon: const Icon(Icons.account_circle_outlined),
    onPressed: () => _open(context, ref),
  );
}
