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
import 'plot_fakes.dart';
import 'plots_test.dart' show field, go, offline, tap;
import 'supplier_fakes.dart';

/// A very tall phone, so the long forms are all on screen and nothing is scrolled under the app bar.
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

  testWidgets('the Workers tab lists workers with what each is owed and filters them', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Workers'));
    expect(find.text('Murugan'), findsOneWidget);
    expect(find.text('Plot 7 · Mason · ₹800 a day'), findsOneWidget);
    expect(find.text('Owed ₹1,200'), findsOneWidget);
    expect(find.text('Plot 9 · Mason · wage typed daily'), findsOneWidget, reason: 'no usual wage is set');
    expect(find.text('Nothing owed'), findsWidgets);

    await tap(tester, find.widgetWithText(FilterChip, 'Wages owed'));
    expect(app.labourApi.calls, contains('workers active null true  1 20'));
    expect(find.text('Selvi'), findsNothing);

    await tester.enterText(find.byType(TextField), 'muru');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(app.labourApi.calls, contains('workers active null true muru 1 20'));
    await app.close(tester);
  });

  testWidgets('adding a worker checks the form and sends the plot and wage', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/workers/new?plotId=1');
    await tap(tester, find.text('Save worker'));
    expect(find.text('Required'), findsOneWidget);
    expect(app.labourApi.calls, isNot(contains('createWorker')));
    await tester.enterText(field('Name'), 'Ravi');
    await tester.enterText(field('Phone (optional)'), '12');
    await tap(tester, find.text('Save worker'));
    expect(find.text('Enter a phone number of 7 to 15 digits'), findsOneWidget);

    await tester.enterText(field('Phone (optional)'), '9840099999');
    await tester.enterText(field('Usual daily wage (leave empty to type it each day)'), '850');
    await tap(tester, find.text('Save worker'));
    expect(app.labourApi.sent?['name'], 'Ravi');
    expect(app.labourApi.sent?['dailyWage'], '850');
    expect(app.labourApi.sent?['plotId'], '1');
    expect(app.labourApi.sent, isNot(contains('isActive')));
    expect(find.text('Worker saved'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a worker with attendance keeps their plot; the form says so', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/workers/1/edit');
    expect(find.textContaining('already has attendance'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
    await tap(tester, find.text('Inactive'));
    await tap(tester, find.text('Save worker'));
    expect(app.labourApi.sent?['isActive'], false);
    await app.close(tester);
  });

  testWidgets('a worker shows wages, attendance and payments', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/workers/1');
    expect(find.text('Wages owed to this worker'), findsOneWidget);
    expect(find.text('₹1,200'), findsWidgets);
    expect(find.text('16 Dec 2026 · Present'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Unpaid'));
    expect(app.labourApi.calls, contains('attendance 1 unpaid 1'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Wage payments'));
    expect(find.text('Cancelled'), findsOneWidget, reason: 'a cancelled payment stays in the history');
    await app.close(tester);
  });

  testWidgets('a worker owed nothing cannot be paid', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/workers/2');
    expect(find.text('No wages are owed, so there is nothing to pay.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Pay wages')).onPressed, isNull);
    await app.close(tester);
  });

  testWidgets('attendance is marked per worker and sent without any wage the server works out', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/attendance?plotId=1');
    await tall(tester);
    expect(find.text('Murugan'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Save and post'));
    expect(find.text('Mark at least one worker'), findsOneWidget);
    expect(app.labourApi.calls, isNot(contains('createDay')));

    await tap(tester, find.widgetWithText(ChoiceChip, 'Present').first);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Half day').at(1));
    await tap(tester, find.widgetWithText(FilledButton, 'Save and post'));
    final lines = app.labourApi.sent!['lines']! as List;
    expect(lines, [
      {'workerId': '1', 'status': 'full_day'},
      {'workerId': '2', 'status': 'half_day'},
    ]);
    expect(app.labourApi.sent, isNot(contains('categoryId')), reason: 'a null id is refused by the server');
    expect(app.labourApi.sent?['action'], 'post');
    expect(app.labourApi.sent?['paymentTerms'], 'pay_later');
    expect(app.labourApi.keys.single, hasLength(24));
    await app.close(tester);
  });

  testWidgets('a worker with no usual wage needs the wage typed', (tester) async {
    app.labourApi.workerRows = [workerJson('3', 'Kumar', dailyWage: '0.00', hasAttendance: false)];
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/attendance?plotId=1');
    await tall(tester);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Present'));
    await tap(tester, find.widgetWithText(FilledButton, 'Save and post'));
    expect(find.textContaining('Kumar has no usual wage'), findsOneWidget);
    expect(app.labourApi.calls, isNot(contains('createDay')));
    await tester.enterText(field('Wage for this day (₹)'), '750');
    await tap(tester, find.widgetWithText(FilledButton, 'Save and post'));
    expect(app.labourApi.calls, contains('createDay'));
    await app.close(tester);
  });

  testWidgets('marking attendance asks for no account and pays nothing: wages are posted as owed', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/attendance?plotId=1');
    await tall(tester);
    expect(find.text('Paid now'), findsNothing, reason: 'attendance is never a payment');
    expect(find.text('Pay wages from (when posted)'), findsNothing);
    expect(find.text('No accounts yet'), findsNothing);
    expect(find.textContaining('No money is paid and no account is needed'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Present').first);
    await tap(tester, find.widgetWithText(FilledButton, 'Save and post'));
    expect(app.labourApi.calls, contains('createDay'));
    expect(app.labourApi.sent!['paymentTerms'], 'pay_later');
    expect(app.labourApi.sent, isNot(contains('accountId')));
    expect(app.labourApi.sent, isNot(contains('paymentMethod')));
    await app.close(tester);
  });

  testWidgets('an absent worker sends no wage', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/attendance?plotId=1');
    await tall(tester);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Absent').first);
    await tap(tester, find.widgetWithText(FilledButton, 'Save and post'));
    expect(app.labourApi.sent!['lines'], [
      {'workerId': '1', 'status': 'absent'},
    ]);
    await app.close(tester);
  });

  testWidgets('a draft day can be edited, posted or discarded; a posted day can only be cancelled', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/days/2');
    expect(find.text('Edit draft'), findsOneWidget);
    expect(find.text('Discard draft'), findsOneWidget);
    expect(find.text('Cancel day'), findsNothing);

    await go(tester, '/parties/labour/days/1');
    expect(find.text('Edit draft'), findsNothing);
    expect(find.text('Cancel day'), findsOneWidget);
    expect(find.text('Pay the whole day'), findsOneWidget);
    await tap(tester, find.widgetWithText(OutlinedButton, 'Cancel day'));
    expect(app.labourApi.calls, isNot(contains('cancelDay 1')));
    await tap(tester, find.text('Keep day'));
    expect(app.labourApi.calls, isNot(contains('cancelDay 1')));
    await tap(tester, find.widgetWithText(OutlinedButton, 'Cancel day'));
    await tap(tester, find.widgetWithText(TextButton, 'Cancel day'));
    expect(app.labourApi.calls, contains('cancelDay 1'));
    expect(app.labourApi.keys.single, hasLength(24));
    await app.close(tester);
  });

  testWidgets('a whole day is paid from the chosen account, once, only after confirming', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/days/1');
    await tap(tester, find.widgetWithText(FilledButton, 'Pay the whole day'));
    expect(find.textContaining('Cash in hand'), findsOneWidget, reason: 'the accounts come from the server');
    await tap(tester, find.textContaining('Cash in hand'));
    await tap(tester, find.text('Cancel'));
    expect(app.labourApi.calls, isNot(contains('pay')));
    await tap(tester, find.widgetWithText(FilledButton, 'Pay the whole day'));
    await tap(tester, find.textContaining('Cash in hand'));
    await tap(tester, find.widgetWithText(TextButton, 'Pay'));
    expect(app.labourApi.calls, contains('pay'));
    expect(app.labourApi.sent, {'dayId': '1', 'accountId': 'acc1'});
    expect(app.labourApi.keys.single, hasLength(24));
    await app.close(tester);
  });

  testWidgets('a refusal is shown and the day is not changed', (tester) async {
    app.labourApi.refusal = const ApiException(
      ApiFailure.server,
      'It has wage payments. Cancel them first.',
      status: 422,
    );
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/days/1');
    await tap(tester, find.widgetWithText(OutlinedButton, 'Cancel day'));
    await tap(tester, find.widgetWithText(TextButton, 'Cancel day'));
    expect(find.text('It has wage payments. Cancel them first.'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('wages are suggested for the oldest days first and sent fully allocated, once', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/workers/1/pay');
    await tall(tester);
    expect(find.text('Owed ₹1,200 for 2 days'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Pay wages'));
    expect(find.text('Enter the amount to pay'), findsWidgets);
    expect(app.labourApi.calls, isNot(contains('pay')));

    await tester.enterText(field('Amount to pay (₹)'), '1000');
    await tester.pumpAndSettle();
    String partOf(String date) =>
        tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Pay for $date (₹)')).controller!.text;
    expect([partOf('16 Dec 2026'), partOf('17 Dec 2026')], ['800.00', '200.00']);
    expect(find.text('Allocated ₹1,000 of ₹1,000'), findsOneWidget);

    await tester.enterText(field('Amount to pay (₹)'), '5000');
    await tap(tester, find.widgetWithText(FilledButton, 'Pay wages'));
    expect(find.textContaining('Wages cannot be paid in advance'), findsOneWidget);
    expect(app.labourApi.calls, isNot(contains('pay')));

    await tester.enterText(field('Amount to pay (₹)'), '1000');
    await tap(tester, find.widgetWithText(FilledButton, 'Pay wages'));
    expect(find.textContaining('Choose the account'), findsWidgets);
    expect(app.labourApi.calls, isNot(contains('pay')));
    await app.close(tester);
  });

  testWidgets('a wage payment is cancelled only after confirming', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/payments/1');
    expect(find.text('Days this paid'), findsOneWidget);
    await tap(tester, find.widgetWithText(OutlinedButton, 'Cancel payment'));
    expect(app.labourApi.calls, isNot(contains('cancelPayment 1')));
    await tap(tester, find.text('Keep payment'));
    expect(app.labourApi.calls, isNot(contains('cancelPayment 1')));
    await tap(tester, find.widgetWithText(OutlinedButton, 'Cancel payment'));
    await tap(tester, find.widgetWithText(TextButton, 'Cancel payment'));
    expect(app.labourApi.calls, contains('cancelPayment 1'));
    await app.close(tester);
  });

  testWidgets('the labour dashboard shows attendance, wages and the plot comparison', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour');
    expect(find.text('3 active'), findsOneWidget);
    expect(find.text("Today's attendance"), findsOneWidget);
    expect(find.text('Plot-wise labour'), findsOneWidget);
    expect(find.text('Plot 7'), findsOneWidget);
    expect(find.text('Plot 9'), findsOneWidget);

    await go(tester, '/plots/1/labour');
    expect(find.text('Worker-wise wages'), findsOneWidget);
    expect(find.text('Murugan'), findsWidgets);
    expect(app.labourApi.calls, contains('summary 1 null null'));
    await app.close(tester);
  });

  testWidgets('wages are listed daily and monthly', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/parties/labour/wages');
    expect(find.text('18 Dec 2026'), findsOneWidget);
    expect(find.textContaining('Total so far ₹12,000'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Monthly'));
    expect(find.text('Dec 2026'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('offline, saved workers can be read and searched but nothing can be written', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/parties/labour/workers/1');
    await go(tester, '/parties/labour');
    await go(tester, '/parties');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Workers'));
    await app.close(tester);

    app.labourApi.failure = offline;
    app.expensesApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/parties');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Workers'));
    expect(find.text('Murugan'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsWidgets);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add worker')).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'selvi');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Selvi'), findsOneWidget);
    expect(find.text('Murugan'), findsNothing);

    await go(tester, '/parties/labour/workers/1');
    expect(find.text('Wages owed to this worker'), findsOneWidget, reason: 'an opened worker stays readable');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Pay wages')).onPressed, isNull);
    await go(tester, '/parties/labour');
    expect(find.text("Today's attendance"), findsOneWidget, reason: 'the labour figures stay readable');
    await app.close(tester);
  });
}
