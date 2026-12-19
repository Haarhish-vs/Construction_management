import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../plots/form_widgets.dart';
import 'account_models.dart';
import 'account_providers.dart';

/// Adds an account, or edits the one with [id]. The opening balance and date can be corrected only while the account has
/// no entries; after that a correction is a balance adjustment. An account is switched off, never deleted.
class AccountFormScreen extends ConsumerWidget {
  const AccountFormScreen({super.key, this.id});

  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Add account' : 'Edit account')),
      body: body,
    );
    if (id == null) return page(const _Form());
    final value = ref.watch(accountProvider(id!));
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    final account = value.value?.data;
    if (account != null) {
      return page(_Form(before: account));
    }
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(accountProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before});

  final FinanceAccount? before;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final FinanceAccount? _before = widget.before;
  late final _name = TextEditingController(text: _before?.name);
  late final _institution = TextEditingController(text: _before?.institutionName);
  late final _reference = TextEditingController(text: _before?.accountReference);
  late final _notes = TextEditingController(text: _before?.notes);
  late final _opening = TextEditingController(text: _before == null ? '' : _before.openingBalance);
  late String _type = _before?.type ?? 'cash';
  late String _date = _before?.openingDate ?? isoDate(DateTime.now());
  late bool _active = _before?.isActive ?? true;

  /// An existing account with entries keeps its opening balance, date and type.
  bool get _locked => _before?.hasEntries ?? false;

  @override
  void dispose() {
    for (final c in [_name, _institution, _reference, _notes, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _amount(String? value) => optionalAmount(value);

  void _save() {
    setState(() => failure = null);
    send(() async {
      final messenger = ScaffoldMessenger.of(context);
      final api = ref.read(accountsApiProvider);
      final before = _before;
      final body = <String, Object?>{
        'name': _name.text.trim(),
        'institutionName': _institution.text.trim(),
        'accountReference': _reference.text.trim(),
        'notes': _notes.text.trim(),
        if (before == null || !_locked) ...{
          'type': _type,
          'openingBalance': amountText(_opening.text) ?? '0',
          'openingDate': _date,
        },
        if (before != null) 'isActive': _active,
      };
      final saved = before == null ? await api.create(body) : await api.update(before.id, body);
      final id = FinanceAccount.fromJson(saved).id;
      if (!mounted) return;
      await accountsChanged(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Account saved')));
      if (!mounted) return;
      before == null ? context.pushReplacement('/accounts/$id') : context.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return formBody(
      [
        AppTextField(
          label: 'Account name',
          controller: _name,
          validator: required,
          textInputAction: TextInputAction.next,
        ),
        if (_locked)
          Text('Type: ${_before!.typeLabel}. It cannot change once the account has entries.', style: text.bodySmall)
        else
          StatusChoice(
            label: 'Type',
            options: accountTypeLabels,
            value: _type,
            onChanged: (value) => setState(() => _type = value),
          ),
        AppTextField(label: 'Bank or institution (optional)', controller: _institution),
        AppTextField(label: 'Account number or reference (optional)', controller: _reference),
        if (_locked)
          Text(
            'Opening balance ₹${_before!.openingBalance} on ${_before.openingDate}. It is fixed now that the account has entries; '
            'use "Adjust balance" to correct the balance.',
            style: text.bodySmall,
          )
        else ...[
          AppTextField(
            label: 'Opening balance (₹)',
            controller: _opening,
            validator: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            hint: '0',
          ),
          DateField(
            label: 'Opening date',
            value: _date,
            noFuture: true,
            clearable: false,
            onChanged: (value) => setState(() => _date = value ?? _date),
          ),
        ],
        AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 2),
        if (_before != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Active'),
            subtitle: const Text('A switched-off account is not offered for new payments. Nothing is deleted.'),
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
      ],
      saveLabel: 'Save account',
      onSave: _save,
    );
  }
}
