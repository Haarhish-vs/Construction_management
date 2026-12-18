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

const offline = ApiException(ApiFailure.network, 'Cannot reach the server.');

Future<void> go(WidgetTester tester, String path) async {
  app.routerOf(tester).go(path);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The form field under a label.
Finder field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(EditableText),
);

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

  testWidgets('the list shows plots, and search and filters ask the server', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/plots');
    expect(find.text('1 active plot'), findsOneWidget);
    expect(find.text('Kumar · Anna Nagar'), findsNWidgets(2));
    expect(find.text('₹86,000'), findsNWidgets(2));
    expect(find.text('Project: In progress · 40%'), findsOneWidget);

    await tap(tester, find.widgetWithText(ChoiceChip, 'On hold'));
    expect(find.text('Plot 5'), findsOneWidget);
    expect(find.text('Plot 7'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('No plots match.'), findsOneWidget);
    expect(app.plotsApi.calls, contains('list on_hold zzz 1'));
    await app.close(tester);
  });

  testWidgets('a long list loads page by page', (tester) async {
    app.plotsApi.plots = [for (var n = 0; n < 25; n++) plotJson('$n', name: 'Plot $n')];
    await app.pumpApp(tester, app.up);
    await go(tester, '/plots');
    await tester.scrollUntilVisible(find.text('Load more'), 400, scrollable: find.byType(Scrollable).at(2));
    expect(find.text('Showing 20 of 25'), findsOneWidget);
    await tap(tester, find.text('Load more'));
    expect(app.plotsApi.calls, contains('list null  2'));
    await app.close(tester);
  });

  testWidgets('details show the money, the project and its stages', (tester) async {
    await app.pumpApp(tester, app.up);
    tester.view.physicalSize = const Size(412, 1500);
    await go(tester, '/plots/a');
    expect(find.text('Labour of this plot'), findsOneWidget);
    for (final text in [
      'Left ₹4,14,000',
      '17% of the budget used',
      'Cement',
      '2400 sq ft',
      '₹5,40,000',
      'Kumar house',
      'Progress 40%',
      'Foundation',
      'Started 1 Feb 2026',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await app.close(tester);
  });

  testWidgets('adding a plot is checked, sent once and then shown', (tester) async {
    app.plotsApi.hasProject = false;
    await app.pumpApp(tester, app.up);
    await go(tester, '/plots/new');
    await tap(tester, find.text('Save plot'));
    expect(find.text('Required'), findsNWidgets(2));
    expect(find.text('Enter a phone number of 7 to 15 digits'), findsOneWidget);
    expect(app.plotsApi.calls, isNot(contains('create')));

    await tester.enterText(field('Plot number or name'), 'Plot 9');
    await tap(tester, find.text('Choose an existing owner'));
    await tap(tester, find.text('Meena'));
    await tester.enterText(field('Construction budget (₹, optional)'), '5,00,000');
    await tap(tester, find.text('Save plot'));
    expect(app.plotsApi.sent, containsPair('ownerName', 'Meena'));
    expect(app.plotsApi.sent, containsPair('constructionBudget', '500000'));
    expect(app.plotsApi.sent, containsPair('finalEstimate', null));
    expect(app.plotsApi.sent, containsPair('status', 'active'));
    expect(app.plotsApi.calls.where((c) => c == 'create'), hasLength(1));
    expect(find.text('Construction project'), findsOneWidget);
    expect(find.text('Add project'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a refusal from the server stays on the form', (tester) async {
    app.plotsApi.refusal = const ApiException(ApiFailure.server, 'A plot with this number or name already exists');
    await app.pumpApp(tester, app.up);
    await go(tester, '/plots/a/edit');
    expect(tester.widget<EditableText>(field('Construction budget (₹, optional)')).controller.text, '500000');
    await tap(tester, find.text('Save plot'));
    expect(find.text('A plot with this number or name already exists'), findsOneWidget);
    expect(find.text('Edit plot'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('project and stage forms send what was chosen', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/plots/a/project');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Completed'));
    await tap(tester, find.text('Save project'));
    expect(app.plotsApi.calls, contains('updateProject p1'));
    expect(app.plotsApi.sent, containsPair('status', 'completed'));
    expect(app.plotsApi.sent!.containsKey('actualCompletionDate'), isFalse);

    await go(tester, '/plots/a/stage/s1');
    await tester.enterText(field('Progress (%)'), '101');
    await tap(tester, find.text('Save stage'));
    expect(find.text('Enter 0 to 100'), findsOneWidget);
    await tester.enterText(field('Progress (%)'), '70');
    await tap(tester, find.text('Save stage'));
    expect(app.plotsApi.sent, containsPair('progressPercent', 70));

    await go(tester, '/plots/a/stage');
    await tester.enterText(field('Stage (for example Foundation)'), 'Walls');
    await tap(tester, find.text('Save stage'));
    expect(app.plotsApi.calls, contains('addStage p1'));
    await app.close(tester);
  });

  testWidgets('offline, saved plots can be read and searched but not changed', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/plots');
    await go(tester, '/plots/a');
    await app.close(tester);

    app.plotsApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/plots');
    expect(find.text('Plot 7'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add plot')).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'plot 5');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Plot 5'), findsWidgets);
    expect(find.text('Plot 7'), findsNothing);

    tester.view.physicalSize = const Size(412, 1600);
    await go(tester, '/plots/a');
    expect(find.text('Kumar house'), findsOneWidget);
    final edit = tester.widget<AppButton>(find.widgetWithText(AppButton, 'Edit project'));
    expect(edit.onPressed, isNull);
    await app.close(tester);
  });
}
