import 'dart:convert';

import 'package:flutter/material.dart' hide Material, required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import '../accounts/accounts_screen.dart' show NoAccountsNote;
import '../plots/form_widgets.dart';
import '../plots/plot_providers.dart';
import 'expense_models.dart';
import 'expense_pickers.dart';
import 'expense_providers.dart';

/// Adds an expense, edits a draft, or (for a posted one) edits its description, invoice number and notes.
class ExpenseFormScreen extends ConsumerWidget {
  const ExpenseFormScreen({super.key, this.id, this.plotId});

  final String? id;

  /// Chosen on a plot's own screen, so the form starts on that plot.
  final String? plotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(String title, Widget body) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: body,
    );
    if (id == null) return page('Add expense', _Form(startPlot: plotId));
    final value = ref.watch(expenseProvider(id!));
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    final detail = value.value?.data;
    if (detail != null) {
      return page(detail.row.status == 'draft' ? 'Edit draft' : 'Edit expense', _Form(before: detail));
    }
    if (value.hasError) {
      return page(
        'Edit expense',
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(expenseProvider(id!))),
        ),
      );
    }
    return page('Edit expense', const AppLoader());
  }
}

/// One item being typed. Controllers live as long as the line does.
class _Line {
  _Line({
    this.categoryId,
    this.materialId,
    this.materialName,
    String quantity = '',
    String unit = '',
    String rate = '',
    String description = '',
  }) : quantity = TextEditingController(text: quantity),
       unit = TextEditingController(text: unit),
       rate = TextEditingController(text: rate),
       description = TextEditingController(text: description);

  String? categoryId, materialId, materialName;
  final TextEditingController quantity, unit, rate, description;

  void dispose() {
    quantity.dispose();
    unit.dispose();
    rate.dispose();
    description.dispose();
  }

  String? get total => lineTotalPreview(quantity.text, amountText(rate.text) ?? '');

