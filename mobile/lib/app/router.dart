import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/accounts/account_detail_screen.dart';
import '../features/accounts/account_form_screen.dart';
import '../features/accounts/accounts_screen.dart';
import '../features/accounts/money_forms.dart';
import '../features/auth/auth_controller.dart';
import '../features/auth/login_screen.dart';
import '../features/dashboard/dashboard_list_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/catalog/catalog_screen.dart';
import '../features/catalog/category_form_screen.dart';
import '../features/catalog/material_form_screen.dart';
import '../features/customers/customer_detail_screen.dart';
import '../features/diary/diary_detail_screen.dart';
import '../features/diary/diary_form_screen.dart';
import '../features/diary/diary_screen.dart';
import '../features/expenses/expense_detail_screen.dart';
import '../features/expenses/expense_form_screen.dart';
import '../features/expenses/expenses_screen.dart';
import '../features/expenses/plot_expenses_screen.dart';
import '../features/customers/customer_form_screen.dart';
import '../features/customers/parties_screen.dart';
import '../features/labour/assign_workers_screen.dart';
import '../features/labour/attendance_screen.dart';
import '../features/labour/day_detail_screen.dart';
import '../features/labour/days_screen.dart';
import '../features/labour/labour_screen.dart';
import '../features/labour/wage_payment_detail_screen.dart';
import '../features/labour/wage_payment_form_screen.dart';
import '../features/labour/wage_payments_screen.dart';
import '../features/labour/wages_screen.dart';
import '../features/labour/worker_detail_screen.dart';
import '../features/labour/worker_form_screen.dart';
import '../features/plots/plot_detail_screen.dart';
import '../features/plots/plot_form_screen.dart';
import '../features/plots/plots_screen.dart';
import '../features/plots/project_form_screen.dart';
import '../features/plots/stage_form_screen.dart';
import '../features/reports/expense_reports_screen.dart';
import '../features/reports/other_reports_screens.dart';
import '../features/reports/overview_report_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/schedules/schedule_detail_screen.dart';
import '../features/schedules/schedule_form_screen.dart';
import '../features/schedules/schedules_screen.dart';
import '../features/schedules/supplier_reminder_form_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/suppliers/payment_detail_screen.dart';
import '../features/suppliers/payment_form_screen.dart';
import '../features/suppliers/payments_screen.dart';
import '../features/suppliers/supplier_detail_screen.dart';
import '../features/suppliers/supplier_form_screen.dart';
import '../features/splash/splash_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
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
      GoRoute(
        path: '/accounts',
        builder: (context, state) => const AccountsScreen(),
        routes: [
          GoRoute(path: 'new', builder: (context, state) => const AccountFormScreen()),
          GoRoute(
            path: 'money-in',
            builder: (context, state) => MoneyInScreen(accountId: state.uri.queryParameters['accountId']),
          ),
          GoRoute(
            path: 'transfer',
            builder: (context, state) => TransferScreen(fromId: state.uri.queryParameters['from']),
          ),
          GoRoute(
            path: 'adjust',
            builder: (context, state) => AdjustmentScreen(accountId: state.uri.queryParameters['accountId']),
          ),
          GoRoute(
            path: ':id',
            builder: (context, state) => AccountDetailScreen(id: state.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (context, state) => AccountFormScreen(id: state.pathParameters['id']),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/schedules',
        builder: (context, state) => SchedulesScreen(initialView: state.uri.queryParameters['view'] ?? 'upcoming'),
        routes: [
          GoRoute(
            path: 'new',
            builder: (context, state) => ScheduleFormScreen(
              plotId: state.uri.queryParameters['plotId'],
              date: state.uri.queryParameters['date'],
            ),
          ),
          GoRoute(path: 'supplier/new', builder: (context, state) => const SupplierReminderFormScreen()),
          GoRoute(
            path: ':id',
            builder: (context, state) => ScheduleDetailScreen(id: state.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (context, state) => ScheduleFormScreen(id: state.pathParameters['id']),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/diary',
        builder: (context, state) => const DiaryScreen(),
        routes: [
          GoRoute(
            path: 'new',
            builder: (context, state) => DiaryFormScreen(plotId: state.uri.queryParameters['plotId']),
          ),
          GoRoute(
            path: ':id',
            builder: (context, state) => DiaryDetailScreen(id: state.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (context, state) => DiaryFormScreen(id: state.pathParameters['id']),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/catalog',
        builder: (context, state) => const CatalogScreen(),
        routes: [
          GoRoute(path: 'category/new', builder: (context, state) => const CategoryFormScreen()),
          GoRoute(
            path: 'category/:id',
            builder: (context, state) => CategoryFormScreen(id: state.pathParameters['id']),
          ),
          GoRoute(path: 'material/new', builder: (context, state) => const MaterialFormScreen()),
          GoRoute(
            path: 'material/:id',
            builder: (context, state) => MaterialFormScreen(id: state.pathParameters['id']),
          ),
        ],
      ),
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
                        path: 'expenses',
                        builder: (context, state) => PlotExpensesScreen(plotId: state.pathParameters['id']!),
                      ),
                      GoRoute(
                        path: 'labour',
                        builder: (context, state) => LabourScreen(plotId: state.pathParameters['id']),
                      ),
                      GoRoute(
                        path: 'schedules',
                        builder: (context, state) => SchedulesScreen(plotId: state.pathParameters['id']),
                      ),
                      GoRoute(
                        path: 'diary',
                        builder: (context, state) => DiaryScreen(plotId: state.pathParameters['id']),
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
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/expenses',
                builder: (context, state) => const ExpensesScreen(),
                routes: [
                  GoRoute(
                    path: 'new',
                    builder: (context, state) => ExpenseFormScreen(plotId: state.uri.queryParameters['plotId']),
                  ),
                  GoRoute(
                    path: ':id',
                    builder: (context, state) => ExpenseDetailScreen(id: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (context, state) => ExpenseFormScreen(id: state.pathParameters['id']),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/parties',
                builder: (context, state) => const PartiesScreen(),
                routes: [
                  GoRoute(path: 'suppliers/new', builder: (context, state) => const SupplierFormScreen()),
                  GoRoute(
                    path: 'suppliers/:id',
                    builder: (context, state) => SupplierDetailScreen(id: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (context, state) => SupplierFormScreen(id: state.pathParameters['id']),
                      ),
                      GoRoute(
                        path: 'pay',
                        builder: (context, state) => PaymentFormScreen(id: state.pathParameters['id']!),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'payments',
                    builder: (context, state) => const PaymentsScreen(),
                    routes: [
                      GoRoute(
                        path: ':id',
                        builder: (context, state) => PaymentDetailScreen(id: state.pathParameters['id']!),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'labour',
                    builder: (context, state) => LabourScreen(plotId: state.uri.queryParameters['plotId']),
                    routes: [
                      GoRoute(
                        path: 'workers/new',
                        builder: (context, state) => WorkerFormScreen(plotId: state.uri.queryParameters['plotId']),
                      ),
                      GoRoute(
                        path: 'workers/:id',
                        builder: (context, state) => WorkerDetailScreen(id: state.pathParameters['id']!),
                        routes: [
                          GoRoute(
                            path: 'edit',
                            builder: (context, state) => WorkerFormScreen(id: state.pathParameters['id']),
                          ),
                          GoRoute(
                            path: 'pay',
                            builder: (context, state) => WagePaymentFormScreen(id: state.pathParameters['id']!),
                          ),
                        ],
                      ),
                      GoRoute(
                        path: 'assign',
                        builder: (context, state) => AssignWorkersScreen(plotId: state.uri.queryParameters['plotId']!),
                      ),
                      GoRoute(
                        path: 'attendance',
                        builder: (context, state) => AttendanceScreen(plotId: state.uri.queryParameters['plotId']),
                        routes: [
                          GoRoute(
                            path: ':id',
                            builder: (context, state) => AttendanceScreen(id: state.pathParameters['id']),
                          ),
                        ],
                      ),
                      GoRoute(
                        path: 'days',
                        builder: (context, state) => DaysScreen(plotId: state.uri.queryParameters['plotId']),
                        routes: [
                          GoRoute(
                            path: ':id',
                            builder: (context, state) => DayDetailScreen(id: state.pathParameters['id']!),
                          ),
                        ],
                      ),
                      GoRoute(
                        path: 'wages',
                        builder: (context, state) => WagesScreen(plotId: state.uri.queryParameters['plotId']),
                      ),
                      GoRoute(
                        path: 'payments',
                        builder: (context, state) => WagePaymentsScreen(plotId: state.uri.queryParameters['plotId']),
                        routes: [
                          GoRoute(
                            path: ':id',
                            builder: (context, state) => WagePaymentDetailScreen(id: state.pathParameters['id']!),
                          ),
                        ],
                      ),
                    ],
                  ),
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
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/reports',
                builder: (context, state) => const ReportsScreen(),
                routes: [
                  GoRoute(path: 'overview', builder: (context, state) => const OverviewReportScreen()),
                  GoRoute(
                    path: 'expenses',
                    builder: (context, state) =>
                        ExpenseReportsScreen(view: state.uri.queryParameters['view'] ?? 'dates'),
                  ),
                  GoRoute(path: 'labour', builder: (context, state) => const LabourReportScreen()),
                  GoRoute(path: 'suppliers', builder: (context, state) => const SupplierReportScreen()),
                  GoRoute(
                    path: 'accounts',
                    builder: (context, state) => const AccountsReportScreen(),
                    routes: [
                      GoRoute(
                        path: ':id',
                        builder: (context, state) => AccountStatementScreen(
                          id: state.pathParameters['id']!,
                          from: state.uri.queryParameters['from'],
                          to: state.uri.queryParameters['to'],
                        ),
                      ),
                    ],
                  ),
                  GoRoute(path: 'progress', builder: (context, state) => const ProgressReportScreen()),
                  GoRoute(path: 'schedules', builder: (context, state) => const SchedulesReportScreen()),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  ref.onDispose(authChanged.dispose);
  return router;
});
