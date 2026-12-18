import 'package:flutter/material.dart';

import 'supplier_reminder_form.dart';

/// Adds a supplier payment reminder.
class SupplierReminderFormScreen extends StatelessWidget {
  const SupplierReminderFormScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add supplier payment reminder')),
    body: const SupplierReminderForm(),
  );
}
