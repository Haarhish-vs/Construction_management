import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';

/// Placeholder home showing the connection and the saved data. The dashboard replaces it later.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(connectionProvider);
    final lastSync = ref.watch(lastSyncProvider);
    final config = ref.watch(appConfigProvider);
    final text = Theme.of(context).textTheme;
    void retry() => ref.read(connectionProvider.notifier).check();

    return Scaffold(
      appBar: AppBar(title: const Text('RD Construction')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Server connection', style: text.titleMedium),
                const SizedBox(height: 4),
                Text(config.apiBaseUrl, style: text.bodySmall),
                const SizedBox(height: 16),
                switch (status) {
                  ConnectionStatus.checking => const AppLoader(label: 'Checking the server'),
                  ConnectionStatus.online => Row(
                    children: [
                      const Icon(Icons.check_circle, color: AppColors.success),
                      const SizedBox(width: 8),
                      const Expanded(child: Text('Server and database are reachable')),
                      IconButton(onPressed: retry, icon: const Icon(Icons.refresh), tooltip: 'Check again'),
                    ],
                  ),
                  _ => Center(
                    child: ErrorView(
                      error: ApiException(
                        ApiFailure.network,
                        status == ConnectionStatus.noNetwork
                            ? 'This phone has no internet connection.'
                            : 'The server or its database is not answering.',
                      ),
                      onRetry: retry,
                    ),
                  ),
                },
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Saved on this phone', style: text.titleMedium),
                const SizedBox(height: 8),
                Text(switch (lastSync) {
                  AsyncData(value: final DateTime time) => 'Last synchronised ${formatSyncTime(time)}',
                  AsyncData() => 'Nothing has been saved yet.',
                  AsyncError() => 'Saved data could not be read.',
                  _ => 'Reading…',
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
