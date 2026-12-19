import 'dart:async';

import 'package:construction_management/app/app.dart';
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/core/theme/app_colors.dart';
import 'package:construction_management/core/theme/app_theme.dart';
import 'package:construction_management/core/widgets/app_button.dart';
import 'package:construction_management/core/widgets/app_text_field.dart';
import 'package:construction_management/features/splash/splash_screen.dart';
import 'package:construction_management/app/router.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/features/auth/auth_controller.dart';
import 'package:drift/native.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'catalog_fakes.dart';
import 'expense_fakes.dart';
import 'diary_fakes.dart';
import 'account_fakes.dart';
import 'report_fakes.dart';
import 'schedule_fakes.dart';
import 'package:construction_management/features/schedules/reminder_providers.dart';
import 'labour_fakes.dart';
import 'supplier_fakes.dart';
import 'customer_fakes.dart';
import 'helpers.dart';
import 'plot_fakes.dart';

export 'helpers.dart' show FakeAuthApi, FakeDashboardApi;

Widget themed(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: child),
);

late MemoryTokens tokens;
late FakeAuthApi auth;
late FakeDashboardApi dashboard;
late FakePlotsApi plotsApi;
late FakeCustomersApi customersApi;
late FakeCatalogApi catalogApi;
late FakeExpensesApi expensesApi;
late FakeSuppliersApi suppliersApi;
late FakeLabourApi labourApi;

/// Reset for every test here; the other test files leave it as it is.
FakeDiaryApi diaryApi = FakeDiaryApi();
FakeSchedulesApi schedulesApi = FakeSchedulesApi();
FakeNotificationPlatform notifications = FakeNotificationPlatform();
FakeReportsApi reportsApi = FakeReportsApi();
FakeAccountsApi accountsApi = FakeAccountsApi();

/// Starts the app, by default with a stored session, and waits for the splash screen to finish.
Future<void> pumpApp(
  WidgetTester tester,
  Future<void> Function() ping, {
  bool network = true,
  bool signedIn = true,
  String? token,
  AppDatabase? saved,
}) async {
  // A tall phone, so all of each screen is laid out.
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(412, 1100);
  addTearDown(tester.view.reset);
  tokens = MemoryTokens()..token = token ?? (signedIn ? testToken() : null);
  final database = saved ?? AppDatabase(NativeDatabase.memory());
  if (saved == null) addTearDown(database.close);
  await tester.pumpWidget(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        appConfigProvider.overrideWithValue(testConfig),
        tokenStorageProvider.overrideWithValue(tokens),
        authApiProvider.overrideWithValue(auth),
        databaseProvider.overrideWithValue(database),
        networkSourceProvider.overrideWithValue(FakeNetwork(network)),
        serverPingProvider.overrideWithValue(ping),
        dashboardApiProvider.overrideWithValue(dashboard),
        plotsApiProvider.overrideWithValue(plotsApi),
        customersApiProvider.overrideWithValue(customersApi),
        catalogApiProvider.overrideWithValue(catalogApi),
        expensesApiProvider.overrideWithValue(expensesApi),
        suppliersApiProvider.overrideWithValue(suppliersApi),
        labourApiProvider.overrideWithValue(labourApi),
        diaryApiProvider.overrideWithValue(diaryApi),
        schedulesApiProvider.overrideWithValue(schedulesApi),
        reportsApiProvider.overrideWithValue(reportsApi),
        accountsApiProvider.overrideWithValue(accountsApi),
        notificationPlatformProvider.overrideWithValue(notifications),
      ],
      child: const App(),
    ),
  );
  expect(find.text('CONSTRUCTION MANAGEMENT'), findsOneWidget);
  await tester.pump(const Duration(milliseconds: 1200));
  await tester.pumpAndSettle();
}

Future<void> openAccount(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Account'));
  await tester.pumpAndSettle();
}

Future<void> up() async {}

Future<void> down() async => throw StateError('down');

Future<void> typeAndSignIn(WidgetTester tester, String email, String password) async {
  await tester.enterText(find.byType(EditableText).first, email);
  await tester.enterText(find.byType(EditableText).last, password);
  await tester.ensureVisible(find.text('Sign in'));
  await tester.pump();
  await tester.tap(find.text('Sign in'));
  await tester.pump();
}

/// Disposes the app, which stops the offline retry timer.
Future<void> close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

