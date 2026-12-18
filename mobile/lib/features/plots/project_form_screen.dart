import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_text_field.dart';
import 'detail_loader.dart';
import 'form_widgets.dart';
import 'plot_models.dart';
import 'plot_providers.dart';

/// Adds the plot's construction project, or edits it.
class ProjectFormScreen extends StatelessWidget {
  const ProjectFormScreen({super.key, required this.plotId});

  final String plotId;

  @override
  Widget build(BuildContext context) =>
      PlotFormPage(plotId: plotId, title: 'Construction project', builder: (detail) => _Form(detail));
}

class _Form extends ConsumerStatefulWidget {
  const _Form(this.detail);

  final PlotDetail detail;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final Project? _before = widget.detail.project;
  late final _name = TextEditingController(text: _before?.name ?? '${widget.detail.plot.name} construction');
  late final _description = TextEditingController(text: _before?.description);
  late final _notes = TextEditingController(text: _before?.notes);
  late String? _start = _before?.startDate;
  late String? _expected = _before?.expectedCompletionDate;
  late String? _actual = _before?.actualCompletionDate;
  late String _status = _before?.status ?? 'not_started';

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() => send(() async {
    final body = {
      'name': _name.text.trim(),
      'description': _description.text.trim(),
      'startDate': _start,
      'expectedCompletionDate': _expected,
      // Only a completed project has this date; the server fills in today when it is left empty.
      if (_status == 'completed' && _actual != null) 'actualCompletionDate': _actual,
      'status': _status,
      'notes': _notes.text.trim(),
    };
    final api = ref.read(plotsApiProvider);
    final before = _before;
    if (before == null) {
      await api.createProject({...body, 'plotId': widget.detail.plot.id});
    } else {
      await api.updateProject(before.id, body);
    }
    if (!mounted) return;
    await plotsChanged(ref);
    if (mounted) context.go('/plots/${widget.detail.plot.id}');
  });

  @override
  Widget build(BuildContext context) => formBody(
    [
      Text('Plot: ${widget.detail.plot.name}', style: Theme.of(context).textTheme.titleMedium),
      AppTextField(label: 'Project name', controller: _name, validator: required),
      AppTextField(label: 'Description (optional)', controller: _description, maxLines: 2),
      StatusChoice(
        label: 'Project status',
        options: projectStatuses,
        value: _status,
        onChanged: (value) => setState(() => _status = value),
      ),
      DateField(label: 'Start date', value: _start, onChanged: (value) => setState(() => _start = value)),
      DateField(
        label: 'Expected completion',
        value: _expected,
        onChanged: (value) => setState(() => _expected = value),
      ),
      if (_status == 'completed')
        DateField(
          label: 'Completed on',
          value: _actual,
          noFuture: true,
          onChanged: (value) => setState(() => _actual = value),
        ),
      AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 3),
    ],
    saveLabel: 'Save project',
    onSave: _save,
  );
}
