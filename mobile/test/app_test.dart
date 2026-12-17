import 'package:construction_management/app/app.dart';
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/core/theme/app_colors.dart';
import 'package:construction_management/core/theme/app_theme.dart';
import 'package:construction_management/core/widgets/app_button.dart';
import 'package:construction_management/core/widgets/app_text_field.dart';
import 'package:construction_management/features/splash/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Widget themed(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: child),
);

Future<void> pumpApp(WidgetTester tester, Future<void> Function() ping, {bool network = true}) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        appConfigProvider.overrideWithValue(testConfig),
        networkSourceProvider.overrideWithValue(FakeNetwork(network)),
        serverPingProvider.overrideWithValue(ping),
        lastSyncProvider.overrideWith((ref) => null),
      ],
      child: const App(),
    ),
  );
  expect(find.text('CONSTRUCTION MANAGEMENT'), findsOneWidget);
  await tester.pump(SplashScreen.duration);
  await tester.pumpAndSettle();
}

void main() {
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
    expect(find.text('Server and database are reachable'), findsOneWidget);
    for (final tab in ['Plots', 'Expenses', 'Parties', 'Reports']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(find.text('$tab is not built yet.'), findsOneWidget);
    }
  });

  testWidgets('home and the banner show a server that cannot be reached', (tester) async {
    var calls = 0;
    await pumpApp(tester, () async {
      calls++;
      throw StateError('internal detail');
    });
    expect(find.text('The server or its database is not answering.'), findsOneWidget);
    expect(find.text('Cannot reach the server. Offline: saved data is view only.'), findsOneWidget);
    expect(find.text('Nothing has been saved yet.'), findsOneWidget);
    expect(find.textContaining('internal detail'), findsNothing);
    final before = calls;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(calls, before + 1);
    await tester.pumpWidget(const SizedBox()); // stops the retry timer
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
    expect(find.text('Server and database are reachable'), findsOneWidget);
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
      await tester.pumpWidget(const SizedBox()); // cancels the splash timer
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