  Map<String, Object?> toJson() => {
    'categoryId': categoryId,
    'materialId': materialId,
    'description': description.text.trim(),
    'quantity': quantity.text.trim(),
    'unit': unit.text.trim(),
    'rate': amountText(rate.text),
  };
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before, this.startPlot});

  final ExpenseDetail? before;
  final String? startPlot;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final ExpenseDetail? _before = widget.before;
  late final _description = TextEditingController(text: _before?.row.description);
  late final _invoice = TextEditingController(text: _before?.invoiceNumber);
  late final _notes = TextEditingController(text: _before?.notes);
  late String? _plot = _before == null ? widget.startPlot : (_before.row.plotId ?? generalPlot);
  late String? _plotName = _before?.row.plotId == null && _before != null ? 'Company (no plot)' : _before?.row.plotName;
  late String _date = _before?.row.date ?? isoDate(DateTime.now());
  late String _terms = _before?.row.paymentTerms ?? 'paid_now';
  late String? _supplier = _before?.partyId;
  String? _account;
  String? _method;
  late final List<_Line> _lines = [
    for (final item in _before?.items ?? const <ExpenseLine>[])
      _Line(
        categoryId: item.categoryId,
        materialId: item.materialId,
        materialName: item.materialName,
        quantity: trimQuantity(item.quantity),
        unit: item.unit ?? '',
        rate: item.rate,
        description: item.materialName == item.description || item.description == item.categoryName
            ? ''
            : item.description,
      ),
  ];
  String? _linesError;
  // One key per payload: the same key is reused only when exactly the same thing is sent again.
  String? _key;
  String? _keyPayload;

  bool get _postedEdit => _before != null && _before.row.status != 'draft';

  @override
  void initState() {
    super.initState();
    if (_lines.isEmpty && !_postedEdit) _lines.add(_Line());
  }

  @override
  void dispose() {
    _description.dispose();
    _invoice.dispose();
    _notes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  String? _nullIfEmpty(String text) => text.trim().isEmpty ? null : text.trim();

  Map<String, Object?> _body(String action) => {
    'plotId': _plot == generalPlot ? null : _plot,
    'expenseDate': _date,
    'description': _description.text.trim(),
    'partyId': _supplier,
    'invoiceNumber': _nullIfEmpty(_invoice.text),
    'notes': _nullIfEmpty(_notes.text),
    'paymentTerms': _terms,
    if (action == 'post' && _terms == 'paid_now') ...{'accountId': _account, 'paymentMethod': _method},
    'items': [for (final line in _lines) line.toJson()],
    'action': action,
  };

  String _keyFor(Object payload) {
    final text = jsonEncode(payload);
    if (_key == null || _keyPayload != text) {
      _key = newRequestKey();
      _keyPayload = text;
    }
    return _key!;
  }

  bool _validLines() {
    final missing = _lines.any((line) => line.categoryId == null);
    setState(() => _linesError = missing ? 'Choose a category for every item' : null);
    return !missing;
  }

  void _save(String action) {
    if (_postedEdit) return _savePosted();
    if (_plot == null) {
      setState(
        () => failure = const ApiException(
          ApiFailure.server,
          'Choose the plot, or a general company expense',
          status: 422,
        ),
      );
      return;
    }
    // Both checks run, so every missing field is shown at once.
    final linesOk = _validLines();
    final fieldsOk = formKey.currentState!.validate();
    if (!linesOk || !fieldsOk) return;
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final body = _body(action);
      final key = _keyFor(body);
      final api = ref.read(expensesApiProvider);
      final saved = _before == null ? await api.create(body, key) : await api.update(_before.row.id, body, key);
      final id = ExpenseDetail.fromJson(saved).row.id;
      if (!mounted) return;
      await expensesChanged(ref);
      messenger.showSnackBar(SnackBar(content: Text(action == 'post' ? 'Expense posted' : 'Draft saved')));
      if (!mounted) return;
      _before == null ? context.pushReplacement('/expenses/$id') : context.pop();
    });
  }

  void _savePosted() => send(() async {
    final messenger = ScaffoldMessenger.of(context);
    final body = {
      'description': _description.text.trim(),
      'invoiceNumber': _nullIfEmpty(_invoice.text),
      'notes': _nullIfEmpty(_notes.text),
    };
    await ref.read(expensesApiProvider).update(_before!.row.id, body, _keyFor(body));
    if (!mounted) return;
    await expensesChanged(ref);
    messenger.showSnackBar(const SnackBar(content: Text('Expense saved')));
    if (mounted) context.pop();
  });

  Future<void> _choosePlot() async {
    final choice = await pickPlot(context, ref, includeAll: false);
    if (choice != null) {
      setState(() {
        failure = null;
        _plot = choice.id;
        _plotName = choice.name;
      });
    }
  }

  Future<void> _chooseMaterial(_Line line) async {
    final material = await pickMaterial(context, ref, categoryId: line.categoryId);
    if (material == null) return;
    setState(() {
      line
        ..categoryId = material.categoryId
        ..materialId = material.id
        ..materialName = material.name;
      if (material.unit != null && line.unit.text.trim().isEmpty) line.unit.text = material.unit!;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (_postedEdit) {
      return formBody(
        [
          Text(
            'Amounts, dates and items cannot change once posted. To correct them, cancel the expense and enter it again.',
            style: text.bodySmall,
          ),
          AppTextField(label: 'Description', controller: _description, validator: required),
          AppTextField(label: 'Invoice number', controller: _invoice),
          AppTextField(label: 'Notes', controller: _notes, maxLines: 3),
        ],
        saveLabel: 'Save changes',
        onSave: () => _save('post'),
      );
    }

    final categories = [
      for (final c in ref.watch(categoryChoicesProvider).value?.data.items ?? const <Category>[])
        if (c.isActive || _lines.any((l) => l.categoryId == c.id)) c,
    ];
    final options = ref.watch(expenseOptionsProvider).value?.data;
    final plotLabel = _plot == null
        ? 'Choose the plot, or company'
        : _plot == generalPlot
        ? 'General company expense'
        : (_plotName ?? ref.watch(plotProvider(_plot!)).value?.data.plot.name ?? 'This plot');
    var sum = BigInt.zero;
    var complete = true;
    for (final line in _lines) {
      final total = line.total;
      if (total == null) {
        complete = false;
      } else {
        sum += paiseOf(total);
      }
    }
    final account = options?.accounts.where((a) => a.id == _account).firstOrNull;

    return formBody(
      [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Plot', style: text.labelLarge),
            const SizedBox(height: 8),
            InkWell(
              onTap: _choosePlot,
              child: InputDecorator(
                decoration: const InputDecoration(suffixIcon: Icon(Icons.arrow_drop_down)),
                child: Text(plotLabel),
              ),
            ),
          ],
        ),
        DateField(
          label: 'Expense date',
          value: _date,
          noFuture: true,
          onChanged: (v) => setState(() => _date = v ?? _date),
        ),
        AppTextField(label: 'Description', controller: _description, validator: required, hint: 'What was this for?'),
        Text('Items', style: text.titleMedium),
        for (final (index, line) in _lines.indexed) _lineCard(index, line, categories),
        if (_linesError != null)
          Text(_linesError!, style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
        AppButton.secondary(label: 'Add another item', onPressed: () => setState(() => _lines.add(_Line()))),
        Row(
          children: [
            Expanded(child: Text('Total', style: text.titleMedium)),
            Text(complete && sum > BigInt.zero ? formatMoney(paiseText(sum)) : '—', style: text.titleMedium),
          ],
        ),
        StatusChoice(
          label: 'Payment',
          options: paymentTermLabels,
          value: _terms,
          onChanged: (value) => setState(() => _terms = value),
        ),
        if (_terms == 'paid_now') ...[
          _dropdown<String>(
            label: 'Paid from account',
            value: options?.accounts.any((a) => a.id == _account) == true ? _account : null,
            hint: options == null
                ? 'Loading…'
                : options.accounts.isEmpty
                ? 'No accounts yet'
                : 'Choose an account',
            items: [
              for (final a in options?.accounts ?? const <Account>[]) (a.id, '${a.name} · ${formatMoney(a.balance)}'),
            ],
            onChanged: (value) => setState(() {
              _account = value;
              _method = null;
            }),
            mandatory: true,
          ),
          if (options != null && options.accounts.isEmpty) const NoAccountsNote(),
          if (account?.type == 'bank')
            StatusChoice(
              label: 'Method',
              options: const {'bank': 'Bank transfer', 'cheque': 'Cheque'},
              value: _method ?? 'bank',
              onChanged: (value) => setState(() => _method = value),
            ),
        ],
        _dropdown<String>(
          label: _terms == 'pay_later' ? 'Supplier (required)' : 'Supplier (optional)',
          value: options?.suppliers.any((s) => s.id == _supplier) == true ? _supplier : null,
          hint: options == null
              ? 'Loading…'
              : options.suppliers.isEmpty
              ? 'No suppliers yet'
              : 'Choose a supplier',
          items: [for (final s in options?.suppliers ?? const <Supplier>[]) (s.id, s.name)],
          onChanged: (value) => setState(() => _supplier = value),
          clearable: _terms == 'paid_now',
          mandatory: _terms == 'pay_later',
        ),
        AppTextField(label: 'Invoice number (optional)', controller: _invoice),
        AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 3),
        AppButton.secondary(
          label: 'Save as draft',
          onPressed: ref.watch(isOnlineProvider) && !sending ? () => _save('draft') : null,
        ),
      ],
      saveLabel: 'Save and post',
      onSave: () => _save('post'),
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T? value,
    required String hint,
    required List<(T, String)> items,
    required ValueChanged<T?> onChanged,
    bool clearable = false,
    bool mandatory = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          hint: Text(hint),
          items: [
            for (final (id, name) in items)
              DropdownMenuItem(
                value: id,
                child: Text(name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
          validator: (v) => v == null && mandatory ? 'Required' : null,
        ),
        if (clearable && value != null) TextButton(onPressed: () => onChanged(null), child: const Text('Clear')),
      ],
    );
  }

  Widget _lineCard(int index, _Line line, List<Category> categories) {
    final text = Theme.of(context).textTheme;
    final total = line.total;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Item ${index + 1}', style: text.titleSmall)),
                if (_lines.length > 1)
                  IconButton(
                    tooltip: 'Remove item ${index + 1}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => _lines.removeAt(index).dispose()),
                  ),
              ],
            ),
            DropdownButtonFormField<String>(
              initialValue: categories.any((c) => c.id == line.categoryId) ? line.categoryId : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name))],
              onChanged: (value) => setState(() {
                if (line.categoryId != value) {
                  line
                    ..materialId = null
                    ..materialName = null;
                }
                line.categoryId = value;
              }),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _chooseMaterial(line),
                    child: Text(
                      line.materialName == null ? 'Choose material (optional)' : 'Material: ${line.materialName}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (line.materialId != null)
                  IconButton(
                    tooltip: 'Clear material',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      line
                        ..materialId = null
                        ..materialName = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: line.quantity,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quantity'),
                    onChanged: (_) => setState(() {}),
                    validator: (v) =>
                        RegExp(r'^(\d{1,9})(\.\d{1,3})?$').hasMatch((v ?? '').trim()) && RegExp('[1-9]').hasMatch(v!)
                        ? null
                        : 'Enter a quantity',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: line.unit,
                    decoration: const InputDecoration(labelText: 'Unit'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: line.rate,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Rate (₹ per unit)'),
              onChanged: (_) => setState(() {}),
              validator: (v) =>
                  RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(amountText(v ?? '') ?? '') ? null : 'Enter a rate',
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: line.description,
              decoration: const InputDecoration(labelText: 'Note for this item (optional)'),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Text(total == null ? 'Line total —' : 'Line total ${formatMoney(total)}', style: text.titleSmall),
            ),
          ],
        ),
      ),
    );
  }
}
