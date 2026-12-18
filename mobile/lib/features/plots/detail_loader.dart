import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/app_loader.dart';
import '../../core/widgets/error_view.dart';
import 'plot_models.dart';
import 'plot_providers.dart';

/// A page that needs a plot's details before its form can be shown.
class PlotFormPage extends ConsumerWidget {
  const PlotFormPage({super.key, required this.plotId, required this.title, required this.builder});

  final String plotId;
  final String title;
  final Widget Function(PlotDetail detail) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(plotProvider(plotId));
    final detail = value.value?.data;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: detail != null
          ? builder(detail)
          : value.hasError
          ? Center(
              child: ErrorView(error: value.error!, onRetry: () => ref.invalidate(plotProvider(plotId))),
            )
          : const AppLoader(),
    );
  }
}
