import 'dart:convert';

import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../expenses/expense_providers.dart' show newRequestKey;
import '../plots/form_widgets.dart';
import 'account_models.dart';
import 'account_providers.dart';
import 'accounts_screen.dart' show NoAccountsNote;

String? _positive(String? value) {
  final text = amountText(value ?? '');
  if (text == null) return 'Required';
  if (optionalAmount(value) != null) return 'Enter an amount such as 500 or 500.50';
  return RegExp('[1-9]').hasMatch(text) ? null : 'Must be more than zero';
}

/// Loads the accounts that can be used (active ones) and hands them to the form.
class _WithAccounts extends ConsumerWidget {
  const _WithAccounts({required this.title, required this.builder});

  final String title;
  final Widget Function(List<FinanceAccount> accounts) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(accountsProvider('active'));
    final accounts = value.value?.data.items;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: accounts != null
          ? builder(accounts)
          : value.hasError
          ? Center(
              child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(accountsProvider('active'))),
            )
          : const AppLoader(),
    );
  }
}

/// One request key for one user action: kept while the same details are retried, so a lost reply never pays twice.
mixin _RequestKey<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String? _key;
  String? _keyBody;

  String keyFor(Object body) {
    final text = jsonEncode(body);
    if (_key == null || _keyBody != text) {
      _key = newRequestKey();
      _keyBody = text;
    }
    return _key!;
  }
}

Widget _accountPicker(
  BuildContext context, {
  required String label,
  required List<FinanceAccount> accounts,
  required String? value,
  required ValueChanged<String?> onChanged,
  String? Function(String?)? validator,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(label, style: Theme.of(context).textTheme.labelLarge),
    const SizedBox(height: 8),
    DropdownButtonFormField<String>(
      initialValue: accounts.any((a) => a.id == value) ? value : null,
      isExpanded: true,
      hint: Text(accounts.isEmpty ? 'No accounts yet' : 'Choose an account'),
      validator: validator ?? (v) => v == null ? 'Choose an account' : null,
      items: [
        for (final a in accounts)
          DropdownMenuItem(
            value: a.id,
            child: Text('${a.name} · ${formatMoney(a.balance)}', overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    ),
    if (accounts.isEmpty) const NoAccountsNote(),
  ],
);

/// Money the business puts in or receives from its own sources, such as the owner's funds or a loan. It is not income from
/// customers and not an expense.
class MoneyInScreen extends StatelessWidget {
  const MoneyInScreen({super.key, this.accountId});

  final String? accountId;

  @override
  Widget build(BuildContext context) => _WithAccounts(
    title: 'Add money',
    builder: (accounts) => _MoneyInForm(accounts: accounts, startAccount: accountId),
  );
}

class _MoneyInForm extends ConsumerStatefulWidget {
  const _MoneyInForm({required this.accounts, this.startAccount});

  final List<FinanceAccount> accounts;
  final String? startAccount;

  @override
  ConsumerState<_MoneyInForm> createState() => _MoneyInFormState();
}

class _MoneyInFormState extends ConsumerState<_MoneyInForm> with FormSending, _RequestKey {
  late String? _account = widget.startAccount;
  final _amount = TextEditingController();
  final _source = TextEditingController();
  final _notes = TextEditingController();
  String _date = isoDate(DateTime.now());

  @override
  void dispose() {
    _amount.dispose();
    _source.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    setState(() => failure = null);
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final body = {
        'accountId': _account,
        'amount': amountText(_amount.text),
        'source': _source.text.trim(),
        'date': _date,
        'notes': _notes.text.trim(),
      };
      await ref.read(accountsApiProvider).moneyIn(body, keyFor(body));
      if (!mounted) return;
      await accountsChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Money added')));
      if (mounted) context.pop();
    });
  }

  @override
  Widget build(BuildContext context) => formBody(
    [
      _accountPicker(
        context,
        label: 'Add to account',
        accounts: widget.accounts,
        value: _account,
        onChanged: (v) => setState(() => _account = v),
      ),
      AppTextField(
        label: 'Amount (₹)',
        controller: _amount,
        validator: _positive,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      AppTextField(
        label: 'Where the money came from (for example Own funds, Loan)',
        controller: _source,
        validator: required,
      ),
      DateField(
        label: 'Date',
        value: _date,
        noFuture: true,
        clearable: false,
        onChanged: (v) => setState(() => _date = v ?? _date),
      ),
      AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 2),
    ],
    saveLabel: 'Add money',
    onSave: _save,
  );
}

/// Moves money from one account to another: one amount out of the first and into the second, together. It is not income or
/// an expense.
class TransferScreen extends StatelessWidget {
  const TransferScreen({super.key, this.fromId});

  final String? fromId;

  @override
  Widget build(BuildContext context) => _WithAccounts(
    title: 'Transfer between accounts',
    builder: (accounts) => _TransferForm(accounts: accounts, startFrom: fromId),
  );
}

class _TransferForm extends ConsumerStatefulWidget {
  const _TransferForm({required this.accounts, this.startFrom});

  final List<FinanceAccount> accounts;
  final String? startFrom;

  @override
  ConsumerState<_TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends ConsumerState<_TransferForm> with FormSending, _RequestKey {
  late String? _from = widget.startFrom;
  String? _to;
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  String _date = isoDate(DateTime.now());

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    setState(() => failure = null);
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final body = {
        'fromAccountId': _from,
        'toAccountId': _to,
        'amount': amountText(_amount.text),
        'date': _date,
        'notes': _notes.text.trim(),
      };
      await ref.read(accountsApiProvider).transfer(body, keyFor(body));
      if (!mounted) return;
      await accountsChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Money transferred')));
      if (mounted) context.pop();
    });
  }

  @override
  Widget build(BuildContext context) => formBody(
    [
      _accountPicker(
        context,
        label: 'From account',
        accounts: widget.accounts,
        value: _from,
        onChanged: (v) => setState(() => _from = v),
      ),
      _accountPicker(
        context,
        label: 'To account',
        accounts: [
          for (final a in widget.accounts)
            if (a.id != _from) a,
        ],
        value: _to,
        onChanged: (v) => setState(() => _to = v),
      ),
      AppTextField(
        label: 'Amount (₹)',
        controller: _amount,
        validator: _positive,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      DateField(
        label: 'Date',
        value: _date,
        noFuture: true,
        clearable: false,
        onChanged: (v) => setState(() => _date = v ?? _date),
      ),
      AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 2),
    ],
    saveLabel: 'Transfer',
    onSave: _save,
  );
}

