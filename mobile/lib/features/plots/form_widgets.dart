import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/widgets/app_button.dart';
import 'plot_widgets.dart';

String? required(String? value) => (value ?? '').trim().isEmpty ? 'Required' : null;

/// Money typed by hand: commas are dropped; empty becomes null.
String? amountText(String typed) {
  final text = typed.replaceAll(RegExp('[,₹ ]'), '');
  return text.isEmpty ? null : text;
}

String? optionalAmount(String? value) {
  final text = amountText(value ?? '');
  if (text == null) return null;
  return RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(text) ? null : 'Enter an amount such as 500000';
}

/// Sends a form once, and keeps the server's refusal on screen.
mixin FormSending<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final formKey = GlobalKey<FormState>();
  var sending = false;
  ApiException? failure;

  Future<void> send(Future<void> Function() write) async {
    if (sending || !formKey.currentState!.validate()) return;
    setState(() {
      sending = true;
      failure = null;
    });
    try {
      await write();
    } on ApiException catch (error) {
      if (mounted) setState(() => failure = error);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  /// The form's fields, then the refusal and the save button.
  Widget formBody(List<Widget> fields, {required String saveLabel, required VoidCallback onSave}) {
    final online = ref.watch(isOnlineProvider);
    return Form(
      key: formKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final field in fields) ...[field, const SizedBox(height: 16)],
            if (failure != null) ...[FormError(failure!), const SizedBox(height: 12)],
            if (!online) const OfflineNote(),
            AppButton(label: saveLabel, loading: sending, onPressed: online ? onSave : null),
          ],
        ),
      ),
    );
  }
}

/// One status out of a few, as chips.
class StatusChoice extends StatelessWidget {
  const StatusChoice({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final Map<String, String> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final MapEntry(:key, value: name) in options.entries)
            ChoiceChip(label: Text(name), selected: value == key, onSelected: (_) => onChanged(key)),
        ],
      ),
    ],
  );
}

/// A calendar date that may be left empty. Values are `YYYY-MM-DD`.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.noFuture = false,
    this.noPast = false,
    this.clearable = true,
  });

  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool noFuture;

  /// True when only today and later can be picked. A date already in the past stays as it is until it is changed.
  final bool noPast;

  /// False for a date that must be set: it can then only be changed, not cleared.
  final bool clearable;

  Future<void> _pick(BuildContext context) async {
    final last = noFuture ? DateTime.now() : DateTime(2100);
    final current = value == null ? DateTime.now() : DateTime.parse(value!);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = noPast ? (current.isBefore(today) ? current : today) : DateTime(2000);
    final date = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDate: current.isAfter(last) ? last : current,
    );
    if (date != null) onChanged(DateFormat('yyyy-MM-dd').format(date));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 8),
      InkWell(
        onTap: () => _pick(context),
        child: InputDecorator(
          decoration: InputDecoration(
            suffixIcon: value == null || !clearable
                ? const Icon(Icons.calendar_today_outlined)
                : IconButton(tooltip: 'Clear $label', icon: const Icon(Icons.close), onPressed: () => onChanged(null)),
          ),
          child: Text(value == null ? 'Not set' : formatDate(value!)),
        ),
      ),
    ],
  );
}
