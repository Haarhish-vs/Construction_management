import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import '../customers/pickers.dart';
import '../plots/plot_widgets.dart';
import 'diary_models.dart';
import 'diary_providers.dart';
import 'diary_screen.dart' show groupTitle;

/// One diary entry in full. It can be edited or deleted: a diary entry is plain text with no money behind it.
class DiaryDetailScreen extends ConsumerStatefulWidget {
  const DiaryDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<DiaryDetailScreen> createState() => _DiaryDetailScreenState();
}

class _DiaryDetailScreenState extends ConsumerState<DiaryDetailScreen> {
  var _busy = false;
  ApiException? _failure;

  Future<void> _delete() async {
    final sure = await confirm(
      context,
      title: 'Delete this entry?',
      body: 'The diary entry is removed for good. This cannot be undone.',
      action: 'Delete',
      dismiss: 'Keep entry',
    );
    if (!sure || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await ref.read(diaryApiProvider).delete(widget.id);
      if (!mounted) return;
      await diaryChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Entry deleted')));
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/diary');
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(diaryEntryProvider(widget.id));
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Diary entry')),
      body: CachedDataView<DiaryEntry>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(diaryEntryProvider(widget.id));
        },
        builder: (context, entry) {
          Widget section(String label, String? body) => body == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(label, style: text.labelLarge),
                        const SizedBox(height: 4),
                        Text(body),
                      ],
                    ),
                  ),
                );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(entry.title ?? groupTitle(entry.date), style: text.titleMedium),
                    const SizedBox(height: 4),
                    Text(groupTitle(entry.date), style: text.bodySmall),
                    InkWell(
                      onTap: () => context.push('/plots/${entry.plotId}'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text('Plot: ${entry.plotName}', style: text.titleSmall),
                      ),
                    ),
                    Text('Added ${formatSyncTime(entry.createdAt)}', style: text.labelSmall),
                    if (entry.updatedAt.difference(entry.createdAt).inSeconds > 1)
                      Text('Edited ${formatSyncTime(entry.updatedAt)}', style: text.labelSmall),
                  ],
                ),
              ),
              section('Work completed', entry.workCompleted),
              section('Issues', entry.issues),
              section('Plan for the next day', entry.nextDayPlan),
              section('Notes', entry.notes),
              if (_failure != null) ...[
                const SizedBox(height: 12),
                Text(_failure!.message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 16),
              if (!online) const OfflineNote(),
              AppButton(label: 'Edit entry', onPressed: online ? () => context.push('/diary/${entry.id}/edit') : null),
              const SizedBox(height: 8),
              AppButton.secondary(label: 'Delete entry', loading: _busy, onPressed: online && !_busy ? _delete : null),
            ],
          );
        },
      ),
    );
  }
}
