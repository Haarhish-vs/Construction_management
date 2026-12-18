import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' as app;
import 'catalog_fakes.dart';
import 'customer_fakes.dart';
import 'expense_fakes.dart';
import 'labour_fakes.dart';
import 'supplier_fakes.dart';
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

  testWidgets('the Expenses tab lists posted expenses with their totals and breakdown', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses');
    expect(find.text('Cement for slab'), findsOneWidget);
    expect(find.text('Office tools'), findsOneWidget);
    expect(find.textContaining('Company'), findsWidgets, reason: 'a company expense says so');
    expect(find.text('Draft bricks'), findsNothing, reason: 'drafts are not in the default list');
    expect(find.text('3 expenses · ₹8,250'), findsOneWidget);
    expect(find.text('₹8,250'), findsWidgets, reason: 'total so far');
    expect(find.text('₹4,250'), findsWidgets, reason: 'today');

    await tap(tester, find.textContaining('Category, material and plot totals'));
    expect(find.text('Tiles'), findsOneWidget, reason: 'a category with nothing spent is still listed');
    expect(find.text('General company expenses'), findsOneWidget);
    expect(find.text('Cement · 10 bags'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('search, status, plot and period filters are sent to the server', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses');
    await tester.enterText(find.byType(TextField).first, 'sand');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Sand load'), findsOneWidget);
    expect(find.text('Cement for slab'), findsNothing);
    expect(find.text('Cauvery Traders'), findsNothing, reason: 'the supplier shows inside the line');

    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump(const Duration(milliseconds: 500));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Draft'));
    expect(find.text('Draft bricks'), findsOneWidget);
    expect(app.expensesApi.calls, contains('list draft null  null null 1'));

    await tap(tester, find.widgetWithText(ChoiceChip, 'Posted'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Today'));
    expect(app.expensesApi.calls, contains('list posted null  2026-12-18 2026-12-18 1'));
    expect(app.expensesApi.calls, contains('summary null 2026-12-18 2026-12-18'));
    await app.close(tester);
  });

  testWidgets('a plot has its own expenses screen with its own totals', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/plots/a/expenses');
    expect(find.text('Plot expenses'), findsOneWidget);
    expect(app.expensesApi.calls, contains('summary a null null'));
    expect(app.expensesApi.calls, contains('list posted a  null null 1'));
    expect(find.text('Office tools'), findsNothing, reason: 'a company expense is not a plot expense');
    await tap(tester, find.textContaining('Category and material totals'));
    expect(find.text('By plot'), findsNothing, reason: 'a plot summary has no plot breakdown');
    await app.close(tester);
  });

  testWidgets('an expense opens with its items, payment and the actions its status allows', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses');
    await tap(tester, find.text('Cement for slab'));
    expect(find.text('Items'), findsOneWidget);
    expect(find.text('10 bags × ₹400'), findsOneWidget);
    expect(find.text('Cash in hand'), findsOneWidget);
    expect(find.text('Paid'), findsWidgets);

    await tap(tester, find.text('Cancel expense'));
    await tap(tester, find.text('Cancel expense').last);
    expect(app.expensesApi.calls, contains('cancel 1'));
    expect(app.expensesApi.keys.single, hasLength(24));
    expect(find.text('Expense cancelled'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a draft is posted by choosing the account, or deleted', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses/4');
    expect(find.text('Post expense'), findsOneWidget);
    expect(find.text('Cancel expense'), findsNothing, reason: 'a draft is deleted, not cancelled');
    await tap(tester, find.text('Post expense'));
    expect(find.text('Business bank'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Pay and post')).onPressed, isNull);
    await tap(tester, find.text('Business bank'));
    await tap(tester, find.text('Cheque'));
    await tap(tester, find.text('Pay and post'));
    expect(app.expensesApi.sent, {'accountId': 'acc2', 'paymentMethod': 'cheque'});
    expect(find.text('Expense posted'), findsOneWidget);

    await go(tester, '/expenses/4');
    await tap(tester, find.text('Delete draft'));
    await tap(tester, find.text('Delete draft').last);
    expect(app.expensesApi.calls, contains('discard 4'));
    await app.close(tester);
  });

  testWidgets('a refusal from the server stays on the screen and the key is not reused', (tester) async {
    app.expensesApi.refusal = const ApiException(
      ApiFailure.server,
      'Insufficient balance in account "Cash in hand" on 2026-12-18 or a later date',
      status: 422,
    );
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses/4');
    await tap(tester, find.text('Post expense'));
    await tap(tester, find.text('Cash in hand'));
    await tap(tester, find.text('Pay and post'));
    expect(find.textContaining('Insufficient balance'), findsOneWidget);
    await tap(tester, find.text('Post expense'));
    await tap(tester, find.text('Cash in hand'));
    await tap(tester, find.text('Pay and post'));
    expect(app.expensesApi.keys, hasLength(2));
    expect(app.expensesApi.keys.first, isNot(app.expensesApi.keys.last), reason: 'a refused action starts fresh');
    await app.close(tester);
  });

  testWidgets('adding an expense checks the form, shows line totals and sends one key per request', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses/new?plotId=a');
    expect(find.text('Plot 7'), findsOneWidget, reason: 'started from a plot');
    await tap(tester, find.text('Save and post'));
    expect(find.text('Required'), findsWidgets);
    expect(find.text('Choose a category for every item'), findsOneWidget);
    expect(app.expensesApi.calls, isNot(contains('create')));

    await tester.enterText(field('Description'), 'Cement for roof');
    await tap(tester, find.byType(DropdownButtonFormField<String>).first);
    await tap(tester, find.text('Cement').last);
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity'), '2.5');
    await tester.enterText(find.widgetWithText(TextFormField, 'Unit'), 'bags');
    await tester.enterText(find.widgetWithText(TextFormField, 'Rate (₹ per unit)'), '100.10');
    await tester.pumpAndSettle();
    expect(find.text('Line total ₹250.25'), findsOneWidget, reason: '2.5 x 100.10 rounded to the paisa');
    expect(find.text('₹250.25'), findsOneWidget, reason: 'the bill total');

    // Pay from an account: the first one offered.
    await tap(tester, find.text('Choose an account'));
    await tap(tester, find.textContaining('Cash in hand').last);
    await tap(tester, find.text('Save and post'));
    final body = app.expensesApi.sent!;
    expect(body['plotId'], 'a');
    expect(body['description'], 'Cement for roof');
    expect(body['paymentTerms'], 'paid_now');
    expect(body['accountId'], 'acc1');
    expect(body['action'], 'post');
    expect(body['items'], [
      {'categoryId': 'c1', 'materialId': null, 'description': '', 'quantity': '2.5', 'unit': 'bags', 'rate': '100.10'},
    ]);
    expect(app.expensesApi.keys.single, hasLength(24));
    expect(find.text('Expense posted'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('pay later needs a supplier, and a company expense needs no plot', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses/new');
    await tester.enterText(field('Description'), 'Rent');
    await tap(tester, find.text('Choose the plot, or company'));
    await tap(tester, find.text('General company expense'));
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Labour').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity'), '1');
    await tester.enterText(find.widgetWithText(TextFormField, 'Rate (₹ per unit)'), '5000');
    await tap(tester, find.text('Pay later'));
    await tap(tester, find.text('Save and post'));
    expect(find.text('Required'), findsOneWidget, reason: 'the supplier');
    expect(app.expensesApi.calls, isNot(contains('create')));

    await tap(tester, find.text('Choose a supplier'));
    await tap(tester, find.text('Cauvery Traders').last);
    await tap(tester, find.text('Save as draft'));
    final body = app.expensesApi.sent!;
    expect(
      [body['plotId'], body['paymentTerms'], body['partyId'], body['action'], body['accountId']],
      [null, 'pay_later', 's1', 'draft', null],
    );
    await app.close(tester);
  });

  testWidgets('a posted expense changes only its description, invoice and notes', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses/1/edit');
    expect(find.textContaining('cannot change once posted'), findsOneWidget);
    expect(find.text('Items'), findsNothing);
    await tester.enterText(field('Description'), 'Cement for slab (checked)');
    await tap(tester, find.text('Save changes'));
    expect(app.expensesApi.sent, {'description': 'Cement for slab (checked)', 'invoiceNumber': null, 'notes': null});
    await app.close(tester);
  });

  testWidgets('offline, saved expenses can be read and searched but nothing can be written', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/expenses');
    await tap(tester, find.text('Cement for slab'));
    await app.close(tester);

    app.expensesApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/expenses');
    expect(find.text('Cement for slab'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsWidgets);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add expense')).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'office');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Office tools'), findsOneWidget);
    expect(find.text('Cement for slab'), findsNothing);

    await go(tester, '/expenses/1');
    expect(find.text('10 bags × ₹400'), findsOneWidget, reason: 'an opened expense stays readable');
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Cancel expense')).onPressed, isNull);
    await app.close(tester);
  });
}
