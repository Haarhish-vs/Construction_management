import 'package:flutter/material.dart';

import '../labour/workers_view.dart';
import '../suppliers/suppliers_view.dart';
import 'customers_view.dart';

/// The Parties tab of the reference screens. Customers, Suppliers and Workers.
class PartiesScreen extends StatefulWidget {
  const PartiesScreen({super.key});

  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen> {
  var _tab = 'Customers';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Parties')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                for (final tab in ['Suppliers', 'Workers', 'Customers'])
                  ChoiceChip(label: Text(tab), selected: _tab == tab, onSelected: (_) => setState(() => _tab = tab)),
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              'Customers' => const CustomersView(),
              'Suppliers' => const SuppliersView(),
              _ => const WorkersView(),
            },
          ),
        ],
      ),
    );
  }
}
