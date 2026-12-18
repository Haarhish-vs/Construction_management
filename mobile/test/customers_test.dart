import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/widgets/app_button.dart';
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
import 'plots_test.dart' show field, go, offline, tap;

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
  });

  testWidgets('the Parties tab lists customers with their plots, searches and filters', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties');
    expect(find.text('Anna Nagar · Plot 7'), findsOneWidget);
    expect(find.text('No plot linked'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'laksh');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Kumar'), findsNothing);
    expect(app.customersApi.calls, contains('list active laksh 1'));

    await tap(tester, find.widgetWithText(ChoiceChip, 'Archived'));
    expect(find.text('No customers match.'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Workers'));
    expect(find.text('Murugan'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a long list loads page by page', (tester) async {
    app.customersApi.customers = [for (var n = 10; n < 35; n++) customerJson('$n', 'Person $n')];
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties');
    await tester.scrollUntilVisible(find.text('Load more'), 400, scrollable: find.byType(Scrollable).last);
    expect(find.text('Showing 20 of 25'), findsOneWidget);
    await tap(tester, find.text('Load more'));
    expect(app.customersApi.calls, contains('list active  2'));
    await app.close(tester);
  });

  testWidgets('adding a customer is checked, sent and confirmed', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/customers/new');
    await tester.enterText(field('Email (optional)'), 'nope');
    await tap(tester, find.text('Save customer'));
    expect(find.text('Required'), findsOneWidget);
    expect(find.text('Enter a phone number of 7 to 15 digits'), findsOneWidget);
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(app.customersApi.calls, isNot(contains('create')));

    await tester.enterText(field('Name'), 'Senthil');
    await tester.enterText(field('Phone'), '98400 00003');
    await tester.enterText(field('Email (optional)'), '');
    await tap(tester, find.text('Save customer'));
    expect(app.customersApi.sent, containsPair('name', 'Senthil'));
    expect(app.customersApi.calls.where((c) => c == 'create'), hasLength(1));
    expect(find.text('Customer saved'), findsOneWidget);
    expect(find.text('No plot linked.'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a refusal from the server stays on the edit form', (tester) async {
    app.customersApi.refusal = const ApiException(ApiFailure.server, 'A customer with this name already exists');
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/customers/1/edit');
    expect(tester.widget<EditableText>(field('Name')).controller.text, 'Kumar');
    await tap(tester, find.text('Save customer'));
    expect(find.text('A customer with this name already exists'), findsOneWidget);
    expect(find.text('Edit customer'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a plot is linked, unlinked to another owner and the customer archived', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/customers/1');
    expect(find.text('₹86,000 spent'), findsOneWidget);
    expect(find.text('Anna Nagar · Active'), findsOneWidget);

    // Plot 7 is already this customer's, so only Plot 5 is offered.
    await tap(tester, find.text('Link a plot'));
    expect(find.text('Now owned by Kumar'), findsOneWidget);
    await tap(tester, find.text('Plot 5'));
    expect(find.text('Plot 5 will move from Kumar to Kumar.'), findsOneWidget);
    await tap(tester, find.widgetWithText(TextButton, 'Link'));
    expect(app.customersApi.calls, contains('link 1 b'));

    await tap(tester, find.byTooltip('Unlink Plot 7'));
    await tap(tester, find.text('Lakshmi'));
    expect(find.text('Plot 7 will move from Kumar to Lakshmi.'), findsOneWidget);
    await tap(tester, find.widgetWithText(TextButton, 'Unlink'));
    expect(app.customersApi.calls, contains('unlink 1 a 2'));

    await tap(tester, find.text('Archive customer'));
    await tap(tester, find.widgetWithText(TextButton, 'Cancel'));
    expect(app.customersApi.calls, isNot(contains('update 1')));
    await tap(tester, find.text('Archive customer'));
    await tap(tester, find.widgetWithText(TextButton, 'Archive'));
    expect(app.customersApi.sent, {'isActive': false});
    expect(find.text('Restore customer'), findsOneWidget);
    expect(find.text('Link a plot'), findsNothing);
    await app.close(tester);
  });

  testWidgets('offline, saved customers can be read and searched but not changed', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/parties');
    await go(tester, '/parties/customers/1');
    await app.close(tester);

    app.customersApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/parties');
    expect(find.text('Lakshmi'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add customer')).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'kum');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Kumar'), findsOneWidget);
    expect(find.text('Lakshmi'), findsNothing);

    await go(tester, '/parties/customers/1');
    expect(find.text('Plot 7'), findsOneWidget);
    expect(tester.widget<AppButton>(find.widgetWithText(AppButton, 'Link a plot')).onPressed, isNull);
    expect(tester.widget<AppButton>(find.widgetWithText(AppButton, 'Archive customer')).onPressed, isNull);
    await app.close(tester);
  });
}
