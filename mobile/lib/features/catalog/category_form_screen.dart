import 'package:flutter/material.dart' hide Material, required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import '../plots/form_widgets.dart';
import 'catalog_models.dart';
import 'catalog_providers.dart';

/// Adds a category, or edits the one with [id].
class CategoryFormScreen extends ConsumerWidget {
  const CategoryFormScreen({super.key, this.id});

  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Add category' : 'Edit category')),
      body: body,
    );
    if (id == null) return page(const _Form());
    final value = ref.watch(categoryProvider(id!));
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    final category = value.value?.data;
    if (category != null) return page(_Form(before: category));
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(categoryProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before});

  final Category? before;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final Category? _before = widget.before;
  late final _name = TextEditingController(text: _before?.name);
  late String _type = _before?.type ?? 'material';
  late bool _active = _before?.isActive ?? true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => send(() async {
    final messenger = ScaffoldMessenger.of(context);
    final api = ref.read(catalogApiProvider);
    final before = _before;
    if (before == null) {
      await api.createCategory({'name': _name.text.trim(), 'type': _type});
    } else {
      await api.updateCategory(before.id, {'name': _name.text.trim(), 'type': _type, 'isActive': _active});
    }
    if (!mounted) return;
    await catalogChanged(ref);
    messenger.showSnackBar(const SnackBar(content: Text('Category saved')));
    if (mounted) context.pop();
  });

  @override
  Widget build(BuildContext context) {
    final used = (_before?.usedCount ?? 0) > 0;
    return formBody(
      [
        Text('Used when adding expenses', style: Theme.of(context).textTheme.bodySmall),
        AppTextField(label: 'Category name', controller: _name, validator: required),
        if (used)
          Text(
            'Type: ${categoryTypes[_type]}. It is used on bills, so the type cannot be changed.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          StatusChoice(
            label: 'Type',
            options: categoryTypes,
            value: _type,
            onChanged: (value) => setState(() => _type = value),
          ),
        if (_before != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Active'),
            subtitle: const Text('Inactive categories are not offered on new expenses. Old bills keep them.'),
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
      ],
      saveLabel: 'Save category',
      onSave: _save,
    );
  }
}
