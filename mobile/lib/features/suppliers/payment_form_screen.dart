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
import '../expenses/expense_models.dart' hide Supplier;
import '../expenses/expense_providers.dart';
import '../accounts/accounts_screen.dart' show NoAccountsNote;
import '../plots/form_widgets.dart';
import '../plots/plot_widgets.dart';
import 'supplier_models.dart';
import 'supplier_providers.dart';

final _amountShape = RegExp(r'^\d{1,12}(\.\d{1,2})?$');

/// Records a payment to the supplier with [id]. Every rupee goes to a bill the supplier is owed for, never more than
/// is owed, from one account. The app suggests the oldest bills first; the amounts can be changed.
class PaymentFormScreen extends ConsumerWidget {
  const PaymentFormScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: const Text('Record payment')),
      body: body,
    );
    final supplier = ref.watch(supplierProvider(id)).value?.data;
    final bills = ref.watch(openBillsProvider(id));
    final options = ref.watch(expenseOptionsProvider).value?.data;
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    if (supplier != null && bills.value != null && options != null) {
      return page(_Form(supplier: supplier, bills: bills.value!.items, accounts: options.accounts));
    }
    if (bills.hasError) {
      return page(
        Center(
          child: ErrorView(error: bills.error!, onRetry: () => ref.invalidate(openBillsProvider(id))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.supplier, required this.bills, required this.accounts});

  final Supplier supplier;
  final List<SupplierBill> bills;
  final List<Account> accounts;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  late final Map<String, TextEditingController> _parts = {
    for (final bill in widget.bills) bill.id: TextEditingController(),
  };
  var _date = isoDate(DateTime.now());
  String? _account;
  String? _method;
  // Set once the user edits a bill's amount; typing a new total starts again from the suggestion.
  var _manual = false;
  String? _key;
  String? _keyPayload;

  @override
  void dispose() {
    for (final c in [_amount, _reference, _notes, ..._parts.values]) {
      c.dispose();
    }
    super.dispose();
  }

  BigInt get _owed => widget.bills.fold(BigInt.zero, (sum, bill) => sum + paiseOf(bill.balance));

  BigInt _typed(TextEditingController controller) {
    final text = amountText(controller.text);
    return text != null && _amountShape.hasMatch(text) ? paiseOf(text) : BigInt.zero;
  }

  BigInt get _total => _typed(_amount);
  BigInt get _allocated => _parts.values.fold(BigInt.zero, (sum, c) => sum + _typed(c));

  /// The oldest bills first; the last one is part paid when the amount runs out.
  void _suggest() {
    var left = _total;
    for (final bill in widget.bills) {
      final balance = paiseOf(bill.balance);
      final part = left < balance ? left : balance;
      _parts[bill.id]!.text = part > BigInt.zero ? paiseText(part) : '';
      left -= part;
    }
    _manual = false;
  }

  void _setAmount(String text) => setState(_suggest);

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
      problem = '${widget.supplier.name} is owed ${formatMoney(paiseText(_owed))}. A payment cannot be more than that';
    } else if (_account == null) {
      problem = 'Choose the account the money comes from';
    } else if (_allocated != total) {
      problem =
          'The bills add up to ${formatMoney(paiseText(_allocated))} but the payment is ${formatMoney(paiseText(total))}. '
          'Every rupee must go to a bill';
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
        'supplierId': widget.supplier.id,
        'accountId': _account,
        'amount': paiseText(total),
        'paymentDate': _date,
        if (account.type == 'bank') 'paymentMethod': _method ?? 'bank',
        'referenceNumber': _reference.text.trim(),
        'notes': _notes.text.trim(),
        'allocations': [
          for (final bill in widget.bills)
            if (_typed(_parts[bill.id]!) > BigInt.zero)
              {'expenseId': bill.id, 'amount': paiseText(_typed(_parts[bill.id]!))},
        ],
      };
      final saved = PaymentDetail.fromJson(await ref.read(suppliersApiProvider).pay(body, _keyFor(body)));
      if (!mounted) return;
      await suppliersChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Payment recorded')));
      if (mounted) context.pushReplacement('/parties/payments/${saved.id}');
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final account = widget.accounts.where((a) => a.id == _account).firstOrNull;
    final owed = paiseText(_owed);
    final mismatch = _allocated != _total;
    return formBody(
      [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.supplier.name, style: text.titleMedium),
              Text(
                'Owed ${formatMoney(owed)} on ${widget.bills.length} ${widget.bills.length == 1 ? 'bill' : 'bills'}',
                style: text.bodySmall,
              ),
            ],
          ),
        ),
        AppTextField(
          label: 'Amount to pay (₹)',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: _setAmount,
          validator: (value) {
            final typed = amountText(value ?? '');
            if (typed == null) return 'Required';
            return _amountShape.hasMatch(typed) ? null : 'Enter an amount such as 2500 or 2500.50';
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
        AppTextField(label: 'Reference, such as a cheque or UTR number (optional)', controller: _reference),
        AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 2),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Which bills this pays', style: text.titleMedium),
            const SizedBox(height: 4),
            Text(
              _manual ? 'You changed the split.' : 'Suggested: the oldest bills first. Change any amount if you wish.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final bill in widget.bills) ...[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(bill.description.isEmpty ? bill.number : bill.description, style: text.titleSmall),
                    Text([bill.number, formatDate(bill.date), ?bill.plotName].join(' · '), style: text.bodySmall),
                    Text(
                      'Total ${formatMoney(bill.total)} · left ${formatMoney(bill.balance)}',
                      style: text.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _parts[bill.id],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: 'Pay on ${bill.number} (₹)'),
                      onChanged: (_) => setState(() => _manual = true),
                      validator: (value) {
                        final typed = amountText(value ?? '');
                        if (typed == null) return null;
                        if (!_amountShape.hasMatch(typed)) return 'Enter an amount';
                        return paiseOf(typed) > paiseOf(bill.balance)
                            ? 'More than is left (${formatMoney(bill.balance)})'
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
      saveLabel: 'Record payment',
      onSave: _save,
    );
  }
}
