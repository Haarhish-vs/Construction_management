import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../plots/plot_providers.dart';
import 'expenses_screen.dart';

/// A plot's own expenses: its totals for all time, today, this month and any dates, by category and material.
class PlotExpensesScreen extends ConsumerWidget {
  const PlotExpensesScreen({super.key, required this.plotId});

  final String plotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(plotProvider(plotId)).value?.data.plot.name;
    return ExpensesScreen(plotId: plotId, plotName: name);
  }
}
