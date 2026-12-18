import 'package:construction_management/core/errors/api_exception.dart';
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

  testWidgets('the menu leads to the master lists', (tester) async {
    await app.pumpApp(tester, app.up);
    await app.openAccount(tester);
    await tap(tester, find.text('Categories and materials'));
    expect(find.text('3 expense categories'), findsOneWidget);
    expect(find.text('Material · 1 material'), findsOneWidget);
    expect(find.text('Inactive'), findsNWidgets(2), reason: 'the chip and the inactive category');
    await app.close(tester);
  });

  testWidgets('categories are searched and filtered by state', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/catalog');
    await tester.enterText(find.byType(TextField), 'lab');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Labour'), findsNWidgets(2), reason: 'the name and its type');
    expect(find.text('Cement'), findsNothing);
    expect(app.catalogApi.calls, contains('categories all lab 1'));

    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(milliseconds: 500));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Inactive'));
    expect(find.text('Wood'), findsOneWidget);
    expect(find.text('Cement'), findsNothing);
    await app.close(tester);
  });

  testWidgets('a category is added and edited, with its type locked once used', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/catalog/category/new');
    await tap(tester, find.text('Save category'));
    expect(find.text('Required'), findsOneWidget);
    expect(app.catalogApi.calls, isNot(contains('createCategory')));
    await tester.enterText(field('Category name'), 'Stone');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Other'));
    await tap(tester, find.text('Save category'));
    expect(app.catalogApi.sent, {'name': 'Stone', 'type': 'other'});
    expect(find.text('Category saved'), findsOneWidget);

    await go(tester, '/catalog/category/c1');
    expect(find.textContaining('cannot be changed'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Labour'), findsNothing);
    await tap(tester, find.byType(Switch));
    await tap(tester, find.text('Save category'));
    expect(app.catalogApi.sent, {'name': 'Cement', 'type': 'material', 'isActive': false});
    await app.close(tester);
  });

  testWidgets('a refusal from the server stays on the form', (tester) async {
    app.catalogApi.refusal = const ApiException(ApiFailure.server, 'A category with this name already exists');
    await app.pumpApp(tester, app.up);
    await go(tester, '/catalog/category/c2');
    await tap(tester, find.text('Save category'));
    expect(find.text('A category with this name already exists'), findsOneWidget);
    expect(find.text('Edit category'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('materials show category and unit, and filter by category', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/catalog');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Materials'));
    expect(find.text('Cement · bags'), findsOneWidget);
    expect(find.text('Wood · kg'), findsOneWidget);

    await tap(tester, find.text('All categories'));
    await tap(tester, find.text('Cement').last);
    expect(find.text('OPC cement'), findsOneWidget);
    expect(find.text('Teak'), findsNothing);
    expect(app.catalogApi.calls, contains('materials all c1  1'));
    await app.close(tester);
  });

  testWidgets('a material needs a category, and labour or inactive categories are not offered', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/catalog/material/new');
    await tester.enterText(field('Material name'), 'Steel rod');
    await tap(tester, find.text('Save material'));
    expect(find.text('Choose a category'), findsWidgets);
    expect(app.catalogApi.calls, isNot(contains('createMaterial')));

    await tap(tester, find.byType(DropdownButtonFormField<String>));
    expect(find.text('Labour'), findsNothing);
    expect(find.text('Wood'), findsNothing);
    await tap(tester, find.text('Cement').last);
    await tap(tester, find.widgetWithText(ActionChip, 'kg'));
    await tap(tester, find.text('Save material'));
    expect(app.catalogApi.sent, {'name': 'Steel rod', 'categoryId': 'c1', 'unit': 'kg'});
    expect(find.text('Material saved'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('offline, saved lists can be read and searched but not changed', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/catalog');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Materials'));
    await app.close(tester);

    app.catalogApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/catalog');
    expect(find.text('Cement'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add category')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'wood');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Wood'), findsOneWidget);
    expect(find.text('Cement'), findsNothing);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(milliseconds: 500));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Materials'));
    expect(find.text('Cement · bags'), findsOneWidget);
    await app.close(tester);
  });
}
