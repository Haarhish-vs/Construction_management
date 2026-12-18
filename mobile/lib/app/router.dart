import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_controller.dart';
import '../features/auth/login_screen.dart';
import '../features/dashboard/dashboard_list_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/customers/customer_detail_screen.dart';
import '../features/customers/customer_form_screen.dart';
import '../features/customers/parties_screen.dart';
import '../features/plots/plot_detail_screen.dart';
import '../features/plots/plot_form_screen.dart';
import '../features/plots/plots_screen.dart';
import '../features/plots/project_form_screen.dart';
import '../features/plots/stage_form_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/shell/placeholder_screen.dart';
import '../features/splash/splash_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  StatefulShellBranch tab(String path, GoRouterWidgetBuilder builder) => StatefulShellBranch(
    routes: [GoRoute(path: path, builder: builder)],
  );

  final authChanged = ValueNotifier(0);
  ref.listen(authProvider, (_, _) => authChanged.value++);

  final router = GoRouter(
    refreshListenable: authChanged,
    // Every address is checked here, so no screen is reachable without a session.
    redirect: (context, state) {
      final at = state.matchedLocation;
      return switch (ref.read(authProvider)) {
        AuthRestoring() => at == '/' ? null : '/',
        SignedOut() => at == '/login' ? null : '/login',
        SignedIn() => at == '/' || at == '/login' ? '/home' : null,
      };
    },
    routes: [
      GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const DashboardScreen(),
                routes: [
                  GoRoute(path: 'transactions', builder: (context, state) => const TransactionsScreen()),
                  GoRoute(path: 'upcoming', builder: (context, state) => const UpcomingScreen()),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/plots',
                builder: (context, state) => const PlotsScreen(),
                routes: [
                  GoRoute(path: 'new', builder: (context, state) => const PlotFormScreen()),
                  GoRoute(
                    path: ':id',
                    builder: (context, state) => PlotDetailScreen(id: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (context, state) => PlotFormScreen(id: state.pathParameters['id']),
                      ),
                      GoRoute(
                        path: 'project',
                        builder: (context, state) => ProjectFormScreen(plotId: state.pathParameters['id']!),
                      ),
                      GoRoute(
                        path: 'stage',
                        builder: (context, state) => StageFormScreen(plotId: state.pathParameters['id']!),
                        routes: [
                          GoRoute(
                            path: ':stageId',
                            builder: (context, state) => StageFormScreen(
                              plotId: state.pathParameters['id']!,
                              stageId: state.pathParameters['stageId'],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          tab('/expenses', (context, state) => const PlaceholderScreen(title: 'Expenses')),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/parties',
                builder: (context, state) => const PartiesScreen(),
                routes: [
                  GoRoute(path: 'customers/new', builder: (context, state) => const CustomerFormScreen()),
                  GoRoute(
                    path: 'customers/:id',
                    builder: (context, state) => CustomerDetailScreen(id: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (context, state) => CustomerFormScreen(id: state.pathParameters['id']),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          tab('/reports', (context, state) => const PlaceholderScreen(title: 'Reports')),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  ref.onDispose(authChanged.dispose);
  return router;
});
