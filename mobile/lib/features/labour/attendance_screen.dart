import 'dart:convert';

import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../catalog/catalog_providers.dart';
import '../expenses/expense_models.dart';
import '../expenses/expense_providers.dart';
import '../plots/form_widgets.dart';
import '../plots/plot_providers.dart';
import '../plots/plot_widgets.dart';
import 'labour_models.dart';
import 'labour_providers.dart';
import 'labour_widgets.dart';

final _amountShape = RegExp(r'^\d{1,12}(\.\d{1,2})?$');

/// One worker as the attendance form shows them: from the plot's roster, or from a draft day's saved lines.
class _Row {
  _Row({required this.workerId, required this.name, required this.skill, required this.rate});

  final String workerId, name, rate;
  final String? skill;
  String? status;
  final wage = TextEditingController();
  final notes = TextEditingController();

  bool get hasNoRate => rate == '0.00';

  void dispose() {
    wage.dispose();
    notes.dispose();
  }
}

/// Marks a day's attendance on one plot: every worker of the plot is Present, Half day or Absent (or left out). Wages
/// come from the server: the worker's usual wage, or the amount typed here. A day is saved as a draft, or posted at
/// once; a posted day is final and is corrected by cancelling it. [id] edits a draft.
class AttendanceScreen extends ConsumerWidget {
  const AttendanceScreen({super.key, this.id, this.plotId});

