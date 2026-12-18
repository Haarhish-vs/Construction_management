import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/widgets/connection_banner.dart';
import '../auth/auth_controller.dart';

/// Bottom navigation. Each tab keeps its own page stack.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  // The connection may have changed while the app was in the background.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () async {
        await ref.read(connectionProvider.notifier).check();
        if (mounted) await ref.read(authProvider.notifier).revalidate();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    return Scaffold(
      body: shell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConnectionBanner(
            status: ref.watch(connectionProvider),
            onRetry: () => ref.read(connectionProvider.notifier).check(),
          ),
          NavigationBar(
            selectedIndex: shell.currentIndex,
            // Tapping the open tab again returns to its first page.
            onDestinationSelected: (index) => shell.goBranch(index, initialLocation: index == shell.currentIndex),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.apartment_outlined), label: 'Plots'),
              NavigationDestination(icon: Icon(Icons.list_alt), label: 'Expenses'),
              NavigationDestination(icon: Icon(Icons.groups_outlined), label: 'Parties'),
              NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Reports'),
            ],
          ),
        ],
      ),
    );
  }
}
