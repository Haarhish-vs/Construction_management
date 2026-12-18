import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../plots/form_widgets.dart';
import 'supplier_models.dart';
import 'supplier_providers.dart';

/// Adds a supplier or contractor, or edits the one with [id]. Nothing is deleted: a supplier is switched off instead.
class SupplierFormScreen extends ConsumerWidget {
  const SupplierFormScreen({super.key, this.id});

  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Add supplier' : 'Edit supplier')),
      body: body,
    );
    if (id == null) return page(const _Form());
    final value = ref.watch(supplierProvider(id!));
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    final supplier = value.value?.data;
    if (supplier != null) return page(_Form(before: supplier));
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(supplierProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before});

  final Supplier? before;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final Supplier? _before = widget.before;
  late final _name = TextEditingController(text: _before?.name);
  late final _phone = TextEditingController(text: _before?.phone);
  late final _alternate = TextEditingController(text: _before?.alternatePhone);
  late final _email = TextEditingController(text: _before?.email);
  late final _address = TextEditingController(text: _before?.address);
  late final _notes = TextEditingController(text: _before?.notes);
  var _role = 'supplier';
  late var _active = _before?.isActive ?? true;

  @override
  void dispose() {
    for (final c in [_name, _phone, _alternate, _email, _address, _notes]) {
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

  void _save() => send(() async {
    final messenger = ScaffoldMessenger.of(context);
    final body = <String, Object?>{
      'name': _name.text.trim(),
      'phone': _phone.text.trim(),
      'alternatePhone': _alternate.text.trim(),
      'email': _email.text.trim(),
      'address': _address.text.trim(),
      'notes': _notes.text.trim(),
      if (_before == null) 'role': _role else 'isActive': _active,
    };
    final api = ref.read(suppliersApiProvider);
    final before = _before;
    final saved = before == null ? await api.create(body) : await api.update(before.id, body);
    if (!mounted) return;
    await suppliersChanged(ref);
    messenger.showSnackBar(const SnackBar(content: Text('Supplier saved')));
    if (mounted) context.go('/parties/suppliers/${Supplier.fromJson(saved).id}');
  });

  @override
  Widget build(BuildContext context) => formBody(
    [
      AppTextField(label: 'Name', controller: _name, validator: required, textInputAction: TextInputAction.next),
      if (_before == null)
        StatusChoice(
          label: 'Type',
          options: supplierRoles,
          value: _role,
          onChanged: (value) => setState(() => _role = value),
        ),
      AppTextField(
        label: 'Phone (optional)',
        controller: _phone,
        keyboardType: TextInputType.phone,
        textInputAction: TextInputAction.next,
        validator: _phoneError,
      ),
      AppTextField(
        label: 'Other phone (optional)',
        controller: _alternate,
        keyboardType: TextInputType.phone,
        textInputAction: TextInputAction.next,
        validator: _phoneError,
      ),
      AppTextField(
        label: 'Email (optional)',
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        suggestions: false,
        validator: (value) {
          final text = (value ?? '').trim();
          return text.isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text) ? null : 'Enter a valid email';
        },
      ),
      AppTextField(label: 'Address (optional)', controller: _address, maxLines: 2),
      AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 3),
      if (_before != null)
        StatusChoice(
          label: 'Status',
          options: const {'active': 'Active', 'inactive': 'Inactive'},
          value: _active ? 'active' : 'inactive',
          onChanged: (value) => setState(() => _active = value == 'active'),
        ),
    ],
    saveLabel: 'Save supplier',
    onSave: _save,
  );
}
