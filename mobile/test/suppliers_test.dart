import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' as app;
import 'catalog_fakes.dart';
import 'customer_fakes.dart';
import 'expense_fakes.dart';
import 'plot_fakes.dart';
import 'plots_test.dart' show field, go, offline, tap;
import 'labour_fakes.dart';
import 'supplier_fakes.dart';

/// A very tall phone, so the long payment form is all on screen and nothing is scrolled under the app bar.
Future<void> tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 3200);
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
  });

  testWidgets('the Suppliers tab lists suppliers with what each is owed and the total due', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Suppliers'));
    expect(find.text('Cauvery Traders'), findsOneWidget);
    expect(find.text('Other Metals'), findsOneWidget);
    expect(find.text('Owed ₹6,500'), findsOneWidget);
    expect(find.text('Nothing owed'), findsOneWidget);
    expect(find.text('Contractor · 9840033332'), findsOneWidget);
    expect(find.text('₹6,500'), findsOneWidget, reason: 'due to suppliers');
    expect(find.text('1 supplier to pay'), findsOneWidget);

    await tap(tester, find.widgetWithText(FilterChip, 'Owed money'));
    expect(app.suppliersApi.calls, contains('list active true  1'));
    expect(find.text('Other Metals'), findsNothing);

    await tester.enterText(find.byType(TextField), 'cauv');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(app.suppliersApi.calls, contains('list active true cauv 1'));
    await app.close(tester);
  });

  testWidgets('adding a supplier checks the form and sends the type', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/suppliers/new');
    await tap(tester, find.text('Save supplier'));
    expect(find.text('Required'), findsOneWidget);
    expect(app.suppliersApi.calls, isNot(contains('create')));
    await tester.enterText(field('Phone (optional)'), '12');
    await tap(tester, find.text('Save supplier'));
    expect(find.text('Enter a phone number of 7 to 15 digits'), findsOneWidget);

    await tester.enterText(field('Name'), 'New Bricks');
    await tester.enterText(field('Phone (optional)'), '9840099999');
    await tap(tester, find.text('Contractor'));
    await tap(tester, find.text('Save supplier'));
    expect(app.suppliersApi.sent, {
      'name': 'New Bricks',
      'phone': '9840099999',
      'alternatePhone': '',
      'email': '',
      'address': '',
      'notes': '',
      'role': 'contractor',
    });
    expect(find.text('Supplier saved'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a supplier is edited and switched off, never deleted', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/suppliers/1/edit');
    expect(find.text('Delete'), findsNothing);
    await tester.enterText(field('Name'), 'Cauvery Traders Ltd');
    await tap(tester, find.text('Inactive'));
    await tap(tester, find.text('Save supplier'));
    expect(app.suppliersApi.sent?['name'], 'Cauvery Traders Ltd');
    expect(app.suppliersApi.sent?['isActive'], false);
    expect(app.suppliersApi.sent, isNot(contains('role')));
    await app.close(tester);
  });

  testWidgets('a supplier shows what is owed, its bills and its payments', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/suppliers/1');
    expect(find.text('Owed to this supplier'), findsOneWidget);
    expect(find.text('₹6,500'), findsWidgets);
    expect(find.text('₹9,500'), findsOneWidget, reason: 'billed');
    expect(find.text('Cement EXP-000010'), findsOneWidget);
    expect(find.text('Part paid'), findsOneWidget);
    expect(find.text('Total ₹4,000 · left ₹1,500'), findsOneWidget);

    await tap(tester, find.widgetWithText(ChoiceChip, 'Unpaid'));
    expect(app.suppliersApi.calls, contains('bills 1 open 1 20'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Payments'));
    expect(find.text('Cancelled'), findsOneWidget, reason: 'a cancelled payment stays in the history');
    expect(find.text('₹2,500'), findsWidgets);
    await app.close(tester);
  });

  testWidgets('a supplier that is owed nothing cannot be paid', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/suppliers/2');
    expect(find.text('Nothing is owed, so there is nothing to pay.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Record payment')).onPressed, isNull);
    await app.close(tester);
  });

  testWidgets('a payment suggests the oldest bills first and sends every rupee allocated, once', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/suppliers/1/pay');
    await tall(tester);
    expect(find.text('Owed ₹6,500 on 3 bills'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Record payment'));
    expect(find.text('Enter the amount to pay'), findsWidgets);
    expect(app.suppliersApi.calls, isNot(contains('pay')));

    await tester.enterText(field('Amount to pay (₹)'), '5000');
    await tester.pumpAndSettle();
    String partOf(String number) =>
        tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Pay on $number (₹)')).controller!.text;
    expect([partOf('EXP-000010'), partOf('EXP-000011'), partOf('EXP-000012')], ['1500.00', '3000.00', '500.00']);
    expect(find.text('Allocated ₹5,000 of ₹5,000'), findsOneWidget);

    // No account yet.
    await tap(tester, find.widgetWithText(FilledButton, 'Record payment'));
    expect(find.text('Choose the account the money comes from'), findsOneWidget);
    await tap(tester, find.text('Choose an account'));
    await tap(tester, find.textContaining('Cash in hand').last);

    // The split is changed by hand and no longer adds up.
    await tester.enterText(find.widgetWithText(TextFormField, 'Pay on EXP-000012 (₹)'), '100');
    await tester.pumpAndSettle();
    expect(find.text('You changed the split.'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Record payment'));
    expect(find.textContaining('Every rupee must go to a bill'), findsOneWidget);
    expect(app.suppliersApi.calls, isNot(contains('pay')));

    // A bill cannot be paid more than is left on it.
    await tester.enterText(find.widgetWithText(TextFormField, 'Pay on EXP-000010 (₹)'), '1600');
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(FilledButton, 'Record payment'));
    expect(find.text('More than is left (₹1,500)'), findsOneWidget);
    expect(app.suppliersApi.calls, isNot(contains('pay')));

    await tap(tester, find.text('Oldest first'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Pay on EXP-000012 (₹)'), '');
    await tester.enterText(find.widgetWithText(TextFormField, 'Pay on EXP-000011 (₹)'), '3500');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Pay on EXP-000010 (₹)'), '1500');
    await tester.enterText(find.widgetWithText(TextFormField, 'Pay on EXP-000011 (₹)'), '3000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Pay on EXP-000012 (₹)'), '500');
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(FilledButton, 'Record payment'));
    final body = app.suppliersApi.sent!;
    expect([body['supplierId'], body['accountId'], body['amount']], ['1', 'acc1', '5000.00']);
    expect(body['allocations'], [
      {'expenseId': 'b1', 'amount': '1500.00'},
      {'expenseId': 'b2', 'amount': '3000.00'},
      {'expenseId': 'b3', 'amount': '500.00'},
    ]);
    expect(app.suppliersApi.keys, hasLength(1));
    expect(app.suppliersApi.keys.single, hasLength(24));
    expect(find.text('Payment recorded'), findsOneWidget);
    expect(find.text('Bills this paid'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('"pay everything" fills the whole amount, and a refusal stays on screen', (tester) async {
    app.suppliersApi.refusal = const ApiException(
      ApiFailure.server,
      'Insufficient balance in account "Cash in hand" on 2026-12-18 or a later date',
      status: 422,
    );
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/suppliers/1/pay');
    await tall(tester);
    await tap(tester, find.textContaining('Pay everything owed'));
    expect(find.text('Allocated ₹6,500 of ₹6,500'), findsOneWidget);
    await tap(tester, find.text('Choose an account'));
    await tap(tester, find.textContaining('Cash in hand').last);
    await tap(tester, find.widgetWithText(FilledButton, 'Record payment'));
    expect(find.textContaining('Insufficient balance'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Record payment'));
    expect(app.suppliersApi.keys, hasLength(2));
    await app.close(tester);
  });

  testWidgets('a payment is cancelled after a confirmation, and a cancelled one has no button', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/payments/1');
    expect(find.text('Bills this paid'), findsOneWidget);
    expect(find.text('Paid ₹2,500 of ₹4,000'), findsOneWidget);
    await tap(tester, find.text('Cancel payment'));
    expect(find.text('Cancel this payment?'), findsOneWidget);
    await tap(tester, find.text('Keep payment'));
    expect(app.suppliersApi.calls, isNot(contains('cancelPayment 1')));
    await tap(tester, find.text('Cancel payment'));
    await tap(tester, find.text('Cancel payment').last);
    expect(app.suppliersApi.calls, contains('cancelPayment 1'));
    expect(app.suppliersApi.keys.single, hasLength(24));
    expect(find.text('Payment cancelled'), findsOneWidget);

    await go(tester, '/parties/payments/2');
    expect(find.text('Cancel payment'), findsNothing);
    expect(find.textContaining('This payment is cancelled'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the payment history filters by status, search and dates', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/payments');
    expect(find.text('PAY-000001'), findsNothing, reason: 'the card shows the supplier, then the number below');
    expect(find.text('1 payment · ₹2,500'), findsOneWidget);
    expect(find.text('Cauvery Traders'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'All'));
    expect(find.text('Cauvery Traders'), findsNWidgets(2));
    expect(app.suppliersApi.calls, contains('payments all null  null null 1'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Today'));
    expect(
      app.suppliersApi.calls.any((c) => RegExp(r'payments all null  \d{4}-\d\d-\d\d \d{4}-\d\d-\d\d 1').hasMatch(c)),
      isTrue,
    );
    await tester.enterText(find.byType(TextField).first, 'utr1');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(app.suppliersApi.calls.any((c) => c.contains(' utr1 ')), isTrue);
    await app.close(tester);
  });

  testWidgets('offline, saved suppliers can be read and searched but nothing can be written', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/parties/suppliers/1');
    await go(tester, '/parties');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Suppliers'));
    await app.close(tester);

    app.suppliersApi.failure = offline;
    app.expensesApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/parties');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Suppliers'));
    expect(find.text('Cauvery Traders'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsWidgets);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add supplier')).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'other');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Other Metals'), findsOneWidget);
    expect(find.text('Cauvery Traders'), findsNothing);

    await go(tester, '/parties/suppliers/1');
    expect(find.text('Owed to this supplier'), findsOneWidget, reason: 'an opened supplier stays readable');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Record payment')).onPressed, isNull);
    await app.close(tester);
  });
}
