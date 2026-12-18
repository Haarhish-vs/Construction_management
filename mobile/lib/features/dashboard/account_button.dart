import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/app_button.dart';
import '../auth/auth_controller.dart';

/// Who is signed in, and signing out.
class AccountButton extends ConsumerWidget {
  const AccountButton({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final auth = ref.read(authProvider);
    final email = auth is SignedIn ? auth.admin?.email : null;
    final leave = await showModalBottomSheet<bool>(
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
              AppButton.secondary(label: 'Sign out', onPressed: () => Navigator.pop(context, true)),
            ],
          ),
        ),
      ),
    );
    if (leave != true || !context.mounted) return;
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
