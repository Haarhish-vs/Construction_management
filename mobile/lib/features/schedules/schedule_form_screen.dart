import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../plots/form_widgets.dart';
import '../plots/plot_providers.dart';
import 'schedule_models.dart';
import 'schedule_providers.dart';
import 'schedule_widgets.dart';
import 'supplier_reminder_form.dart';

/// Adds a schedule, or edits the one with [id]. [plotId] starts a new schedule on that plot. A supplier payment reminder
/// opened for editing shows its own, smaller form.
class ScheduleFormScreen extends ConsumerWidget {
  const ScheduleFormScreen({super.key, this.id, this.plotId, this.date});

  final String? id;
  final String? plotId;
  final String? date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Add schedule' : 'Edit schedule')),
      body: body,
    );
    if (id == null) return page(_Form(startPlot: plotId, startDate: date));
    final value = ref.watch(scheduleProvider(id!));
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    final item = value.value?.data;
    if (item != null) {
      return item.isSupplier
          ? Scaffold(
              appBar: AppBar(title: const Text('Edit supplier reminder')),
              body: SupplierReminderForm(before: item),
            )
          : page(_Form(before: item));
    }
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(scheduleProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before, this.startPlot, this.startDate});

  final ScheduleItem? before;
  final String? startPlot, startDate;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final ScheduleItem? _before = widget.before;
  late final _title = TextEditingController(text: _before?.title);
  late final _description = TextEditingController(text: _before?.description);
  late String _kind = _before?.kind ?? 'task';
  late String? _plot = _before?.plotId ?? widget.startPlot;
  late String? _plotName = _before?.plotName;
  late String _date = _before?.dueDate ?? widget.startDate ?? isoDate(DateTime.now());
  late String? _time = _before?.dueTime;
  late String _priority = _before?.priority ?? 'normal';
  late String _repeat = _before?.recurrence ?? 'none';
  late String? _until = _before?.recurrenceUntil;
  late int _lead = _before?.remindBeforeMinutes ?? 0;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _choosePlot() async {
    final choice = await pickSchedulePlot(context, ref, includeAll: false);
    if (choice == null) return;
    setState(() {
      failure = null;
      _plot = choice.id == 'general' ? null : choice.id;
      _plotName = choice.id == 'general' ? null : choice.name;
    });
  }

  void _save() {
    setState(() => failure = null);
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final body = <String, Object?>{
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'kind': _kind,
        'plotId': _plot,
        'dueDate': _date,
        'dueTime': _time,
        'priority': _priority,
        'recurrence': _repeat,
        'recurrenceUntil': _repeat == 'none' ? null : _until,
        'remindBeforeMinutes': _lead,
      };
      final api = ref.read(schedulesApiProvider);
      final before = _before;
      final saved = before == null ? await api.create(body) : await api.update(before.id, body);
      final id = ScheduleItem.fromJson(saved).id;
      if (!mounted) return;
      await schedulesChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Schedule saved')));
      if (!mounted) return;
      // An edit goes back to the schedule that was open; a new one opens its own page.
      before == null ? context.pushReplacement('/schedules/$id') : context.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final plotLabel = _plot == null
        ? 'General (no plot)'
        : (_plotName ?? ref.watch(plotProvider(_plot!)).value?.data.plot.name ?? 'This plot');
    return formBody(
      [
        AppTextField(label: 'Title', controller: _title, validator: required, textInputAction: TextInputAction.next),
        StatusChoice(
          label: 'Kind',
          options: {for (final k in scheduleKinds) k: kindLabels[k]!},
          value: _kind,
          onChanged: (value) => setState(() => _kind = value),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Plot', style: text.labelLarge),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _choosePlot, child: Text(plotLabel)),
          ],
        ),
        DateField(
          label: 'Date',
          value: _date,
          noPast: true,
          clearable: false,
          onChanged: (value) => setState(() => _date = value ?? _date),
        ),
        TimeField(
          label: 'Time (leave empty for all day)',
          value: _time,
          onChanged: (value) => setState(() => _time = value),
        ),
        StatusChoice(
          label: 'Priority',
          options: priorityLabels,
          value: _priority,
          onChanged: (value) => setState(() => _priority = value),
        ),
        StatusChoice(
          label: 'Repeat',
          options: repeatLabels,
          value: _repeat,
          onChanged: (value) => setState(() => _repeat = value),
        ),
        if (_repeat != 'none')
          DateField(
            label: 'Repeat until (optional)',
            value: _until,
            noPast: true,
            onChanged: (value) => setState(() => _until = value),
          ),
        StatusChoice(
          label: 'Remind me',
          options: {for (final MapEntry(:key, value: name) in leadChoices.entries) '$key': name},
          value: '$_lead',
          onChanged: (value) => setState(() => _lead = int.parse(value)),
        ),
        AppTextField(label: 'Notes (optional)', controller: _description, maxLines: 3),
      ],
      saveLabel: 'Save schedule',
      onSave: _save,
    );
  }
}