/// Corrects the balance of an account that already has entries. It needs a written reason and is kept in the audit log; it is
/// not money received, an expense or a transfer.
class AdjustmentScreen extends StatelessWidget {
  const AdjustmentScreen({super.key, this.accountId});

  final String? accountId;

  @override
  Widget build(BuildContext context) => _WithAccounts(
    title: 'Adjust balance',
    builder: (accounts) => _AdjustmentForm(accounts: accounts, startAccount: accountId),
  );
}

class _AdjustmentForm extends ConsumerStatefulWidget {
  const _AdjustmentForm({required this.accounts, this.startAccount});

  final List<FinanceAccount> accounts;
  final String? startAccount;

  @override
  ConsumerState<_AdjustmentForm> createState() => _AdjustmentFormState();
}

class _AdjustmentFormState extends ConsumerState<_AdjustmentForm> with FormSending, _RequestKey {
  late String? _account = widget.startAccount;
  var _direction = 'increase';
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  String _date = isoDate(DateTime.now());

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _save() {
    setState(() => failure = null);
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final body = {
        'accountId': _account,
        'direction': _direction,
        'amount': amountText(_amount.text),
        'reason': _reason.text.trim(),
        'date': _date,
      };
      await ref.read(accountsApiProvider).adjust(body, keyFor(body));
      if (!mounted) return;
      await accountsChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Balance adjusted')));
      if (mounted) context.pop();
    });
  }

  @override
  Widget build(BuildContext context) => formBody(
    [
      _accountPicker(
        context,
        label: 'Account',
        accounts: widget.accounts,
        value: _account,
        onChanged: (v) => setState(() => _account = v),
      ),
      StatusChoice(
        label: 'The balance should be',
        options: const {'increase': 'Higher', 'decrease': 'Lower'},
        value: _direction,
        onChanged: (value) => setState(() => _direction = value),
      ),
      AppTextField(
        label: 'Amount (₹)',
        controller: _amount,
        validator: _positive,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      AppTextField(label: 'Reason (required)', controller: _reason, validator: required, maxLines: 2),
      DateField(
        label: 'Date',
        value: _date,
        noFuture: true,
        clearable: false,
        onChanged: (v) => setState(() => _date = v ?? _date),
      ),
    ],
    saveLabel: 'Adjust balance',
    onSave: _save,
  );
}
