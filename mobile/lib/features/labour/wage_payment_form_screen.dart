import 'dart:convert';

import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../expenses/expense_models.dart';
import '../expenses/expense_providers.dart';
import '../accounts/accounts_screen.dart' show NoAccountsNote;
import '../plots/form_widgets.dart';
import '../plots/plot_widgets.dart';
import 'labour_models.dart';
import 'labour_providers.dart';

final _amountShape = RegExp(r'^\d{1,12}(\.\d{1,2})?$');

/// Pays wages owed to the worker with [id]. Every rupee goes to a day the worker is owed for, never more than is owed,
/// from one account. The app suggests the oldest days first; the amounts can be changed. No advances.
class WagePaymentFormScreen extends ConsumerWidget {
  const WagePaymentFormScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: const Text('Pay wages')),
      body: body,
    );
    final worker = ref.watch(workerProvider(id)).value?.data;
    final owed = ref.watch(workerOwedProvider(id));
    final options = ref.watch(expenseOptionsProvider).value?.data;
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    if (worker != null && owed.value != null && options != null) {
      return page(_Form(worker: worker, owed: owed.value!, accounts: options.accounts));
    }
    if (owed.hasError) {
      return page(
        Center(
          child: ErrorView(error: owed.error!, onRetry: () => ref.invalidate(workerOwedProvider(id))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.worker, required this.owed, required this.accounts});

  final Worker worker;
  final WorkerOwed owed;
  final List<Account> accounts;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  late final Map<String, TextEditingController> _parts = {
    for (final day in widget.owed.days) day.expenseId: TextEditingController(),
  };
  late var _date = _latest();
  String? _account;
  String? _method;
  // Set once the user edits a day's amount; typing a new total starts again from the suggestion.
  var _manual = false;
  String? _key;
  String? _keyPayload;

  /// A payment cannot be dated before the days it pays, so today is the usual date.
  String _latest() => isoDate(DateTime.now());

  @override
  void dispose() {
    for (final c in [_amount, _reference, _notes, ..._parts.values]) {
      c.dispose();
    }
    super.dispose();
  }

  BigInt get _owed => paiseOf(widget.owed.owed);

  BigInt _typed(TextEditingController controller) {
    final text = amountText(controller.text);
    return text != null && _amountShape.hasMatch(text) ? paiseOf(text) : BigInt.zero;
  }

  BigInt get _total => _typed(_amount);
  BigInt get _allocated => _parts.values.fold(BigInt.zero, (sum, c) => sum + _typed(c));

  /// The oldest days first; the last one is part paid when the amount runs out.
  void _suggest() {
    var left = _total;
    for (final day in widget.owed.days) {
      final unpaid = paiseOf(day.unpaid);
      final part = left < unpaid ? left : unpaid;
      _parts[day.expenseId]!.text = part > BigInt.zero ? paiseText(part) : '';
      left -= part;
    }
    _manual = false;
  }

  void _payAll() => setState(() {
    _amount.text = paiseText(_owed);
    _suggest();
  });

  ApiException _problem(String message) => ApiException(ApiFailure.server, message, status: 422);

  String _keyFor(Object payload) {
    final text = jsonEncode(payload);
    if (_key == null || _keyPayload != text) {
      _key = newRequestKey();
      _keyPayload = text;
    }
    return _key!;
  }

  void _save() {
    final total = _total;
    final String? problem;
    if (total <= BigInt.zero) {
      problem = 'Enter the amount to pay';
    } else if (total > _owed) {
      problem = '${widget.worker.name} is owed ${formatMoney(paiseText(_owed))}. Wages cannot be paid in advance';
    } else if (_account == null) {
      problem = 'Choose the account the money comes from';
    } else if (_allocated != total) {
      problem =
          'The days add up to ${formatMoney(paiseText(_allocated))} but the payment is ${formatMoney(paiseText(total))}. '
          'Every rupee must go to a day';
    } else {
      problem = null;
    }
    if (problem != null) {
      formKey.currentState!.validate();
      setState(() => failure = _problem(problem!));
      return;
    }
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final account = widget.accounts.firstWhere((a) => a.id == _account);
      final body = <String, Object?>{
        'workerId': widget.worker.id,
        'accountId': _account,
        'amount': paiseText(total),
        'paymentDate': _date,
        if (account.type == 'bank') 'paymentMethod': _method ?? 'bank',
        'referenceNumber': _reference.text.trim(),
        'notes': _notes.text.trim(),
        'allocations': [
          for (final day in widget.owed.days)
            if (_typed(_parts[day.expenseId]!) > BigInt.zero)
              {'expenseId': day.expenseId, 'amount': paiseText(_typed(_parts[day.expenseId]!))},
        ],
      };
      final saved = WagePaymentDetail.fromJson(await ref.read(labourApiProvider).pay(body, _keyFor(body)));
      if (!mounted) return;
      await labourChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Wages paid')));
      if (mounted) context.pushReplacement('/parties/labour/payments/${saved.row.id}');
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final account = widget.accounts.where((a) => a.id == _account).firstOrNull;
    final owed = paiseText(_owed);
    final mismatch = _allocated != _total;
    final days = widget.owed.days;
    return formBody(
      [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.worker.name, style: text.titleMedium),
              Text(
                'Owed ${formatMoney(owed)} for ${days.length} ${days.length == 1 ? 'day' : 'days'}',
                style: text.bodySmall,
              ),
            ],
          ),
        ),
        AppTextField(
          label: 'Amount to pay (₹)',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(_suggest),
          validator: (value) {
            final typed = amountText(value ?? '');
            if (typed == null) return 'Required';
            return _amountShape.hasMatch(typed) ? null : 'Enter an amount such as 800 or 800.50';
          },
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: _payAll, child: Text('Pay everything owed (${formatMoney(owed)})')),
        ),
        DateField(
          label: 'Payment date',
          value: _date,
          noFuture: true,
          onChanged: (value) => setState(() => _date = value ?? _date),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Paid from account', style: text.labelLarge),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _account,
              isExpanded: true,
              hint: Text(widget.accounts.isEmpty ? 'No accounts yet' : 'Choose an account'),
              items: [
                for (final a in widget.accounts)
                  DropdownMenuItem(
                    value: a.id,
                    child: Text('${a.name} · ${formatMoney(a.balance)}', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) => setState(() {
                _account = value;
                _method = null;
              }),
              validator: (value) => value == null ? 'Required' : null,
            ),
            if (widget.accounts.isEmpty) const NoAccountsNote(),
          ],
        ),
        if (account?.type == 'bank')
          StatusChoice(
            label: 'Method',
            options: const {'bank': 'Bank transfer', 'cheque': 'Cheque'},
            value: _method ?? 'bank',
            onChanged: (value) => setState(() => _method = value),
          ),
        AppTextField(label: 'Reference (optional)', controller: _reference),
        AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 2),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Which days this pays', style: text.titleMedium),
            const SizedBox(height: 4),
            Text(
              _manual ? 'You changed the split.' : 'Suggested: the oldest days first. Change any amount if you wish.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final day in days) ...[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${formatDate(day.date)} · ${day.plotName}', style: text.titleSmall),
                    Text(
                      '${day.number} · wage ${formatMoney(day.wage)} · left ${formatMoney(day.unpaid)}',
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _parts[day.expenseId],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: 'Pay for ${formatDate(day.date)} (₹)'),
                      onChanged: (_) => setState(() => _manual = true),
                      validator: (value) {
                        final typed = amountText(value ?? '');
                        if (typed == null) return null;
                        if (!_amountShape.hasMatch(typed)) return 'Enter an amount';
                        return paiseOf(typed) > paiseOf(day.unpaid)
                            ? 'More than is left (${formatMoney(day.unpaid)})'
                            : null;
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Allocated ${formatMoney(paiseText(_allocated))} of ${formatMoney(paiseText(_total))}',
                    style: text.titleSmall?.copyWith(color: mismatch ? Theme.of(context).colorScheme.error : null),
                  ),
                ),
                if (_manual) TextButton(onPressed: () => setState(_suggest), child: const Text('Oldest first')),
              ],
            ),
          ],
        ),
      ],
      saveLabel: 'Pay wages',
      onSave: _save,
    );
  }
}
