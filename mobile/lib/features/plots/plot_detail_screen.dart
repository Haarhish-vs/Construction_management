import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import 'plot_models.dart';
import 'plot_providers.dart';
import 'plot_widgets.dart';

class PlotDetailScreen extends ConsumerWidget {
  const PlotDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(plotProvider(id));
    final online = ref.watch(isOnlineProvider);
    final plot = value.value?.data.plot;
    return Scaffold(
      appBar: AppBar(
        title: Text(plot?.name ?? 'Plot'),
        actions: [
          IconButton(
            tooltip: 'Edit plot',
            icon: const Icon(Icons.edit_outlined),
            onPressed: online && plot != null ? () => context.go('/plots/$id/edit') : null,
          ),
        ],
      ),
      body: CachedDataView<PlotDetail>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(plotProvider(id));
        },
        builder: (context, detail) => _Body(detail, online: online),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.detail, {required this.online});

  final PlotDetail detail;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final plot = detail.plot;
    Widget title(String label) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(label, style: text.titleMedium),
    );
    Widget card(List<Widget> children) => AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    Widget info(String label, String? value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(label, style: text.bodySmall)),
          Expanded(
            flex: 3,
            child: Text(value ?? 'Not set', textAlign: TextAlign.end, style: text.titleSmall),
          ),
        ],
      ),
    );
    final area = detail.areaValue;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        _SpentCard(detail),
        const SizedBox(height: 8),
        AppButton.secondary(
          label: 'Expenses of this plot',
          onPressed: () => context.push('/plots/${detail.plot.id}/expenses'),
        ),
        const SizedBox(height: 8),
        AppButton.secondary(
          label: 'Labour of this plot',
          onPressed: () => context.push('/plots/${detail.plot.id}/labour'),
        ),
        const SizedBox(height: 8),
        AppButton.secondary(
          label: 'Diary of this plot',
          onPressed: () => context.push('/plots/${detail.plot.id}/diary'),
        ),
        const SizedBox(height: 8),
        AppButton.secondary(
          label: 'Schedules of this plot',
          onPressed: () => context.push('/plots/${detail.plot.id}/schedules'),
        ),
        title('Spending by category'),
        card([
          if (detail.categories.isEmpty) const Text('Nothing spent on this plot yet.'),
          for (final category in detail.categories)
            info(category['name'] as String, formatMoney(category['amount'] as String)),
        ]),
        title('Plot information'),
        card([
          info('Status', plotStatuses[plot.status]),
          info('Owner', plot.owner.name),
          info('Phone', plot.owner.phone),
          info('Address', plot.location),
          // "2400.000" reads as 2400.
          info('Area', area == null ? null : '${area.replaceFirst(RegExp(r'\.?0+$'), '')} ${detail.areaUnit ?? ''}'),
          info('Construction budget', plot.constructionBudget == '0.00' ? null : formatMoney(plot.constructionBudget)),
          info('Final estimate', plot.finalEstimate == null ? null : formatMoney(plot.finalEstimate!)),
          if (detail.notes != null) info('Notes', detail.notes),
        ]),
        title('Construction project'),
        if (detail.project case final project?) ..._project(context, project) else _noProject(context),
        if (!online) ...[const SizedBox(height: 12), const OfflineNote()],
      ],
    );
  }

  Widget _noProject(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('No construction project yet.'),
        if (detail.plot.status == 'cancelled')
          const Text('A cancelled plot cannot be given a project.')
        else ...[
          const SizedBox(height: 12),
          AppButton(
            label: 'Add project',
            onPressed: online ? () => context.go('/plots/${detail.plot.id}/project') : null,
          ),
        ],
      ],
    ),
  );

  List<Widget> _project(BuildContext context, Project project) {
    final text = Theme.of(context).textTheme;
    final dates = [
      if (project.startDate != null) 'Started ${formatDate(project.startDate!)}',
      if (project.expectedCompletionDate != null) 'Expected ${formatDate(project.expectedCompletionDate!)}',
      if (project.actualCompletionDate != null) 'Completed ${formatDate(project.actualCompletionDate!)}',
    ];
    final percent = project.progressPercent;
    final base = '/plots/${detail.plot.id}';
    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(project.name, style: text.titleMedium)),
                StatusPill(project.status, projectStatuses),
              ],
            ),
            if (project.description != null) Text(project.description!),
            if (dates.isNotEmpty) Text(dates.join(' · '), style: text.bodySmall),
            const SizedBox(height: 12),
            if (percent == null)
              const Text('No stages yet. Progress is the average of the stages.')
            else ...[
              Text('Progress $percent%', style: text.titleSmall),
              const SizedBox(height: 4),
              ProgressLine(percent),
            ],
            if (project.notes != null) ...[const SizedBox(height: 8), Text(project.notes!, style: text.bodySmall)],
            const SizedBox(height: 12),
            AppButton.secondary(label: 'Edit project', onPressed: online ? () => context.go('$base/project') : null),
          ],
        ),
      ),
      const SizedBox(height: 8),
      AppCard(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final stage in project.stages)
              ListTile(
                title: Text(stage.title, style: text.titleSmall),
                subtitle: Text(
                  [
                    stageStatuses[stage.status],
                    if (stage.status != 'cancelled') '${stage.progressPercent}%',
                    if (stage.plannedEndDate != null) 'due ${formatDate(stage.plannedEndDate!)}',
                  ].join(' · '),
                ),
                trailing: online ? const Icon(Icons.chevron_right) : null,
                onTap: online ? () => context.go('$base/stage/${stage.id}') : null,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AppButton.secondary(
                label: 'Add stage',
                onPressed: online ? () => context.go('$base/stage') : null,
              ),
            ),
          ],
        ),
      ),
    ];
  }
}

/// The navy card: what has been spent, against the budget.
class _SpentCard extends StatelessWidget {
  const _SpentCard(this.detail);

  final PlotDetail detail;

  @override
  Widget build(BuildContext context) {
    TextStyle style(double size, Color color, [FontWeight weight = FontWeight.w700]) =>
        AppFonts.style(AppFonts.heading, size, weight, color);
    final muted = style(13, AppColors.mutedOnNavy, FontWeight.w500);
    final left = detail.budgetLeft;
    final over = left != null && left.startsWith('-');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.navySecondary,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Total spent', style: muted),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(formatMoney(detail.plot.spent), style: style(34, AppColors.goldLight)),
          ),
          if (left == null)
            Text('No budget set', style: muted)
          else ...[
            Text('Budget ${formatMoney(detail.plot.constructionBudget)}', style: muted),
            Text(
              over ? 'Over budget by ${formatMoney(left.substring(1))}' : 'Left ${formatMoney(left)}',
              style: style(18, over ? AppColors.gold : AppColors.surface),
            ),
            const SizedBox(height: 8),
            ProgressLine(detail.budgetUsedPercent!),
            const SizedBox(height: 4),
            Text('${detail.budgetUsedPercent}% of the budget used', style: muted),
          ],
        ],
      ),
    );
  }
}
