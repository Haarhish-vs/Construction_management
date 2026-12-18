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

/// Adds a material, or edits the one with [id].
class MaterialFormScreen extends ConsumerWidget {
  const MaterialFormScreen({super.key, this.id});

  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(id == null ? 'Add material' : 'Edit material')),
      body: body,
    );
    if (id == null) return page(const _Form());
    final value = ref.watch(materialProvider(id!));
    final material = value.value?.data;
    if (material != null) return page(_Form(before: material));
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(materialProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.before});

  final Material? before;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final Material? _before = widget.before;
  late final _name = TextEditingController(text: _before?.name);
  late final _unit = TextEditingController(text: _before?.unit);
  late String? _category = _before?.categoryId;
  late bool _active = _before?.isActive ?? true;

  @override
  void dispose() {
    _name.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _save() => send(() async {
    final messenger = ScaffoldMessenger.of(context);
    final api = ref.read(catalogApiProvider);
    final before = _before;
    final body = {'name': _name.text.trim(), 'categoryId': _category, 'unit': _unit.text.trim()};
    if (before == null) {
      await api.createMaterial(body);
    } else {
      await api.updateMaterial(before.id, {...body, 'isActive': _active});
    }
    if (!mounted) return;
    await catalogChanged(ref);
    messenger.showSnackBar(const SnackBar(content: Text('Material saved')));
    if (mounted) context.pop();
  });

  @override
  Widget build(BuildContext context) {
    final choices = ref.watch(categoryChoicesProvider).value?.data.items ?? const <Category>[];
    final units = ref.watch(unitsProvider).value ?? const <String>[];
    // Materials go under material and other categories that are switched on, and under their current one.
    final offered = choices.where((c) => c.id == _before?.categoryId || (c.isActive && c.type != 'labour')).toList();
    final text = Theme.of(context).textTheme;
    return formBody(
      [
        Text('Pick a category and unit', style: text.bodySmall),
        AppTextField(label: 'Material name', controller: _name, validator: required),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Category', style: text.labelLarge),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: offered.any((c) => c.id == _category) ? _category : null,
              isExpanded: true,
              hint: Text(choices.isEmpty ? 'No categories yet' : 'Choose a category'),
              validator: (value) => value == null ? 'Choose a category' : null,
              items: [for (final c in offered) DropdownMenuItem(value: c.id, child: Text(c.name))],
              onChanged: (value) => _category = value,
            ),
          ],
        ),
        AppTextField(label: 'Unit (for example bags, kg)', controller: _unit),
        if (units.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              for (final unit in units)
                ActionChip(label: Text(unit), onPressed: () => setState(() => _unit.text = unit)),
            ],
          ),
        if (_before != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Active'),
            subtitle: const Text('Inactive materials are not offered on new expenses. Old bills keep them.'),
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
      ],
      saveLabel: 'Save material',
      onSave: _save,
    );
  }
}
