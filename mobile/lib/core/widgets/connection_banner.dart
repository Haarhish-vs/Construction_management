import 'package:flutter/material.dart';

import '../network/connection.dart';
import '../theme/app_colors.dart';

/// Shown on every tab while the server cannot be reached.
class ConnectionBanner extends StatelessWidget {
  const ConnectionBanner({super.key, required this.status, required this.onRetry});

  final ConnectionStatus status;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final reason = switch (status) {
      ConnectionStatus.noNetwork => 'No internet connection.',
      ConnectionStatus.serverUnreachable => 'Cannot reach the server.',
      _ => null,
    };
    if (reason == null) return const SizedBox.shrink();
    return Material(
      color: AppColors.warning,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            const Icon(Icons.cloud_off, color: AppColors.surface),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '$reason Offline: saved data is view only.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.surface),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: AppColors.surface),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