GoRouter routerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(App))).read(routerProvider);

void main() {
  setUp(() {
    auth = FakeAuthApi();
    dashboard = FakeDashboardApi();
    plotsApi = FakePlotsApi();
    customersApi = FakeCustomersApi();
    catalogApi = FakeCatalogApi();
    expensesApi = FakeExpensesApi();
    suppliersApi = FakeSuppliersApi();
    labourApi = FakeLabourApi();
    diaryApi = FakeDiaryApi();
    schedulesApi = FakeSchedulesApi();
    notifications = FakeNotificationPlatform();
    reportsApi = FakeReportsApi();
    accountsApi = FakeAccountsApi();
  });

  test('theme uses the reference colours and fonts', () {
    final theme = AppTheme.light();
    expect(AppColors.navy, const Color(0xFF01081B));
    expect(AppColors.navySecondary, const Color(0xFF0F1D36));
    expect(AppColors.gold, const Color(0xFFE4B543));
    expect(theme.scaffoldBackgroundColor, const Color(0xFFF4F6F8));
    expect(theme.textTheme.titleLarge!.fontFamily, 'Montserrat');
    expect(theme.textTheme.bodyMedium!.fontFamily, 'Inter');
  });

  testWidgets('splash leads to home, and the five tabs open', (tester) async {
    await pumpApp(tester, () async {});
    expect(find.text('Total expenses · All time'), findsOneWidget);
    await tester.tap(find.text('Plots').last);
    await tester.pumpAndSettle();
    expect(find.text('Add plot'), findsOneWidget);
    await tester.tap(find.text('Parties').last);
    await tester.pumpAndSettle();
    expect(find.text('Add customer'), findsOneWidget);
    await tester.tap(find.text('Expenses').last);
    await tester.pumpAndSettle();
    expect(find.text('Add expense'), findsOneWidget);
    await tester.tap(find.text('Reports').last);
    await tester.pumpAndSettle();
    expect(find.text('Plot-wise expenses'), findsOneWidget);
  });

  testWidgets('the dashboard names an unreachable server and can try again', (tester) async {
    var calls = 0;
    dashboard.failure = const ApiException(ApiFailure.network, 'Cannot reach the server.');
    await pumpApp(tester, () async {
      calls++;
      throw StateError('internal detail');
    });
    expect(find.text('Cannot reach the server.'), findsOneWidget);
    expect(find.text('Cannot reach the server. Offline: saved data is view only.'), findsOneWidget);
    expect(find.textContaining('internal detail'), findsNothing);
    expect(calls, greaterThan(0));
    dashboard.failure = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('₹2,40,000'), findsWidgets);
    await close(tester);
  });

  testWidgets('no network is named as such, and the banner clears on recovery', (tester) async {
    var reachable = false;
    await pumpApp(tester, () async {
      if (!reachable) throw StateError('down');
    }, network: false);
    expect(find.text('No internet connection. Offline: saved data is view only.'), findsOneWidget);
    reachable = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('saved data is view only'), findsNothing);
    expect(find.textContaining('Up to date'), findsOneWidget);
  });

  testWidgets('without a session every address leads to sign in', (tester) async {
    await pumpApp(tester, up, signedIn: false);
    expect(find.text('Admin sign in'), findsOneWidget);
    for (final path in ['/', '/home', '/plots', '/expenses', '/parties', '/reports', '/nothing']) {
      routerOf(tester).go(path);
      await tester.pumpAndSettle();
      expect(find.text('Admin sign in'), findsOneWidget, reason: path);
      expect(find.byType(NavigationBar), findsNothing, reason: path);
    }
    expect(auth.calls, isEmpty);
  });

  testWidgets('empty and malformed input is explained and never sent', (tester) async {
    await pumpApp(tester, up, signedIn: false);
    await typeAndSignIn(tester, '', '');
    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
    await typeAndSignIn(tester, 'admin@nowhere', 'x' * 73);
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Password is too long'), findsOneWidget);
    expect(auth.calls, isEmpty);
  });

  testWidgets('wrong credentials show the reason and keep the admin signed out', (tester) async {
    await pumpApp(tester, up, signedIn: false);
    auth.loginFailure = const ApiException(ApiFailure.server, 'Email or password is incorrect', status: 401);
    await typeAndSignIn(tester, 'admin@example.test', 'wrong');
    await tester.pumpAndSettle();
    expect(find.text('Email or password is incorrect'), findsOneWidget);
    expect(find.text('Admin sign in'), findsOneWidget);
    expect(tokens.token, isNull);
  });

  testWidgets('sign in shows progress, is sent once, stores the token and opens home', (tester) async {
    await pumpApp(tester, up, signedIn: false);
    final answer = Completer<void>();
    auth.loginDelay = answer.future;
    await typeAndSignIn(tester, '  admin@example.test ', 'right');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(auth.calls, ['login admin@example.test']);
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    await openAccount(tester);
    expect(find.text('admin@example.test'), findsOneWidget);
    expect(tokens.token, isNotNull);
  });

  testWidgets('signing in while offline is explained', (tester) async {
    await pumpApp(tester, down, signedIn: false);
    auth.loginFailure = const ApiException(ApiFailure.network, 'raw');
    expect(find.textContaining('Cannot reach the server. Offline'), findsOneWidget);
    await typeAndSignIn(tester, 'admin@example.test', 'right');
    await tester.pumpAndSettle();
    expect(find.text('Cannot reach the server. Check your connection and try again.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a stored session is restored, and sign out removes it', (tester) async {
    await pumpApp(tester, up);
    expect(auth.calls, ['me']);
    await openAccount(tester);
    expect(find.text('admin@example.test'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tokens.token, isNotNull);
    await openAccount(tester);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['me', 'logout']);
    expect(tokens.token, isNull);
    expect(find.text('Admin sign in'), findsOneWidget);
    routerOf(tester).go('/home');
    await tester.pumpAndSettle();
    expect(find.text('Admin sign in'), findsOneWidget);
  });

  testWidgets('an expired token is removed without asking the server', (tester) async {
    await pumpApp(tester, up, token: testToken(const Duration(seconds: -1)));
    expect(find.text(AuthController.expired), findsOneWidget);
    expect(auth.calls, isEmpty);
    expect(tokens.token, isNull);
  });

  testWidgets('a token the server refuses is removed', (tester) async {
    auth.meFailure = const ApiException(ApiFailure.server, 'Please sign in', status: 401);
    await pumpApp(tester, up);
    expect(find.text(AuthController.ended), findsOneWidget);
    expect(tokens.token, isNull);
  });

  testWidgets('a session opens offline and is checked when the server returns', (tester) async {
    var reachable = false;
    auth.meFailure = const ApiException(ApiFailure.network, 'offline');
    await pumpApp(tester, () async {
      if (!reachable) await down();
    });
    await openAccount(tester);
    expect(find.text('Not checked with the server yet'), findsOneWidget);
    expect(tokens.token, isNotNull);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    reachable = true;
    auth.meFailure = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await openAccount(tester);
    expect(find.text('admin@example.test'), findsOneWidget);
  });

  testWidgets('a refusal during use returns to sign in', (tester) async {
    await pumpApp(tester, up);
    ProviderScope.containerOf(tester.element(find.byType(App))).read(sessionRejectedProvider.notifier).add();
    await tester.pumpAndSettle();
    expect(find.text(AuthController.ended), findsOneWidget);
  });

  testWidgets('splash fits small and landscape screens with the logo loaded', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final size in const [Size(320, 480), Size(800, 360), Size(412, 915)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(themed(const SplashScreen()));
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/images/rd_homes_logo.jpg'),
          tester.element(find.byType(SplashScreen)),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$size');
      expect(tester.getSize(find.byType(Image)).height, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a loading button cannot be tapped', (tester) async {
    var taps = 0;
    await tester.pumpWidget(themed(AppButton(label: 'Save', onPressed: () => taps++, loading: true)));
    await tester.tap(find.byType(FilledButton));
    expect(taps, 0);
  });

  testWidgets('a password field is hidden until Show is tapped', (tester) async {
    await tester.pumpWidget(themed(const AppTextField(label: 'Password', isPassword: true)));
    bool hidden() => tester.widget<EditableText>(find.byType(EditableText)).obscureText;
    expect(hidden(), isTrue);
    await tester.tap(find.text('Show'));
    await tester.pump();
    expect(hidden(), isFalse);
  });

  testWidgets('bad settings show a message instead of the app', (tester) async {
    await tester.pumpWidget(const ConfigErrorApp('API_BASE_URL is wrong'));
    expect(find.text('API_BASE_URL is wrong'), findsOneWidget);
  });
}
