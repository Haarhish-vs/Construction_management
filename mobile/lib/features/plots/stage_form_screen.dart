import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_text_field.dart';
import 'detail_loader.dart';
import 'form_widgets.dart';
import 'plot_models.dart';
import 'plot_providers.dart';

/// Adds a construction stage to the plot's project, or edits the one with [stageId].
class StageFormScreen extends StatelessWidget {
  const StageFormScreen({super.key, required this.plotId, this.stageId});

  final String plotId;
  final String? stageId;

  @override
  Widget build(BuildContext context) => PlotFormPage(
    plotId: plotId,
    title: stageId == null ? 'Add stage' : 'Edit stage',
    builder: (detail) {
      final project = detail.project;
      final stage = project?.stages.where((s) => s.id == stageId).firstOrNull;
      if (project == null || (stageId != null && stage == null)) {
        return const Center(child: Text('This stage is not there any more.'));
      }
      return _Form(plotId: plotId, projectId: project.id, stage: stage);
    },
  );
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.plotId, required this.projectId, this.stage});

  final String plotId;
  final String projectId;
  final Stage? stage;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final Stage? _before = widget.stage;
  late final _title = TextEditingController(text: _before?.title);
  late final _progress = TextEditingController(text: '${_before?.progressPercent ?? 0}');
  late final _notes = TextEditingController(text: _before?.notes);
  late String? _plannedStart = _before?.plannedStartDate;
  late String? _plannedEnd = _before?.plannedEndDate;
  late String? _actualStart = _before?.actualStartDate;
  late String? _actualEnd = _before?.actualEndDate;
  late String _status = _before?.status ?? 'pending';

  @override
  void dispose() {
    _title.dispose();
    _progress.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() => send(() async {
    final body = {
      'title': _title.text.trim(),
      'status': _status,
      'progressPercent': _status == 'completed' ? 100 : int.parse(_progress.text.trim()),
      'plannedStartDate': _plannedStart,
      'plannedEndDate': _plannedEnd,
      'actualStartDate': _actualStart,
      'actualEndDate': _actualEnd,
      'notes': _notes.text.trim(),
    };
    final api = ref.read(plotsApiProvider);
    final before = _before;
    if (before == null) {
      await api.addStage(widget.projectId, body);
    } else {
      await api.updateStage(widget.projectId, before.id, body);
    }
    if (!mounted) return;
    await plotsChanged(ref);
    if (mounted) context.go('/plots/${widget.plotId}');
  });

  @override
  Widget build(BuildContext context) {
    DateField date(String label, String? value, ValueChanged<String?> set, {bool noFuture = false}) =>
        DateField(label: label, value: value, noFuture: noFuture, onChanged: (v) => setState(() => set(v)));
    return formBody(
      [
        AppTextField(label: 'Stage (for example Foundation)', controller: _title, validator: required),
        StatusChoice(
          label: 'Stage status',
          options: stageStatuses,
          value: _status,
          onChanged: (value) => setState(() => _status = value),
        ),
        if (_status == 'completed')
          const Text('A completed stage counts as 100%.')
        else
          AppTextField(
            label: 'Progress (%)',
            controller: _progress,
            keyboardType: TextInputType.number,
            validator: (value) {
              final percent = int.tryParse((value ?? '').trim());
              return percent != null && percent >= 0 && percent <= 100 ? null : 'Enter 0 to 100';
            },
          ),
        date('Planned start', _plannedStart, (v) => _plannedStart = v),
        date('Planned end', _plannedEnd, (v) => _plannedEnd = v),
        date('Actual start', _actualStart, (v) => _actualStart = v, noFuture: true),
        date('Actual end', _actualEnd, (v) => _actualEnd = v, noFuture: true),
        AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 3),
      ],
      saveLabel: 'Save stage',
      onSave: _save,
    );
  }
}
