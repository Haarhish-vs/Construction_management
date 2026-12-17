import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/home/home_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/shell/placeholder_screen.dart';
import '../features/splash/splash_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  StatefulShellBranch tab(String path, GoRouterWidgetBuilder builder) => StatefulShellBranch(
    routes: [GoRoute(path: path, builder: builder)],
  );

  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          tab('/home', (context, state) => const HomeScreen()),
          tab('/plots', (context, state) => const PlaceholderScreen(title: 'Plots')),
          tab('/expenses', (context, state) => const PlaceholderScreen(title: 'Expenses')),
          tab('/parties', (context, state) => const PlaceholderScreen(title: 'Parties')),
          tab('/reports', (context, state) => const PlaceholderScreen(title: 'Reports')),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
