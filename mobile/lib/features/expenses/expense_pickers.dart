import 'package:flutter/material.dart' hide Material;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../catalog/catalog_models.dart';
import '../customers/pickers.dart';
import '../plots/plot_models.dart';
import 'expense_models.dart';

/// A plot to pick, or one of the two special choices. [id] null is "all plots", [generalPlot] is the company.
class PlotChoice {
  const PlotChoice(this.id, this.name, this.detail);

  final String? id;
  final String name, detail;
}

/// Plots found by name, with the "all plots" and company choices first when nothing is typed (or when they match).
Future<List<PlotChoice>> findPlotChoices(WidgetRef ref, String search, {required bool includeAll}) async {
  final list = PlotList.fromJson(
    await ref.read(plotsApiProvider).list((search: search, status: null, project: null), 1),
  );
  final term = search.toLowerCase();
  return [
    if (includeAll && search.isEmpty) const PlotChoice(null, 'All plots', 'Every plot and the company'),
    if (search.isEmpty || 'general company expense'.contains(term))
      const PlotChoice(generalPlot, 'General company expense', 'Not for any plot'),
    for (final plot in list.items.where((p) => p.status != 'cancelled'))
      PlotChoice(plot.id, plot.name, plot.owner.name),
  ];
}

Future<PlotChoice?> pickPlot(BuildContext context, WidgetRef ref, {required bool includeAll}) => pickFrom<PlotChoice>(
  context,
  title: includeAll ? 'Filter by plot' : 'Choose the plot',
  find: (search) => findPlotChoices(ref, search, includeAll: includeAll),
  name: (choice) => choice.name,
  detail: (choice) => choice.detail,
);

/// Materials found by name, optionally within one category. Only active ones are offered on a new bill.
Future<Material?> pickMaterial(BuildContext context, WidgetRef ref, {String? categoryId, bool activeOnly = true}) =>
    pickFrom<Material>(
      context,
      title: 'Choose the material',
      find: (search) async => MaterialList.fromJson(
        await ref.read(catalogApiProvider).materials((
          search: search,
          status: activeOnly ? 'active' : 'all',
          categoryId: categoryId,
        ), 1),
      ).items,
      name: (material) => material.name,
      detail: (material) => [material.categoryName, ?material.unit].join(' · '),
    );
