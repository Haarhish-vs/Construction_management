import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../plots/form_widgets.dart';
import '../plots/plot_providers.dart';
import 'labour_models.dart';
import 'labour_providers.dart';
import 'labour_widgets.dart';

/// Adds a worker, or edits the one with [id]. Nothing is deleted: a worker is switched off instead. [plotId] starts a
/// new worker on that plot. A worker keeps their plot once they have attendance.
class WorkerFormScreen extends ConsumerWidget {
  const WorkerFormScreen({super.key, this.id, this.plotId});

  final String? id;
  final String? plotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Add worker' : 'Edit worker')),
      body: body,
    );
    if (id == null) return page(_Form(startPlot: plotId));
    final value = ref.watch(workerProvider(id!));
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    final worker = value.value?.data;
    if (worker != null) return page(_Form(before: worker));
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(workerProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before, this.startPlot});

  final Worker? before;
  final String? startPlot;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final Worker? _before = widget.before;
  late final _name = TextEditingController(text: _before?.name);
  late final _phone = TextEditingController(text: _before?.phone);
  late final _address = TextEditingController(text: _before?.address);
  late final _skill = TextEditingController(text: _before?.skill);
  late final _wage = TextEditingController(text: _before == null || _before.hasNoRate ? '' : _before.dailyWage);
  late final _notes = TextEditingController(text: _before?.notes);
  late String? _plot = _before?.plotId ?? widget.startPlot;
  late String? _plotName = _before?.plotName;
  late String? _joined = _before?.joiningDate;
  late var _active = _before?.isActive ?? true;
  var _plotMissing = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _address, _skill, _wage, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  static String? _phoneError(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return null;
    return RegExp(r'^\+?\d{7,15}$').hasMatch(text.replaceAll(RegExp(r'[\s()-]'), ''))
        ? null
        : 'Enter a phone number of 7 to 15 digits';
  }

  Future<void> _choosePlot() async {
    final choice = await pickLabourPlot(context, ref, includeAll: false);
    if (choice?.id == null) return;
    setState(() {
      failure = null;
      _plotMissing = false;
      _plot = choice!.id;
      _plotName = choice.name;
    });
  }

  void _save() => send(() async {
    if (_plot == null) {
      setState(() => _plotMissing = true);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final before = _before;
    final body = <String, Object?>{
      'name': _name.text.trim(),
      'phone': _phone.text.trim(),
      'address': _address.text.trim(),
      'skill': _skill.text.trim(),
      'dailyWage': amountText(_wage.text) ?? '0',
      'joiningDate': _joined,
      'notes': _notes.text.trim(),
      'plotId': _plot,
      'isActive': ?(before == null ? null : _active),
    };
    final api = ref.read(labourApiProvider);
    final saved = before == null ? await api.createWorker(body) : await api.updateWorker(before.id, body);
    if (!mounted) return;
    await labourChanged(ref);
    messenger.showSnackBar(const SnackBar(content: Text('Worker saved')));
    if (mounted) context.go('/parties/labour/workers/${Worker.fromJson(saved).id}');
  });

  @override
  Widget build(BuildContext context) {
    final before = _before;
    final plotLocked = before != null && before.hasAttendance;
    final plotLabel = _plot == null
        ? 'Choose the plot'
        : (_plotName ?? ref.watch(plotProvider(_plot!)).value?.data.plot.name ?? 'This plot');
    return formBody(
      [
        AppTextField(label: 'Name', controller: _name, validator: required, textInputAction: TextInputAction.next),
        AppTextField(
          label: 'Phone (optional)',
          controller: _phone,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          validator: _phoneError,
        ),
        AppTextField(
          label: 'Skill, such as Mason (optional)',
          controller: _skill,
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          label: 'Usual daily wage (leave empty to type it each day)',
          controller: _wage,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: optionalAmount,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Plot', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: plotLocked ? null : _choosePlot, child: Text(plotLabel)),
            if (plotLocked)
              Text(
                'This worker already has attendance, so the plot cannot change. Add them again on the other plot.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (_plotMissing) Text('Choose a plot', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
        DateField(
          label: 'Joining date (optional)',
          value: _joined,
          noFuture: true,
          onChanged: (v) => setState(() => _joined = v),
        ),
        AppTextField(label: 'Address (optional)', controller: _address, maxLines: 2),
        AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 3),
        if (before != null)
          StatusChoice(
            label: 'Status',
            options: const {'active': 'Active', 'inactive': 'Inactive'},
            value: _active ? 'active' : 'inactive',
            onChanged: (value) => setState(() => _active = value == 'active'),
          ),
      ],
      saveLabel: 'Save worker',
      onSave: _save,
    );
  }
}
