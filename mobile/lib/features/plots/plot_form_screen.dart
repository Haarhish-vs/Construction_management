import 'package:flutter/material.dart' hide required;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/error_view.dart';
import 'form_widgets.dart';
import 'plot_models.dart';
import 'plot_providers.dart';

const _units = ['sq ft', 'cent', 'ground', 'sq m', 'acre'];

/// Adds a plot, or edits the one with [id].
class PlotFormScreen extends ConsumerWidget {
  const PlotFormScreen({super.key, this.id});

  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = id == null ? 'Add plot' : 'Edit plot';
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: body,
    );
    if (id == null) return page(const _Form());
    final value = ref.watch(plotProvider(id!));
    // The first copy fills the form; a later refresh must not overwrite what is being typed.
    final detail = value.value?.data;
    if (detail != null) return page(_Form(detail: detail));
    if (value.hasError) {
      return page(
        Center(
          child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(plotProvider(id!))),
        ),
      );
    }
    return page(const AppLoader());
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.detail});

  final PlotDetail? detail;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with FormSending {
  late final PlotDetail? _before = widget.detail;
  late final _name = TextEditingController(text: _before?.plot.name);
  late final _ownerName = TextEditingController(text: _before?.plot.owner.name);
  late final _ownerPhone = TextEditingController(text: _before?.plot.owner.phone);
  late final _location = TextEditingController(text: _before?.plot.location);
  late final _area = TextEditingController(text: _before?.areaValue?.replaceFirst(RegExp(r'\.?0+$'), ''));
  late final _budget = TextEditingController(text: _trimmed(_before?.plot.constructionBudget));
  late final _estimate = TextEditingController(text: _trimmed(_before?.plot.finalEstimate));
  late final _notes = TextEditingController(text: _before?.notes);
  late String _unit = _before?.areaUnit ?? _units.first;
  late String _status = _before?.plot.status ?? 'active';

  /// "500000.00" is edited as 500000, and a budget of zero is an empty field.
  static String _trimmed(String? amount) =>
      amount == null || amount == '0.00' ? '' : amount.replaceFirst(RegExp(r'\.00$'), '');

  @override
  void dispose() {
    for (final c in [_name, _ownerName, _ownerPhone, _location, _area, _budget, _estimate, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseOwner() async {
    // Otherwise the keyboard comes back over the form when the list closes.
    FocusManager.instance.primaryFocus?.unfocus();
    final owner = await showModalBottomSheet<Owner>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (context) => const _Owners(),
    );
    if (owner == null || !mounted) return;
    _ownerName.text = owner.name;
    _ownerPhone.text = owner.phone;
  }

  void _save() => send(() async {
    String? optional(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final area = amountText(_area.text);
    final body = {
      'name': _name.text.trim(),
      'ownerName': _ownerName.text.trim(),
      'ownerPhone': _ownerPhone.text.trim(),
      'location': optional(_location),
      'areaValue': area,
      'areaUnit': area == null ? null : _unit,
      'constructionBudget': amountText(_budget.text),
      'finalEstimate': amountText(_estimate.text),
      'status': _status,
      'notes': optional(_notes),
    };
    final api = ref.read(plotsApiProvider);
    final before = _before;
    final saved = before == null ? await api.createPlot(body) : await api.updatePlot(before.plot.id, body);
    if (!mounted) return;
    await plotsChanged(ref, detail: saved);
    if (!mounted) return;
    context.go('/plots/${PlotDetail.fromJson(saved).plot.id}');
  });

  @override
  Widget build(BuildContext context) {
    // A cancelled plot is how a plot is removed, so it is offered only when editing.
    final statuses = {...plotStatuses};
    if (_before == null) statuses.remove('cancelled');
    return formBody(
      [
        AppTextField(
          label: 'Plot number or name',
          controller: _name,
          validator: required,
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          label: 'Customer (owner) name',
          controller: _ownerName,
          validator: required,
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          label: 'Customer phone',
          controller: _ownerPhone,
          keyboardType: TextInputType.phone,
          validator: (value) => RegExp(r'^\+?\d{7,15}$').hasMatch((value ?? '').replaceAll(RegExp(r'[\s()-]'), ''))
              ? null
              : 'Enter a phone number of 7 to 15 digits',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _chooseOwner,
            icon: const Icon(Icons.person_search_outlined),
            label: const Text('Choose an existing owner'),
          ),
        ),
        AppTextField(label: 'Plot address', controller: _location, maxLines: 2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: AppTextField(
                label: 'Area (optional)',
                controller: _area,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (value) {
                  final text = amountText(value ?? '');
                  final ok =
                      text == null ||
                      (RegExp(r'^\d{1,9}(\.\d{1,3})?$').hasMatch(text) && text.contains(RegExp('[1-9]')));
                  return ok ? null : 'Enter a number';
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Unit', style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _unit,
                    isExpanded: true,
                    items: [
                      for (final unit in {..._units, _unit}) DropdownMenuItem(value: unit, child: Text(unit)),
                    ],
                    onChanged: (value) => _unit = value!,
                  ),
                ],
              ),
            ),
          ],
        ),
        AppTextField(
          label: 'Construction budget (₹, optional)',
          controller: _budget,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: optionalAmount,
        ),
        AppTextField(
          label: 'Final estimate (₹, optional)',
          controller: _estimate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: optionalAmount,
        ),
        StatusChoice(
          label: 'Plot status',
          options: statuses,
          value: _status,
          onChanged: (value) => setState(() => _status = value),
        ),
        AppTextField(label: 'Notes (optional)', controller: _notes, maxLines: 3),
      ],
      saveLabel: 'Save plot',
      onSave: _save,
    );
  }
}

/// Owners already on record, to avoid typing one twice.
class _Owners extends ConsumerStatefulWidget {
  const _Owners();

  @override
  ConsumerState<_Owners> createState() => _OwnersState();
}

class _OwnersState extends ConsumerState<_Owners> {
  late Future<List<Owner>> _owners = ref.read(plotsApiProvider).owners('');

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: 420,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                decoration: const InputDecoration(hintText: 'Search name or phone', prefixIcon: Icon(Icons.search)),
                onChanged: (value) => setState(() => _owners = ref.read(plotsApiProvider).owners(value.trim())),
              ),
            ),
            Expanded(
              child: FutureBuilder(
                future: _owners,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    final error = snapshot.error;
                    return Center(child: Text(error is ApiException ? error.message : 'Owners could not be read.'));
                  }
                  final owners = snapshot.data;
                  if (owners == null) return const AppLoader();
                  if (owners.isEmpty) return const Center(child: Text('No owners found.'));
                  return ListView(
                    children: [
                      for (final owner in owners)
                        ListTile(
                          title: Text(owner.name),
                          subtitle: Text(owner.phone),
                          onTap: () => Navigator.pop(context, owner),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