  final String? id;
  final String? plotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Mark attendance' : 'Edit attendance')),
      body: body,
    );
    if (id == null) return page(_Form(startPlot: plotId));
    final value = ref.watch(dayProvider(id!));
    final day = value.value?.data;
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    if (day != null) return page(_Form(before: day));
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(dayProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before, this.startPlot});

  final LabourDay? before;
  final String? startPlot;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final LabourDay? _before = widget.before;
  late String? _plot = _before?.row.plotId ?? widget.startPlot;
  late String? _plotName = _before?.row.plotName;
  late String _date = _before?.row.date ?? isoDate(DateTime.now());
  late String _terms = _before?.row.paymentTerms ?? 'pay_later';
  late String? _categoryId = _before?.row.categoryId;
  late final _description = TextEditingController(text: _before?.row.description);
  late final _notes = TextEditingController(text: _before?.notes);
  final List<_Row> _rows = [];
  String? _loadedPlot;
  String? _account;
  String? _method;
  String? _problem;
  String? _key;
  String? _keyPayload;

  @override
  void initState() {
    super.initState();
    final before = _before;
    if (before != null) {
      // A draft keeps the workers it was saved with, whether or not they are still on the roster.
      for (final line in before.lines) {
        _rows.add(
          _Row(workerId: line.workerId, name: line.name, skill: line.skill, rate: line.rate)..status = line.status,
        );
      }
      for (final row in _rows) {
        final line = before.lines.firstWhere((l) => l.workerId == row.workerId);
        row.notes.text = line.notes ?? '';
        if (line.status != 'absent' && line.wage != _usual(row.rate, line.units)) row.wage.text = line.wage;
      }
      _loadedPlot = _plot;
    }
  }

  /// What the server would use when no wage is typed: the usual wage, halved for half a day, rounded half up.
  static String _usual(String rate, num units) {
    final paise = paiseOf(rate);
    return paiseText(units == 1 ? paise : (paise + BigInt.one) ~/ BigInt.two);
  }

  @override
  void dispose() {
    for (final c in [_description, _notes]) {
      c.dispose();
    }
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  String _keyFor(Object payload) {
    final text = jsonEncode(payload);
    if (_key == null || _keyPayload != text) {
      _key = newRequestKey();
      _keyPayload = text;
    }
    return _key!;
  }

  Future<void> _choosePlot() async {
    if (_before != null) return;
    final choice = await pickLabourPlot(context, ref, includeAll: false);
    if (choice?.id == null) return;
    setState(() {
      failure = null;
      _problem = null;
      _plot = choice!.id;
      _plotName = choice.name;
    });
  }

  /// The plot's workers, added once when they arrive. Switching plots starts the roster again.
  void _fillRoster(List<Worker> workers) {
    if (_loadedPlot == _plot) return;
    for (final row in _rows) {
      row.dispose();
    }
    _rows
      ..clear()
      ..addAll([for (final w in workers) _Row(workerId: w.id, name: w.name, skill: w.skill, rate: w.dailyWage)]);
    _loadedPlot = _plot;
  }

  void _setAll(String status) => setState(() {
    for (final row in _rows) {
      row.status = status;
      if (status == 'absent') row.wage.clear();
    }
  });

  Map<String, Object?> _body(String action) {
    final marked = _rows.where((r) => r.status != null);
    return {
      'plotId': _plot,
      'date': _date,
      'categoryId': ?_categoryId,
      'description': _description.text.trim(),
      'notes': _notes.text.trim(),
      'paymentTerms': _terms,
      'lines': [
        for (final row in marked)
          {
            'workerId': row.workerId,
            'status': row.status,
            if (row.status != 'absent' && amountText(row.wage.text) != null) 'wage': amountText(row.wage.text),
            if (row.notes.text.trim().isNotEmpty) 'notes': row.notes.text.trim(),
          },
      ],
      'action': action,
      if (action == 'post' && _terms == 'paid_now' && _account != null) 'accountId': _account,
      if (action == 'post' && _terms == 'paid_now' && _method != null) 'paymentMethod': _method,
    };
  }

  String? _check(String action) {
    if (_plot == null) return 'Choose the plot';
    final marked = _rows.where((r) => r.status != null).toList();
    if (marked.isEmpty) return 'Mark at least one worker';
    for (final row in marked) {
      if (row.status == 'absent') continue;
      final typed = amountText(row.wage.text);
      if (typed != null && !_amountShape.hasMatch(typed)) return 'Enter the wage for ${row.name} such as 800 or 800.50';
      if (typed == null && row.hasNoRate) return '${row.name} has no usual wage, so type the wage for this day';
    }
    final working = marked.any((r) => r.status != 'absent');
    if (action == 'post' && _terms == 'paid_now' && working && _account == null) {
      return 'Choose the account the wages are paid from';
    }
    return null;
  }

  void _save(String action) {
    final problem = _check(action);
    setState(() {
      _problem = problem;
      failure = null;
    });
    if (problem != null) return;
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final body = _body(action);
      final key = _keyFor(body);
      final api = ref.read(labourApiProvider);
      final saved = _before == null ? await api.createDay(body, key) : await api.updateDay(_before.row.id, body, key);
      final id = LabourDay.fromJson(saved).row.id;
      if (!mounted) return;
      await labourChanged(ref);
      messenger.showSnackBar(SnackBar(content: Text(action == 'post' ? 'Attendance posted' : 'Draft saved')));
      if (!mounted) return;
      context.pushReplacement('/parties/labour/days/$id');
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final online = ref.watch(isOnlineProvider);
    final plotName = _plot == null
        ? 'Choose the plot'
        : (_plotName ?? ref.watch(plotProvider(_plot!)).value?.data.plot.name ?? 'This plot');
    final roster = _plot == null || _before != null ? null : ref.watch(rosterProvider(_plot!));
    if (roster?.value != null) _fillRoster(roster!.value!);
    final accounts = ref.watch(expenseOptionsProvider).value?.data.accounts ?? const <Account>[];
    final categories = [
      for (final c in ref.watch(categoryChoicesProvider).value?.data.items ?? const [])
        if (c.type == 'labour' && (c.isActive || c.id == _categoryId)) c,
    ];
    final account = accounts.where((a) => a.id == _account).firstOrNull;
    final marked = _rows.where((r) => r.status != null).length;

    return Form(
      key: formKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Plot', style: text.labelLarge),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _before == null ? _choosePlot : null, child: Text(plotName)),
            const SizedBox(height: 16),
            DateField(
              label: 'Date',
              value: _date,
              noFuture: true,
              onChanged: (value) => setState(() => _date = value ?? _date),
            ),
            const SizedBox(height: 16),
            if (categories.length > 1) ...[
              Text('Kind of labour', style: text.labelLarge),
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _categoryId,
                isExpanded: true,
                hint: const Text('Labour'),
                items: [for (final c in categories) DropdownMenuItem<String?>(value: c.id, child: Text(c.name))],
                onChanged: (value) => setState(() => _categoryId = value),
              ),
              const SizedBox(height: 16),
            ],
            StatusChoice(
              label: 'Wages',
              options: termLabels,
              value: _terms,
              onChanged: (value) => setState(() {
                _terms = value;
                _problem = null;
              }),
            ),
            const SizedBox(height: 16),
            if (_plot == null)
              const Text('Choose a plot to see its workers.')
            else if (roster != null && roster.value == null)
              roster.hasError
                  ? ErrorView(error: roster.error!, onRetry: () => ref.invalidate(rosterProvider(_plot!)))
                  : const AppLoader()
            else if (_rows.isEmpty)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('No workers are assigned to this plot yet.'),
                    const SizedBox(height: 8),
                    AppButton.secondary(
                      label: 'Add a worker to this plot',
                      onPressed: () => context.push('/parties/labour/workers/new?plotId=$_plot'),
                    ),
                  ],
                ),
              )
            else ...[
              Row(
                children: [
                  Expanded(child: Text('Workers ($marked of ${_rows.length} marked)', style: text.titleMedium)),
                  TextButton(onPressed: () => _setAll('full_day'), child: const Text('All present')),
                ],
              ),
              for (final row in _rows) ...[
                _WorkerRow(row, onChanged: () => setState(() => _problem = null)),
                const SizedBox(height: 8),
              ],
            ],
            const SizedBox(height: 8),
            AppTextField(label: 'Description (optional)', controller: _description),
            const SizedBox(height: 16),
            AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 2),
            const SizedBox(height: 16),
            if (_terms == 'paid_now') ...[
              Text('Pay wages from (when posted)', style: text.labelLarge),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _account,
                isExpanded: true,
                hint: Text(accounts.isEmpty ? 'No accounts yet' : 'Choose an account'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                      value: a.id,
                      child: Text('${a.name} · ${formatMoney(a.balance)}', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _account = value;
                  _method = null;
                  _problem = null;
                }),
              ),
              if (account?.type == 'bank') ...[
                const SizedBox(height: 16),
                StatusChoice(
                  label: 'Method',
                  options: const {'bank': 'Bank transfer', 'cheque': 'Cheque'},
                  value: _method ?? 'bank',
                  onChanged: (value) => setState(() => _method = value),
                ),
              ],
              const SizedBox(height: 16),
            ],
            Text(
              'The wage of each day is worked out by the server from the usual wage, or the amount you type. '
              'A posted day cannot be edited: cancel it and mark it again.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_problem != null) ...[
              Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 12),
            ],
            if (failure != null) ...[FormError(failure!), const SizedBox(height: 12)],
            if (!online) const OfflineNote(),
            AppButton(label: 'Save and post', loading: sending, onPressed: online ? () => _save('post') : null),
            const SizedBox(height: 8),
            AppButton.secondary(label: 'Save as draft', onPressed: online && !sending ? () => _save('draft') : null),
          ],
        ),
      ),
    );
  }
}

