import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' as app;
import 'catalog_fakes.dart';
import 'customer_fakes.dart';
import 'diary_fakes.dart';
import 'expense_fakes.dart';
import 'labour_fakes.dart';
import 'plot_fakes.dart';
import 'plots_test.dart' show go, offline, tap;
import 'report_fakes.dart';
import 'schedule_fakes.dart';
import 'supplier_fakes.dart';

Future<void> tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 3000);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    app.auth = app.FakeAuthApi();
    app.dashboard = app.FakeDashboardApi();
    app.plotsApi = FakePlotsApi();
    app.customersApi = FakeCustomersApi();
    app.catalogApi = FakeCatalogApi();
    app.expensesApi = FakeExpensesApi();
    app.suppliersApi = FakeSuppliersApi();
    app.labourApi = FakeLabourApi();
    app.diaryApi = FakeDiaryApi();
    app.schedulesApi = FakeSchedulesApi();
    app.reportsApi = FakeReportsApi();
  });

  testWidgets('the Reports tab lists every report', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports');
    for (final title in [
      'Overview',
      'Plot-wise expenses',
      'Daily and monthly',
      'Category-wise',
      'Material-wise',
      'Company expenses',
      'Labour and attendance',
      'Suppliers',
      'Accounts',
      'Progress',
      'Schedules and reminders',
    ]) {
      await tester.scrollUntilVisible(find.text(title), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(title), findsOneWidget, reason: title);
    }
    await app.close(tester);
  });

  testWidgets('the overview shows the business at a glance and that the figures agree', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/overview');
    await tall(tester);
    expect(find.text('₹2,40,000'), findsWidgets, reason: 'total expenses');
    expect(find.text('₹8,000'), findsWidgets, reason: 'plots');
    expect(find.text('₹250'), findsWidgets, reason: 'company');
    expect(find.text('₹62,000'), findsOneWidget, reason: 'labour');
    expect(find.text('₹45,000'), findsOneWidget, reason: 'supplier due');
    expect(find.text('2 to pay'), findsOneWidget);
    expect(find.text('₹7,000'), findsOneWidget, reason: 'unpaid wages');
    expect(find.text('₹1,77,000'), findsOneWidget, reason: 'balance');
    expect(find.text('Cement'), findsOneWidget);
    expect(find.textContaining('Overall ₹8,250 = plots ₹8,000 + company ₹250'), findsOneWidget);
    expect(find.textContaining('Labour days ₹600 = wages on their workers ₹600'), findsOneWidget);
    expect(find.text('Everything reconciles.'), findsOneWidget);
    expect(find.byIcon(Icons.error), findsNothing, reason: 'no line is marked as not agreeing');
    await app.close(tester);
  });

  testWidgets('the overview follows the dates, and says when something does not agree', (tester) async {
    app.reportsApi.reconciled = false;
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/overview');
    await tall(tester);
    expect(find.textContaining('Something does not agree'), findsOneWidget);
    expect(find.byIcon(Icons.error), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Today'));
    final today = DateTime.now();
    expect(app.reportsApi.calls.where((c) => c.startsWith('reconciliation') && !c.endsWith('null null')), isNotEmpty);
    expect(today, isNotNull);
    await app.close(tester);
  });

  testWidgets('the date report lists days and months with a total', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/expenses?view=dates');
    await tall(tester);
    expect(app.reportsApi.calls, contains('series day null null null'));
    expect(find.text('16 Dec 2026'), findsOneWidget);
    expect(find.text('18 Dec 2026'), findsOneWidget);
    expect(find.text('₹1,500'), findsOneWidget);
    expect(find.text('₹4,000'), findsOneWidget);
    expect(find.text('₹5,500'), findsWidgets, reason: 'the total, in the figure and the table');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Monthly'));
    expect(app.reportsApi.calls, contains('series month null null null'));
    expect(find.text('Dec 2026'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the plot report compares every plot and the company, and opens a plot', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/expenses?view=plots');
    await tall(tester);
    expect(find.text('Plot 7'), findsOneWidget);
    expect(find.text('General company expenses'), findsOneWidget);
    expect(find.text('₹8,000'), findsOneWidget);
    expect(find.text('₹250'), findsOneWidget);
    expect(find.text('₹8,250'), findsWidgets, reason: 'plots and the company add up to the total');
    await tap(tester, find.text('Plot 7'));
    expect(find.text('Expenses'), findsWidgets);
    await app.close(tester);
  });

  testWidgets('the category and material reports show every category and the quantities by unit', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/expenses?view=categories');
    await tall(tester);
    expect(find.text('Cement'), findsOneWidget);
    expect(find.text('Tiles'), findsOneWidget, reason: 'a category with nothing spent is still listed');
    expect(find.text('₹0'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'By material'));
    expect(find.textContaining('OPC cement'), findsOneWidget);
    expect(find.text('10 bags'), findsOneWidget);
    expect(find.text('₹4,000'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the company report asks only for expenses with no plot', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/expenses?view=company');
    await tall(tester);
    expect(app.reportsApi.calls, contains('series day general null null'));
    expect(app.expensesApi.calls.any((c) => c.startsWith('summary general')), isTrue);
    expect(find.widgetWithText(InputChip, 'All plots'), findsNothing, reason: 'the plot filter does not apply');
    expect(find.text('Cement'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the plot filter narrows the expense report to one plot', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/expenses?view=categories');
    await tap(tester, find.widgetWithText(InputChip, 'All plots'));
    await tap(tester, find.text('Plot 7').last);
    expect(app.expensesApi.calls.any((c) => c.startsWith('summary a ')), isTrue);
    await app.close(tester);
  });

  testWidgets('the labour report shows wages by plot, then by worker for one plot, and wages by day', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/labour');
    await tall(tester);
    expect(app.labourApi.calls.any((c) => c.startsWith('summary null')), isTrue);
    expect(find.text('Plot by plot'), findsOneWidget);
    expect(find.text('Plot 9'), findsOneWidget);
    expect(find.text('Wages day by day'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Monthly'));
    expect(find.text('Wages month by month'), findsOneWidget);
    await tap(tester, find.widgetWithText(InputChip, 'All plots'));
    await tap(tester, find.text('Plot 7').last);
    await tall(tester);
    expect(find.text('Worker by worker'), findsOneWidget);
    expect(find.text('Murugan'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the supplier report lists what is billed, paid and owed, and filters to those owed', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/suppliers');
    await tall(tester);
    expect(find.text('Cauvery Traders'), findsOneWidget);
    expect(find.text('Other Metals'), findsOneWidget);
    expect(find.text('₹6,500'), findsWidgets, reason: 'total owed');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Owed money'));
    expect(app.suppliersApi.calls, contains('list all true  1'));
    expect(find.text('Other Metals'), findsNothing);
    await tap(tester, find.text('Cauvery Traders'));
    expect(find.text('Cauvery Traders'), findsWidgets);
    await app.close(tester);
  });

  testWidgets('the account report shows each account for the month, and its entries', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/accounts');
    await tall(tester);
    expect(app.reportsApi.calls.any((c) => c.startsWith('accounts ')), isTrue);
    expect(find.text('Cash in hand'), findsOneWidget);
    expect(find.text('Business bank'), findsOneWidget);
    expect(find.text('₹10,000'), findsOneWidget, reason: 'opening');
    expect(find.text('₹4,200'), findsOneWidget, reason: 'closing');
    expect(find.text('₹49,000'), findsWidgets, reason: 'total closing and balance now');
    expect(find.textContaining('the Total row does not'), findsOneWidget);
    await tap(tester, find.text('Cash in hand'));
    await tall(tester);
    expect(app.reportsApi.calls.any((c) => c.startsWith('statement acc1')), isTrue);
    expect(find.text('Money in'), findsOneWidget);
    expect(find.text('Money in (cancelled)'), findsOneWidget);
    expect(find.text('Bill payment'), findsOneWidget);
    expect(find.text('+₹700'), findsOneWidget);
    expect(find.text('−₹700'), findsOneWidget);
    expect(find.text('−₹4,000'), findsOneWidget);
    expect(find.text('Balance ₹6,000'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the progress report lists plots with their project, progress, budget and spending', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/progress');
    await tall(tester);
    expect(find.text('Plot 7'), findsOneWidget);
    expect(find.textContaining('%'), findsWidgets);
    expect(find.text('45%'), findsOneWidget, reason: 'the average of the stages');
    await app.close(tester);
  });

  testWidgets('the schedules report counts what is overdue, due and done, and opens the list', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/schedules');
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Due today'), findsOneWidget);
    expect(find.text('Due in the next 7 days'), findsOneWidget);
    await tap(tester, find.text('Overdue'));
    expect(app.schedulesApi.calls.any((c) => c.startsWith('list overdue')), isTrue);
    await app.close(tester);
  });

  testWidgets('a failing server shows a retry, and reports read from the saved copy offline', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/reports/accounts');
    await go(tester, '/reports/overview');
    await app.close(tester);

    app.reportsApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/reports/accounts');
    expect(find.text('Cash in hand'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsOneWidget);
    await app.close(tester);

    app.reportsApi.failure = const ApiException(ApiFailure.server, 'Something went wrong on the server.', status: 500);
    await app.pumpApp(tester, app.up);
    await go(tester, '/reports/accounts?x=1');
    expect(find.textContaining('Something went wrong'), findsWidgets);
    await app.close(tester);
  });
}
