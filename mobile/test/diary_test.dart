import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/features/expenses/expense_models.dart' show isoDate;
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
import 'plots_test.dart' show field, go, offline, tap;
import 'supplier_fakes.dart';

const refused = ApiException(
  ApiFailure.server,
  'This plot is cancelled, so it cannot have new diary entries',
  code: 'RULE_VIOLATION',
  status: 422,
);

Future<void> tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 2600);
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
  });

  testWidgets('the account menu opens the diary, newest day first and grouped by day', (tester) async {
    await app.pumpApp(tester, app.up);
    await app.openAccount(tester);
    await tap(tester, find.text('Construction diary'));
    expect(find.text('Construction diary'), findsOneWidget);
    expect(find.text('Friday, 18 December 2026'), findsOneWidget);
    expect(find.text('Wednesday, 16 December 2026'), findsOneWidget);
    expect(find.text('Slab shuttering'), findsOneWidget);
    expect(find.text('Shuttering for the first slab'), findsOneWidget, reason: 'a short preview under the title');
    expect(find.text('Site visit only'), findsOneWidget, reason: 'an entry with only notes is headed by them');
    expect(find.text('Plot 5'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget, reason: 'only the entry with issues is marked');
    expect(app.diaryApi.calls, contains('list null null null  1'));
    await app.close(tester);
  });

  testWidgets('the diary is narrowed by day, search and plot', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/diary');
    final today = isoDate(DateTime.now());
    await tap(tester, find.widgetWithText(ChoiceChip, 'Today'));
    expect(app.diaryApi.calls, contains('list null $today $today  1'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'All time'));

    await tester.enterText(find.byType(TextField), 'steel');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(app.diaryApi.calls, contains('list null null null steel 1'));
    expect(find.text('Slab shuttering'), findsOneWidget);
    expect(find.text('Foundation work'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    await tap(tester, find.widgetWithText(InputChip, 'All plots'));
    expect(find.text('General company expense'), findsNothing, reason: 'a diary entry always belongs to a plot');
    await tap(tester, find.text('Plot 5').last);
    expect(app.diaryApi.calls, contains('list b null null  1'));
    expect(find.text('Site visit only'), findsOneWidget);
    expect(find.text('Slab shuttering'), findsNothing);
    await app.close(tester);
  });

  testWidgets('a plot opens its own diary and starts new entries on that plot', (tester) async {
    await app.pumpApp(tester, app.up);
    await tester.binding.setSurfaceSize(const Size(412, 1500));
    await go(tester, '/plots/a');
    await tap(tester, find.text('Diary of this plot'));
    expect(app.diaryApi.calls, contains('list a null null  1'));
    expect(find.widgetWithText(InputChip, 'All plots'), findsNothing, reason: 'the plot is fixed here');
    await tap(tester, find.text('Add diary entry'));
    expect(find.text('Add diary entry'), findsWidgets);
    expect(find.widgetWithText(OutlinedButton, 'Plot 7'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('adding an entry checks the form and sends only what was written', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/diary/new');
    await tall(tester);
    await tap(tester, find.text('Save entry'));
    expect(find.text('Choose the plot'), findsWidgets);
    expect(app.diaryApi.calls, isNot(contains('create')));

    await tap(tester, find.widgetWithText(OutlinedButton, 'Choose the plot'));
    await tap(tester, find.text('Plot 7').last);
    await tap(tester, find.text('Save entry'));
    expect(find.textContaining('Write something'), findsOneWidget, reason: 'an empty entry is not saved');
    expect(app.diaryApi.calls, isNot(contains('create')));

    await tester.enterText(field('Work completed (optional)'), '  Bricklaying on the east wall ');
    await tester.enterText(field('Issues (optional)'), 'Rain');
    await tap(tester, find.text('Save entry'));
    expect(app.diaryApi.sent?['plotId'], 'a');
    expect(app.diaryApi.sent?['workCompleted'], 'Bricklaying on the east wall');
    expect(app.diaryApi.sent?['issues'], 'Rain');
    expect(app.diaryApi.sent?['date'], isoDate(DateTime.now()));
    expect(find.text('Diary entry saved'), findsOneWidget);
    expect(find.text('Diary entry'), findsOneWidget, reason: 'the new entry opens');
    expect(find.text('Bricklaying on the east wall'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the server refusing an entry is shown and nothing is lost', (tester) async {
    app.diaryApi.refusal = refused;
    await app.pumpApp(tester, app.up);
    await go(tester, '/diary/new?plotId=1');
    await tall(tester);
    await tester.enterText(field('Notes (optional)'), 'Kept on the form');
    await tap(tester, find.text('Save entry'));
    expect(find.text(refused.message), findsOneWidget);
    expect(find.text('Kept on the form'), findsOneWidget);
    expect(find.text('Diary entry saved'), findsNothing);
    await app.close(tester);
  });

  testWidgets('an entry opens in full, can be edited, and its plot cannot change', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/diary/1');
    await tall(tester);
    expect(find.text('Slab shuttering'), findsOneWidget);
    expect(find.text('Work completed'), findsOneWidget);
    expect(find.text('Issues'), findsOneWidget);
    expect(find.text('Steel delivery late'), findsOneWidget);
    expect(find.text('Notes'), findsNothing, reason: 'sections that were not written are left out');
    expect(find.text('Plot: Plot 7'), findsOneWidget);

    await tap(tester, find.text('Edit entry'));
    await tall(tester);
    expect(find.text('The plot of an entry cannot be changed.'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Plot 7')).onPressed, isNull);
    await tester.enterText(field('Title (optional)'), 'Slab shuttering done');
    await tester.enterText(field('Issues (optional)'), '');
    await tap(tester, find.text('Save entry'));
    expect(app.diaryApi.calls, contains('update 1'));
    expect(app.diaryApi.sent?['title'], 'Slab shuttering done');
    expect(app.diaryApi.sent?['issues'], '', reason: 'an emptied field is sent to be cleared');
    expect(app.diaryApi.sent, isNot(contains('plotId')));
    expect(find.text('Slab shuttering done'), findsOneWidget);
    expect(find.text('Steel delivery late'), findsNothing);
    await app.close(tester);
  });

  testWidgets('deleting asks first, and keeps the entry if you change your mind', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/diary/3');
    await tall(tester);
    await tap(tester, find.text('Delete entry'));
    expect(find.text('Delete this entry?'), findsOneWidget);
    await tap(tester, find.text('Keep entry'));
    expect(app.diaryApi.calls, isNot(contains('delete 3')));
    expect(find.text('Diary entry'), findsOneWidget);

    await tap(tester, find.text('Delete entry'));
    await tap(tester, find.text('Delete'));
    expect(app.diaryApi.calls, contains('delete 3'));
    expect(find.text('Entry deleted'), findsOneWidget);
    await go(tester, '/diary');
    expect(find.text('Wednesday, 16 December 2026'), findsNothing);
    await app.close(tester);
  });

  testWidgets('an empty diary says so, and a failing server shows a retry', (tester) async {
    app.diaryApi.rows = [];
    await app.pumpApp(tester, app.up);
    await go(tester, '/diary');
    expect(find.text('No diary entries yet. Add the first one.'), findsOneWidget);
    await app.close(tester);

    app.diaryApi.failure = const ApiException(ApiFailure.server, 'Something went wrong on the server.', status: 500);
    await app.pumpApp(tester, app.up);
    await go(tester, '/diary');
    expect(find.textContaining('Something went wrong'), findsWidgets);
    await app.close(tester);
  });

  testWidgets('offline, saved entries can be read and searched but nothing can be written', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/diary');
    await go(tester, '/diary/1');
    await app.close(tester);

    app.diaryApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/diary');
    expect(find.text('Slab shuttering'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add diary entry')).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'site visit');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Site visit only'), findsOneWidget);
    expect(find.text('Slab shuttering'), findsNothing);

    await go(tester, '/diary/1');
    await tall(tester);
    expect(find.text('Steel delivery late'), findsOneWidget, reason: 'a saved entry opens offline');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Edit entry')).onPressed, isNull);
    expect(
      app.diaryApi.calls.where((c) => c.startsWith('create') || c.startsWith('update') || c.startsWith('delete')),
      isEmpty,
    );
    await app.close(tester);
  });
}
