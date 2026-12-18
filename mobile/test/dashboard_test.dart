import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/utils/money.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' as app;
import 'catalog_fakes.dart';
import 'expense_fakes.dart';
import 'labour_fakes.dart';
import 'supplier_fakes.dart';
import 'customer_fakes.dart';
import 'plot_fakes.dart';
import 'helpers.dart';

const offline = ApiException(ApiFailure.network, 'Cannot reach the server.');

/// Brings something far down the list into view.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 250, scrollable: find.byType(Scrollable).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    app.auth = FakeAuthApi();
    app.plotsApi = FakePlotsApi();
    app.customersApi = FakeCustomersApi();
    app.catalogApi = FakeCatalogApi();
    app.expensesApi = FakeExpensesApi();
    app.suppliersApi = FakeSuppliersApi();
    app.labourApi = FakeLabourApi();
    app.dashboard = FakeDashboardApi();
  });

  test('money is grouped the Indian way without becoming a number', () {
    expect(formatMoney('0.00'), '₹0');
    expect(formatMoney('999.00'), '₹999');
    expect(formatMoney('177000.00'), '₹1,77,000');
    expect(formatMoney('123456789.05'), '₹12,34,56,789.05');
    expect(formatMoney('-500.50'), '-₹500.50');
    expect(formatMoney('99999999999999.99'), '₹9,99,99,99,99,99,999.99');
  });

  testWidgets('every section shows the figures the server sent', (tester) async {
    await app.pumpApp(tester, app.up);
    for (final text in [
      '₹2,40,000',
      '₹8,000',
      '₹75,000',
      'Active plots',
      'Supplier due',
      '2 suppliers',
      '₹1,77,000',
      '₹12,000.50',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    for (final text in [
      'Money received',
      '₹3,00,000',
      'Supplier outstanding',
      'Unpaid wages',
      '1 worker to pay',
      'Cement',
      'Total plots',
      'Construction progress',
      '45%',
      'Contractor labour bills',
      '41.5',
      'Payment due · Sri Murugan Traders',
      'Overdue · 17 Dec',
      'Bill 3',
    ]) {
      await reveal(tester, find.text(text).first);
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a date filter asks the server again for that period', (tester) async {
    await app.pumpApp(tester, app.up);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Today'));
    await tester.pumpAndSettle();
    expect(find.text('Total expenses · Today'), findsOneWidget);
    expect(app.dashboard.calls, containsAll(['overview today', 'transactions today 1']));
  });

  testWidgets('an empty database says so in every list', (tester) async {
    app.dashboard.empty = true;
    await app.pumpApp(tester, app.up);
    expect(find.text('₹0'), findsWidgets);
    for (final text in [
      'No accounts yet.',
      'No expenses in this period.',
      'No construction stages yet.',
      'No payment reminders or planned work.',
      'No transactions in this period.',
    ]) {
      await reveal(tester, find.text(text));
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('saved figures are shown offline, marked as a saved copy', (tester) async {
    final phone = AppDatabase(NativeDatabase.memory());
    addTearDown(phone.close);
    await app.pumpApp(tester, app.up, saved: phone);
    expect(find.textContaining('Up to date'), findsOneWidget);
    await app.close(tester);

    app.dashboard.failure = offline;
    app.auth.meFailure = offline;
    await app.pumpApp(tester, app.down, saved: phone);
    expect(find.textContaining('Saved copy · last updated'), findsOneWidget);
    expect(find.text('₹2,40,000'), findsWidgets);
    expect(find.textContaining('saved data is view only'), findsOneWidget);
    await reveal(tester, find.text('Bill 1'));
    expect(find.text('Bill 1'), findsOneWidget);

    // A period that was never fetched has nothing to show.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'This year'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'This year'));
    await tester.pumpAndSettle();
    expect(find.text('Cannot reach the server.'), findsOneWidget);
    expect(find.text('₹2,40,000'), findsNothing);
    await app.close(tester);
  });

  testWidgets('view all loads the transactions a page at a time', (tester) async {
    app.dashboard.transactionCount = 25;
    await app.pumpApp(tester, app.up);
    expect(find.text('Bill 6'), findsNothing);
    await reveal(tester, find.text('Recent transactions'));
    await tester.tap(find.text('View all').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Transactions'), findsOneWidget);
    await reveal(tester, find.text('Load more'));
    expect(find.text('Showing 20 of 25'), findsOneWidget);
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Bill 25'));
    expect(find.text('Load more'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Recent transactions'), findsOneWidget);
  });

  testWidgets('the dashboard fits a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await app.pumpApp(tester, app.up);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Bill 3'));
    expect(tester.takeException(), isNull);
  });
}
