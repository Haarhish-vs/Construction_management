import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/errors/api_exception.dart';
import '../../core/theme/app_colors.dart';

String formatDate(String date) => DateFormat('d MMM yyyy').format(DateTime.parse(date));

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, this.labels, {super.key});

  final String status;
  final Map<String, String> labels;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'active' || 'in_progress' => AppColors.success,
      'on_hold' => AppColors.warning,
      'cancelled' => AppColors.danger,
      _ => AppColors.muted,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(labels[status] ?? status, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
    );
  }
}

class ProgressLine extends StatelessWidget {
  const ProgressLine(this.percent, {super.key, this.color});

  final int percent;
  final Color? color;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: percent.clamp(0, 100) / 100,
    minHeight: 8,
    color: color,
    borderRadius: BorderRadius.circular(4),
  );
}

/// Says why changes cannot be made just now.
class OfflineNote extends StatelessWidget {
  const OfflineNote({super.key});

  @override
  Widget build(BuildContext context) => Text(
    'Connect to the internet to make changes.',
    textAlign: TextAlign.center,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.warning),
  );
}

/// The server's refusal, with each field it named.
class FormError extends StatelessWidget {
  const FormError(this.error, {super.key});

  final ApiException error;

  static const _fields = {
    'name': 'Name',
    'ownerName': 'Owner name',
    'ownerPhone': 'Owner phone',
    'areaValue': 'Area',
    'areaUnit': 'Area unit',
    'constructionBudget': 'Construction budget',
    'finalEstimate': 'Final estimate',
    'startDate': 'Start date',
    'expectedCompletionDate': 'Expected completion',
    'actualCompletionDate': 'Completed on',
    'plannedEndDate': 'Planned end',
    'actualEndDate': 'Actual end',
    'actualStartDate': 'Actual start',
    'progressPercent': 'Progress',
  };

  @override
  Widget build(BuildContext context) {
    final lines = error.details.isEmpty
        ? [error.message]
        : [
            for (final detail in error.details)
              '${_fields[detail.field.split('.').last] ?? detail.field.split('.').last} ${detail.message}',
          ];
    return Text(lines.join('\n'), style: const TextStyle(color: AppColors.danger));
  }
}