class _WorkerRow extends StatelessWidget {
  const _WorkerRow(this.row, {required this.onChanged});

  final _Row row;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return StatefulBuilder(
      builder: (context, setState) {
        void choose(String? status) {
          setState(() {
            row.status = row.status == status ? null : status;
            if (row.status == 'absent') row.wage.clear();
          });
          onChanged();
        }

        return AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(row.name, style: text.titleSmall),
              Text(
                [row.skill ?? 'Worker', row.hasNoRate ? 'no usual wage' : 'usual ${formatMoney(row.rate)}'].join(' · '),
                style: text.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final MapEntry(:key, value: label) in attendanceLabels.entries)
                    ChoiceChip(label: Text(label), selected: row.status == key, onSelected: (_) => choose(key)),
                ],
              ),
              if (row.status == 'full_day' || row.status == 'half_day') ...[
                const SizedBox(height: 8),
                TextFormField(
                  controller: row.wage,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: row.hasNoRate ? 'Wage for this day (₹)' : 'Wage for this day (₹, optional)',
                    helperText: row.hasNoRate
                        ? null
                        : 'Empty uses ${formatMoney(_FormState._usual(row.rate, row.status == 'full_day' ? 1 : 0.5))}',
                  ),
                  onChanged: (_) => onChanged(),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
