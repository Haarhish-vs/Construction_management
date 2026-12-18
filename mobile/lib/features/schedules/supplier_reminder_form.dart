import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_text_field.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../plots/form_widgets.dart';
import 'schedule_models.dart';
import 'schedule_providers.dart';
import 'schedule_widgets.dart';

/// A reminder that a supplier is to be paid by a date. It records no payment and changes no bill: it only reminds. The
/// supplier of an existing reminder cannot be changed.
class SupplierReminderForm extends ConsumerStatefulWidget {
  const SupplierReminderForm({super.key, this.before});

  final ScheduleItem? before;

  @override
  ConsumerState<SupplierReminderForm> createState() => _SupplierReminderFormState();
}

class _SupplierReminderFormState extends ConsumerState<SupplierReminderForm> with FormSending {
  late final ScheduleItem? _before = widget.before;
  late final _amount = TextEditingController(text: _before?.amount);
  late final _note = TextEditingController(text: _before?.description);
  late String? _supplierId = _before?.supplierId;
  late String? _supplierName = _before?.supplierName;
  late String _date = _before?.dueDate ?? isoDate(DateTime.now());
  String? _problem;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _chooseSupplier() async {
    final supplier = await pickReminderSupplier(context, ref);
    if (supplier == null) return;
    setState(() {
      failure = null;
      _problem = null;
      _supplierId = supplier.id;
      _supplierName = supplier.name;
    });
  }

  String? _amountRule(String? value) {
    final bad = optionalAmount(value);
    if (bad != null) return bad;
    final text = amountText(value ?? '');
    if (text == null) return 'Required';
    return RegExp('[1-9]').hasMatch(text) ? null : 'Must be more than zero';
  }

  void _save() {
    final fieldsOk = formKey.currentState!.validate();
    setState(() {
      failure = null;
      _problem = _supplierId == null ? 'Choose the supplier' : null;
    });
    if (_problem != null || !fieldsOk) return;
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final api = ref.read(schedulesApiProvider);
      final amount = amountText(_amount.text)!;
      final before = _before;
      final saved = before == null
          ? await api.createSupplierReminder({
              'supplierId': _supplierId,
              'amount': amount,
              'dueDate': _date,
              'description': _note.text.trim(),
            })
          : await api.update(before.id, {'amount': amount, 'dueDate': _date, 'description': _note.text.trim()});
      final id = ScheduleItem.fromJson(saved).id;
      if (!mounted) return;
      await schedulesChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Reminder saved')));
      if (!mounted) return;
      before == null ? context.pushReplacement('/schedules/$id') : context.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return formBody(
      [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Supplier', style: text.labelLarge),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _before == null ? _chooseSupplier : null,
              child: Text(_supplierName ?? 'Choose the supplier'),
            ),
            if (_before != null) Text('The supplier of a reminder cannot be changed.', style: text.bodySmall),
          ],
        ),
        AppTextField(
          label: 'Amount (₹)',
          controller: _amount,
          validator: _amountRule,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        DateField(
          label: 'Due date',
          value: _date,
          noPast: true,
          clearable: false,
          onChanged: (value) => setState(() => _date = value ?? _date),
        ),
        AppTextField(label: 'Note (optional)', controller: _note, maxLines: 3),
        if (_problem != null) Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        Text('This only reminds you. It does not pay the supplier or change any bill.', style: text.bodySmall),
      ],
      saveLabel: 'Save reminder',
      onSave: _save,
    );
  }
}
