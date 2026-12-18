import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/network/connection.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../customers/pickers.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../expenses/expense_pickers.dart';
import '../expenses/expense_widgets.dart';
import '../plots/plot_providers.dart';
import '../plots/plot_widgets.dart';
import 'diary_models.dart';
import 'diary_providers.dart';

/// Plots for the diary. A diary entry always belongs to a plot, so the company choice is left out.
Future<PlotChoice?> pickDiaryPlot(BuildContext context, WidgetRef ref, {required bool includeAll}) =>
    pickFrom<PlotChoice>(
      context,
      title: includeAll ? 'Filter by plot' : 'Choose the plot',
      find: (search) async => [
        for (final choice in await findPlotChoices(ref, search, includeAll: includeAll))
          if (choice.id != 'general') choice.id == null ? const PlotChoice(null, 'All plots', 'Every plot') : choice,
      ],
      name: (choice) => choice.name,
      detail: (choice) => choice.detail,
    );

String groupTitle(String date) => DateFormat('EEEE, d MMMM y').format(DateTime.parse(date));

/// The construction diary, newest day first and grouped by day, for every plot or for one ([plotId]). It can be narrowed
/// to today, this month or any dates, to a plot, and by text.
class DiaryScreen extends ConsumerStatefulWidget {
  const DiaryScreen({super.key, this.plotId});

  final String? plotId;

  @override
  ConsumerState<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends ConsumerState<DiaryScreen> {
  Timer? _typing;
  late String? _plotId = widget.plotId;
  String? _plotName;
  var _search = '';
  var _period = Period.all;
  String? _from, _to;
  var _pages = 1;

  DiaryQuery get _query => (search: _search, plotId: _plotId, from: _from, to: _to);

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(diaryProvider);
  }

  Future<void> _choosePlot() async {
    final choice = await pickDiaryPlot(context, ref, includeAll: true);
    if (choice == null || !mounted) return;
    setState(() {
      _plotId = choice.id;
      _plotName = choice.id == null ? null : choice.name;
      _pages = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(diaryProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final v in values) ...?v.value?.data.items];
    final total = first.value?.data.total ?? 0;
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    final today = isoDate(DateTime.now());
    final fixed = widget.plotId != null;
    final plotName = _plotId == null ? null : (_plotName ?? ref.watch(plotProvider(_plotId!)).value?.data.plot.name);
    final filtered = _search.isNotEmpty || _period != Period.all || (!fixed && _plotId != null);

    return Scaffold(
      appBar: AppBar(title: Text(fixed && plotName != null ? 'Diary · $plotName' : 'Construction diary')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PeriodBar(
            period: _period,
            today: today,
            from: _from,
            to: _to,
            onChanged: (period, from, to) {
              final range = rangeOf(period, today, from: from, to: to);
              setState(() {
                _period = period;
                _from = range.from;
                _to = range.to;
                _pages = 1;
              });
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: TextField(
              onChanged: (value) {
                _typing?.cancel();
                _typing = Timer(const Duration(milliseconds: 400), () {
                  setState(() {
                    _search = value.trim();
                    _pages = 1;
                  });
                });
              },
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(hintText: 'Search the diary', prefixIcon: Icon(Icons.search)),
            ),
          ),
          if (!fixed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  label: Text(plotName == null ? 'All plots' : 'Plot: $plotName'),
                  onPressed: _choosePlot,
                  onDeleted: _plotId == null
                      ? null
                      : () => setState(() {
                          _plotId = null;
                          _pages = 1;
                        }),
                ),
              ),
            ),
          Expanded(
            child: CachedDataView<DiaryList>(
              value: first,
              online: online,
              onRefresh: _refresh,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        filtered ? 'No diary entries match.' : 'No diary entries yet. Add the first one.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (var i = 0; i < items.length; i++) ...[
                    if (i == 0 || items[i].date != items[i - 1].date)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 12, bottom: 8),
                        child: Text(groupTitle(items[i].date), style: text.titleSmall),
                      ),
                    DiaryCard(items[i], showPlot: !fixed),
                    const SizedBox(height: 8),
                  ],
                  if (last.hasError && !last.isLoading)
                    ErrorView(error: last.error!, onRetry: _refresh)
                  else if (last.value == null)
                    const AppLoader()
                  else if (items.length < total) ...[
                    Text('Showing ${items.length} of $total', textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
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
                AppButton(
                  label: 'Add diary entry',
                  onPressed: online
                      ? () => context.push('/diary/new${_plotId == null ? '' : '?plotId=$_plotId'}')
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One entry in a list: its heading and a short preview, with the plot when several plots are shown together.
class DiaryCard extends StatelessWidget {
  const DiaryCard(this.entry, {super.key, this.showPlot = true});

  final DiaryEntry entry;
  final bool showPlot;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final preview = entry.preview;
    return AppCard(
      onTap: () => context.push('/diary/${entry.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(entry.heading, style: text.titleSmall)),
              if (entry.hasIssues) const Icon(Icons.warning_amber_rounded, size: 18, semanticLabel: 'Has issues'),
            ],
          ),
          if (preview != null) Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodySmall),
          if (showPlot) Text(entry.plotName, style: text.labelMedium),
        ],
      ),
    );
  }
}
