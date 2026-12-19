import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account_fakes.dart';
import 'app_test.dart' as app;
import 'catalog_fakes.dart';
import 'customer_fakes.dart';
import 'diary_fakes.dart';
import 'expense_fakes.dart';
import 'labour_fakes.dart';
import 'plot_fakes.dart';
import 'plots_test.dart' show field, go, offline, tap;
import 'report_fakes.dart';
import 'schedule_fakes.dart';
import 'supplier_fakes.dart';

Future<void> tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 2600);
  await tester.pumpAndSettle();
}

const insufficient = ApiException(
  ApiFailure.server,
  'Account "Cash in hand" would be below zero on 2026-12-19',
  code: 'RULE_VIOLATION',
  status: 422,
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
    app.diaryApi = FakeDiaryApi();
    app.schedulesApi = FakeSchedulesApi();
    app.reportsApi = FakeReportsApi();
    app.accountsApi = FakeAccountsApi();
  });

  testWidgets('the account menu opens every account with its balance and the total', (tester) async {
    await app.pumpApp(tester, app.up);
    await app.openAccount(tester);
    await tap(tester, find.text('Accounts').last);
    expect(find.text('Cash in hand'), findsOneWidget);
    expect(find.text('Business bank'), findsOneWidget);
    expect(find.text('Old UPI'), findsOneWidget, reason: 'a switched-off account is still listed');
    expect(find.text('₹4,200'), findsOneWidget);
    expect(find.text('₹44,800'), findsOneWidget);
    expect(find.text('₹49,000'), findsOneWidget, reason: 'the total of every account');
    expect(find.text('Bank · State Bank'), findsOneWidget);
    expect(find.text('UPI · Switched off'), findsOneWidget);
    expect(app.accountsApi.calls, contains('list all'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Active'));
    expect(app.accountsApi.calls, contains('list active'));
    expect(find.text('Old UPI'), findsNothing);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Switched off'));
    expect(find.text('Old UPI'), findsOneWidget);
    expect(find.text('Cash in hand'), findsNothing);
    await app.close(tester);
  });

  testWidgets('Home links to the accounts', (tester) async {
    await app.pumpApp(tester, app.up);
    await tester.scrollUntilVisible(find.text('Manage accounts'), 300, scrollable: find.byType(Scrollable).first);
    await tap(tester, find.text('Manage accounts'));
    expect(find.text('Total balance'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('with no accounts the list says so and offers to add one', (tester) async {
    app.accountsApi.rows = [];
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts');
    expect(find.textContaining('No accounts yet'), findsOneWidget);
    await tap(tester, find.text('Add account'));
    expect(find.text('Account name'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('adding an account checks the form and sends the opening balance and date', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/new');
    await tall(tester);
    await tap(tester, find.text('Save account'));
    expect(find.text('Required'), findsOneWidget);
    expect(app.accountsApi.calls, isNot(contains('create')));
    await tester.enterText(field('Account name'), 'Axis Bank');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Bank'));
    await tester.enterText(field('Opening balance (₹)'), '25000.50');
    await tap(tester, find.text('Save account'));
    expect(app.accountsApi.sent?['name'], 'Axis Bank');
    expect(app.accountsApi.sent?['type'], 'bank');
    expect(app.accountsApi.sent?['openingBalance'], '25000.50');
    expect(app.accountsApi.sent?['openingDate'], isA<String>());
    expect(find.text('Account saved'), findsOneWidget);
    expect(find.text('Axis Bank'), findsWidgets);
    await app.close(tester);
  });

  testWidgets('a duplicate name is refused and shown, and the form is kept', (tester) async {
    app.accountsApi.refusal = const ApiException(
      ApiFailure.server,
      'An account with this name already exists',
      code: 'DUPLICATE',
      status: 409,
    );
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/new');
    await tall(tester);
    await tester.enterText(field('Account name'), 'Cash in hand');
    await tap(tester, find.text('Save account'));
    expect(find.text('An account with this name already exists'), findsOneWidget);
    expect(find.text('Cash in hand'), findsOneWidget);
    expect(find.text('Account saved'), findsNothing);
    await app.close(tester);
  });

  testWidgets('an account shows its details and every entry with the balance after it', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/acc1');
    await tall(tester);
    expect(find.text('Balance'), findsOneWidget);
    expect(find.text('₹4,200'), findsOneWidget);
    expect(find.textContaining('Opened 1 Dec 2026 with ₹10,000'), findsOneWidget);
    expect(
      app.reportsApi.calls.any((c) => c.startsWith('statement acc1 2026-12-01')),
      isTrue,
      reason: 'from its opening date',
    );
    expect(find.text('Money in'), findsOneWidget);
    expect(find.text('Money in (cancelled)'), findsOneWidget);
    expect(find.text('Bill payment'), findsOneWidget);
    // Only a money movement that is still posted can be cancelled here. Payments are cancelled with their bill.
    expect(find.text('Cancel entry'), findsNothing);
    await app.close(tester);
  });

  testWidgets('money in, a transfer and an adjustment can be cancelled from the entries, after a confirmation', (
    tester,
  ) async {
    app.reportsApi.cancellable = true;
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/acc1');
    await tall(tester);
    expect(find.text('Cancel entry'), findsOneWidget, reason: 'one posted money-in entry');
    await tap(tester, find.text('Cancel entry'));
    expect(find.text('Cancel this entry?'), findsOneWidget);
    await tap(tester, find.text('Keep it'));
    expect(app.accountsApi.calls.where((c) => c.startsWith('cancel')), isEmpty);
    await tap(tester, find.text('Cancel entry'));
    await tap(tester, find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel entry')));
    expect(app.accountsApi.calls, contains('cancel t2'));
    expect(app.accountsApi.keys, hasLength(1));
    expect(find.text('Entry cancelled'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('adding money needs an account, an amount and a source, and sends one request key', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/money-in?accountId=acc1');
    await tall(tester);
    await tap(tester, find.widgetWithText(FilledButton, 'Add money'));
    expect(find.text('Required'), findsWidgets);
    expect(app.accountsApi.calls, isNot(contains('moneyIn')));
    await tester.enterText(field('Amount (₹)'), '0');
    await tap(tester, find.widgetWithText(FilledButton, 'Add money'));
    expect(find.text('Must be more than zero'), findsOneWidget);
    await tester.enterText(field('Amount (₹)'), '1,500.50');
    await tester.enterText(field('Where the money came from (for example Own funds, Loan)'), 'Own funds');
    // A refused attempt, then the same details again: the same request key is sent, so it can never be added twice.
    app.accountsApi.refusal = const ApiException(ApiFailure.server, 'The server did not confirm.', status: null);
    await tap(tester, find.widgetWithText(FilledButton, 'Add money'));
    app.accountsApi.refusal = null;
    await tap(tester, find.widgetWithText(FilledButton, 'Add money'));
    expect(app.accountsApi.keys, hasLength(2));
    expect(app.accountsApi.keys.first, app.accountsApi.keys.last);
    expect(app.accountsApi.sent?['accountId'], 'acc1');
    expect(app.accountsApi.sent?['amount'], '1500.50');
    expect(app.accountsApi.sent?['source'], 'Own funds');
    expect(find.text('Money added'), findsOneWidget);
    expect(app.accountsApi.rows.first['balance'], '5700.50');
    await app.close(tester);
  });

  testWidgets('a transfer cannot go to the same account, and an overdraft is refused and shown', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/transfer?from=acc1');
    await tall(tester);
    await tap(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Choose an account'));
    expect(find.text('Cash in hand · ₹4,200'), findsOneWidget, reason: 'the from account');
    expect(find.text('Business bank · ₹44,800'), findsWidgets);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(FilledButton, 'Transfer'));
    expect(find.text('Choose an account'), findsWidgets);
    expect(app.accountsApi.calls, isNot(contains('transfer')));
    await app.close(tester);
  });

  testWidgets('the transfer is sent with both accounts, and the server refusing it is shown', (tester) async {
    app.accountsApi.refusal = insufficient;
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/transfer?from=acc1');
    await tall(tester);
    await tap(tester, find.text('Choose an account').last);
    await tap(tester, find.text('Business bank · ₹44,800').last);
    await tester.enterText(field('Amount (₹)'), '9999');
    await tap(tester, find.widgetWithText(FilledButton, 'Transfer'));
    expect(find.text(insufficient.message), findsOneWidget);
    expect(app.accountsApi.sent?['fromAccountId'], 'acc1');
    expect(app.accountsApi.sent?['toAccountId'], 'acc2');
    expect(app.accountsApi.sent?['amount'], '9999');
    expect(find.text('Money transferred'), findsNothing);
    app.accountsApi.refusal = null;
    await tester.enterText(field('Amount (₹)'), '1000');
    await tap(tester, find.widgetWithText(FilledButton, 'Transfer'));
    expect(find.text('Money transferred'), findsOneWidget);
    expect(app.accountsApi.rows[0]['balance'], '3200.00');
    expect(app.accountsApi.rows[1]['balance'], '45800.00');
    await app.close(tester);
  });

  testWidgets('a balance adjustment needs a reason and says which way it goes', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/adjust?accountId=acc1');
    await tall(tester);
    await tester.enterText(field('Amount (₹)'), '50');
    await tap(tester, find.widgetWithText(FilledButton, 'Adjust balance'));
    expect(find.text('Required'), findsOneWidget);
    expect(app.accountsApi.calls, isNot(contains('adjust')));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Lower'));
    await tester.enterText(field('Reason (required)'), 'Counted less cash');
    await tap(tester, find.widgetWithText(FilledButton, 'Adjust balance'));
    expect(app.accountsApi.sent?['direction'], 'decrease');
    expect(app.accountsApi.sent?['reason'], 'Counted less cash');
    expect(app.accountsApi.rows.first['balance'], '4150.00');
    await app.close(tester);
  });

  testWidgets('an account with entries keeps its opening balance, and an account can be switched off', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/accounts/acc1/edit');
    await tall(tester);
    expect(find.textContaining('It is fixed now that the account has entries'), findsOneWidget);
    expect(find.text('Opening balance (₹)'), findsNothing);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Save account'));
    expect(app.accountsApi.sent?['isActive'], false);
    expect(app.accountsApi.sent, isNot(contains('openingBalance')));
    expect(app.accountsApi.sent, isNot(contains('type')));
    await go(tester, '/accounts/acc3/edit');
    await tall(tester);
    expect(find.text('Opening balance (₹)'), findsOneWidget, reason: 'no entries yet, so it can be corrected');
    await app.close(tester);
  });

  testWidgets('a bill paid now with no account yet points to Add account', (tester) async {
    app.expensesApi.accountRows = [];
    await app.pumpApp(tester, app.up);
    await go(tester, '/expenses/new');
    await tall(tester);
    expect(find.text('No accounts yet'), findsOneWidget);
    expect(find.text('Add an account'), findsOneWidget);
    await tap(tester, find.text('Add an account'));
    expect(find.text('Account name'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('offline, saved accounts can be read, and nothing can be changed', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/accounts');
    await go(tester, '/accounts/acc1');
    await app.close(tester);

    app.accountsApi.failure = offline;
    app.dashboard.failure = offline;
    app.reportsApi.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/accounts');
    expect(find.text('Cash in hand'), findsOneWidget);
    expect(find.text('₹49,000'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add account')).onPressed, isNull);
    await go(tester, '/accounts/acc1');
    await tall(tester);
    expect(find.text('₹4,200'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add money')).onPressed, isNull);
    expect(
      app.accountsApi.calls.where((c) => RegExp('^(create|update|moneyIn|transfer|adjust|cancel)').hasMatch(c)),
      isEmpty,
    );
    await app.close(tester);
  });
}
