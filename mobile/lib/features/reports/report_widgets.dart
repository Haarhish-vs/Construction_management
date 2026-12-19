import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/reminder_notifier.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_card.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../expenses/expense_widgets.dart';
import '../schedules/schedule_widgets.dart';

/// The dates of a report: everything, today, this month or two chosen days, on the India calendar.
class ReportRange {
  const ReportRange({this.period = Period.all, this.from, this.to});

  final Period period;
  final String? from, to;

  static String get today => isoDate(nowInIndia());

  /// The first and last day to ask for; null leaves that end open.
  ({String? from, String? to}) get dates => rangeOf(period, today, from: from, to: to);
}

/// The period bar and, when [showPlot], a plot filter ("All plots", "General (no plot)" or one plot).
class ReportFilters extends ConsumerWidget {
  const ReportFilters({
    super.key,
    required this.range,
    required this.onRange,
    this.showPlot = false,
    this.plotId,
    this.plotName,
    this.onPlot,
  });

  final ReportRange range;
  final ValueChanged<ReportRange> onRange;
  final bool showPlot;
  final String? plotId, plotName;
  final void Function(String? id, String? name)? onPlot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = plotId == null
        ? 'All plots'
        : plotId == 'general'
        ? 'General (no plot)'
        : 'Plot: ${plotName ?? 'chosen'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PeriodBar(
          period: range.period,
          today: ReportRange.today,
          from: range.from,
          to: range.to,
          onChanged: (period, from, to) => onRange(ReportRange(period: period, from: from, to: to)),
        ),
        if (showPlot)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: InputChip(
              label: Text(label),
              onPressed: () async {
                final choice = await pickSchedulePlot(context, ref, includeAll: true);
                if (choice != null) onPlot?.call(choice.id, choice.id == null ? null : choice.name);
              },
              onDeleted: plotId == null ? null : () => onPlot?.call(null, null),
            ),
          ),
      ],
    );
  }
}

/// A big figure with a caption, for the top of a report.
class ReportFigure extends StatelessWidget {
  const ReportFigure(this.label, this.value, {super.key, this.note, this.color});

  final String label, value;
  final String? note;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: text.labelMedium),
            const SizedBox(height: 4),
            Text(value, style: text.titleMedium?.copyWith(color: color)),
            if (note != null) Text(note!, style: text.labelSmall),
          ],
        ),
      ),
    );
  }
}

/// Figures side by side, two or three to a row.
class ReportFigures extends StatelessWidget {
  const ReportFigures(this.figures, {super.key});

  final List<ReportFigure> figures;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    // Cards in a row are as tall as the tallest, whatever their captions wrap to.
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final f in figures) ...[f, if (f != figures.last) const SizedBox(width: 8)],
        ],
      ),
    ),
  );
}

/// A heading over a block of a report.
class ReportHeading extends StatelessWidget {
  const ReportHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// A detailed table: a navy header, rows, and an optional total row. The first column is the name; the rest are
/// figures, right-aligned. A row can be tapped. Scrolls sideways when the columns do not fit.
class ReportTable extends StatelessWidget {
  const ReportTable({
    super.key,
    required this.headers,
    required this.rows,
    this.totals,
    this.onRowTap,
    this.empty = 'Nothing to show for these dates.',
    this.firstWidth = 140,
    this.cellWidth = 92,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final List<String>? totals;
  final void Function(int index)? onRowTap;
  final String empty;
  final double firstWidth, cellWidth;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget line(List<String> cells, {TextStyle? style, Color? color, VoidCallback? onTap}) => InkWell(
      onTap: onTap,
      child: Container(
        color: color,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < cells.length; i++)
              SizedBox(
                width: i == 0 ? firstWidth : cellWidth,
                child: Text(cells[i], style: style, textAlign: i == 0 ? TextAlign.left : TextAlign.right),
              ),
          ],
        ),
      ),
    );
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: Text(empty, textAlign: TextAlign.center)),
      );
    }
    final width = firstWidth + cellWidth * (headers.length - 1) + 24;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: Column(
              children: [
                line(
                  headers,
                  style: text.labelMedium?.copyWith(color: Colors.white),
                  color: AppColors.navy,
                ),
                for (var i = 0; i < rows.length; i++) ...[
                  line(rows[i], style: text.bodyMedium, onTap: onRowTap == null ? null : () => onRowTap!(i)),
                  const Divider(height: 1),
                ],
                if (totals != null) line(totals!, style: text.titleSmall, color: AppColors.goldLight),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String rupees(String amount) => formatMoney(amount);

/// "Mon 15 Dec" style names for a day or a month key of a series.
String periodName(String period) {
  final parts = period.split('-');
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  if (parts.length == 2) return '${months[int.parse(parts[1]) - 1]} ${parts[0]}';
  return '${parts[2]} ${months[int.parse(parts[1]) - 1]} ${parts[0]}';
}
