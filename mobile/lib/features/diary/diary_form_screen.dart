import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../plots/form_widgets.dart';
import '../plots/plot_providers.dart';
import 'diary_models.dart';
import 'diary_providers.dart';
import 'diary_screen.dart' show pickDiaryPlot;

/// Adds a diary entry, or edits the one with [id]. [plotId] starts a new entry on that plot. The plot of an existing
/// entry cannot change, and the date cannot be in the future.
class DiaryFormScreen extends ConsumerWidget {
  const DiaryFormScreen({super.key, this.id, this.plotId});

  final String? id;
  final String? plotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Add diary entry' : 'Edit diary entry')),
      body: body,
    );
    if (id == null) return page(_Form(startPlot: plotId));
    final value = ref.watch(diaryEntryProvider(id!));
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    final entry = value.value?.data;
    if (entry != null) return page(_Form(before: entry));
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(diaryEntryProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before, this.startPlot});

  final DiaryEntry? before;
  final String? startPlot;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final DiaryEntry? _before = widget.before;
  late String? _plot = _before?.plotId ?? widget.startPlot;
  late String? _plotName = _before?.plotName;
  late String _date = _before?.date ?? isoDate(DateTime.now());
  late final _title = TextEditingController(text: _before?.title);
  late final _work = TextEditingController(text: _before?.workCompleted);
  late final _issues = TextEditingController(text: _before?.issues);
  late final _next = TextEditingController(text: _before?.nextDayPlan);
  late final _notes = TextEditingController(text: _before?.notes);
  String? _problem;

  @override
  void dispose() {
    for (final c in [_title, _work, _issues, _next, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _empty => [_title, _work, _issues, _next, _notes].every((c) => c.text.trim().isEmpty);

  Future<void> _choosePlot() async {
    final choice = await pickDiaryPlot(context, ref, includeAll: false);
    if (choice?.id == null) return;
    setState(() {
      failure = null;
      _problem = null;
      _plot = choice!.id;
      _plotName = choice.name;
    });
  }

  void _save() {
    final problem = _plot == null
        ? 'Choose the plot'
        : _empty
        ? 'Write something: a title, the work done, issues, the plan for tomorrow or notes'
        : null;
    setState(() {
      _problem = problem;
      failure = null;
    });
    if (problem != null) return;
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final body = <String, Object?>{
        'date': _date,
        'title': _title.text.trim(),
        'workCompleted': _work.text.trim(),
        'issues': _issues.text.trim(),
        'nextDayPlan': _next.text.trim(),
        'notes': _notes.text.trim(),
      };
      final api = ref.read(diaryApiProvider);
      final before = _before;
      final saved = before == null ? await api.create({...body, 'plotId': _plot}) : await api.update(before.id, body);
      final id = DiaryEntry.fromJson(saved).id;
      if (!mounted) return;
      await diaryChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Diary entry saved')));
      if (!mounted) return;
      // An edit goes back to the entry that was open; a new entry opens its own page.
      before == null ? context.pushReplacement('/diary/$id') : context.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final plotLabel = _plot == null
        ? 'Choose the plot'
        : (_plotName ?? ref.watch(plotProvider(_plot!)).value?.data.plot.name ?? 'This plot');
    return formBody(
      [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Plot', style: text.labelLarge),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _before == null ? _choosePlot : null, child: Text(plotLabel)),
            if (_before != null) Text('The plot of an entry cannot be changed.', style: text.bodySmall),
          ],
        ),
        DateField(
          label: 'Date',
          value: _date,
          noFuture: true,
          clearable: false,
          onChanged: (value) => setState(() => _date = value ?? _date),
        ),
        AppTextField(label: 'Title (optional)', controller: _title, textInputAction: TextInputAction.next),
        AppTextField(label: 'Work completed (optional)', controller: _work, maxLines: 4),
        AppTextField(label: 'Issues (optional)', controller: _issues, maxLines: 3),
        AppTextField(label: 'Plan for the next day (optional)', controller: _next, maxLines: 3),
        AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 3),
        if (_problem != null) Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
      saveLabel: 'Save entry',
      onSave: _save,
    );
  }
}
