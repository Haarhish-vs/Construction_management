import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/error_view.dart';
import '../customers/pickers.dart';
import '../plots/plot_providers.dart';
import 'labour_models.dart';
import 'labour_providers.dart';

/// Moves workers who have no attendance yet to [plotId]. A worker who has been marked on a day keeps their plot:
/// they are added again on the other plot instead.
class AssignWorkersScreen extends ConsumerStatefulWidget {
  const AssignWorkersScreen({super.key, required this.plotId});

  final String plotId;

  @override
  ConsumerState<AssignWorkersScreen> createState() => _AssignWorkersScreenState();
}

class _AssignWorkersScreenState extends ConsumerState<AssignWorkersScreen> {
  Timer? _typing;
  var _search = '';
  String? _busy;
  ApiException? _failure;

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  Future<void> _assign(Worker worker, String plotName) async {
    final yes = await confirm(
      context,
      title: 'Assign ${worker.name}?',
      body: '${worker.name} moves from ${worker.plotName} to $plotName.',
      action: 'Assign',
    );
    if (!yes || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = worker.id;
      _failure = null;
    });
    try {
      await ref.read(labourApiProvider).updateWorker(worker.id, {'plotId': widget.plotId});
      if (!mounted) return;
      await labourChanged(ref);
      messenger.showSnackBar(SnackBar(content: Text('${worker.name} assigned to $plotName')));
    } on ApiException catch (error) {
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plotName = ref.watch(plotProvider(widget.plotId)).value?.data.plot.name ?? 'this plot';
    final found = ref.watch(movableWorkersProvider(_search));
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Assign a worker')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search name or skill', prefixIcon: Icon(Icons.search)),
              onChanged: (value) {
                _typing?.cancel();
                _typing = Timer(const Duration(milliseconds: 400), () => setState(() => _search = value.trim()));
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              'Only workers with no attendance yet can be moved. Others are added again on $plotName.',
              style: text.bodySmall,
            ),
          ),
          if (_failure != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_failure!.message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          Expanded(
            child: found.when(
              loading: () => const AppLoader(),
              error: (error, _) => Center(
                child: ErrorView(error: error, onRetry: () => ref.invalidate(movableWorkersProvider)),
              ),
              data: (workers) {
                final others = workers.where((w) => w.plotId != widget.plotId).toList();
                if (others.isEmpty) return const Center(child: Text('No workers can be moved.'));
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: [
                    for (final worker in others) ...[
                      AppCard(
                        onTap: _busy == null ? () => _assign(worker, plotName) : null,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(worker.name, style: text.titleSmall),
                                  Text(
                                    '${worker.plotName} · ${worker.skill ?? 'Worker'} · '
                                    '${worker.hasNoRate ? 'wage typed daily' : '${formatMoney(worker.dailyWage)} a day'}',
                                    style: text.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            if (_busy == worker.id)
                              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            else
                              const Icon(Icons.chevron_right),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
