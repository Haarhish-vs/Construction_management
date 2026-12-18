import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/notifications/reminder_notifier.dart';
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
import 'plots_test.dart' show field, go, offline, tap;
import 'schedule_fakes.dart';
import 'supplier_fakes.dart';

const refused = ApiException(
  ApiFailure.server,
  'A completed schedule cannot be completed',
  code: 'RULE_VIOLATION',
  status: 422,
);

Future<void> tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 2600);
  await tester.pumpAndSettle();
}

Future<void> openSchedules(WidgetTester tester) async {
  await app.openAccount(tester);
  await tap(tester, find.text('Schedules and reminders'));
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
    app.notifications = FakeNotificationPlatform();
  });

  testWidgets('the account menu opens the schedules: counts, upcoming first, supplier reminders included', (
    tester,
  ) async {
    await app.pumpApp(tester, app.up);
    await openSchedules(tester);
    expect(find.text('Schedules and reminders'), findsOneWidget);
    expect(find.text('Overdue'), findsWidgets);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('Slab check'), findsOneWidget);
    expect(find.text('Pay Cauvery Traders'), findsOneWidget);
    expect(find.textContaining('₹12,500'), findsOneWidget, reason: 'the amount of a supplier reminder');
    expect(find.text('Buy tools'), findsOneWidget);
    expect(find.byIcon(Icons.repeat), findsOneWidget, reason: 'only the repeating schedule is marked');
    expect(find.text('Inspect shuttering'), findsNothing, reason: 'overdue ones have their own tab');
    expect(find.textContaining('Today ·'), findsOneWidget);
    expect(app.schedulesApi.calls, contains('list upcoming null null null  1'));
    await app.close(tester);
  });

  testWidgets('the tabs show overdue, completed and cancelled schedules', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Overdue'));
    expect(find.text('Inspect shuttering'), findsOneWidget);
    expect(find.text('Overdue'), findsWidgets);
    expect(find.text('Slab check'), findsNothing);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Completed'));
    expect(find.text('Order cement'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Cancelled'));
    expect(find.text('Old visit'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('search, kind, priority and plot narrow the list', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules');
    await tester.enterText(find.byType(TextField), 'cauvery');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(app.schedulesApi.calls, contains('list upcoming null null null cauvery 1'));
    expect(find.text('Pay Cauvery Traders'), findsOneWidget);
    expect(find.text('Buy tools'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    await tap(tester, find.widgetWithText(Chip, 'Kind'));
    await tap(tester, find.text('Site visit').last);
    expect(app.schedulesApi.calls, contains('list upcoming site_visit null null  1'));
    expect(find.text('Slab check'), findsOneWidget);
    expect(find.text('Buy tools'), findsNothing);
    await tap(tester, find.widgetWithText(Chip, 'Site visit'));
    await tap(tester, find.text('All kinds').last);

    await tap(tester, find.widgetWithText(Chip, 'Priority'));
    await tap(tester, find.text('High').last);
    expect(app.schedulesApi.calls, contains('list upcoming null null high  1'));
    expect(find.text('Buy tools'), findsNothing);
    await tap(tester, find.widgetWithText(Chip, 'High'));
    await tap(tester, find.text('Any priority').last);

    await tap(tester, find.widgetWithText(InputChip, 'All plots'));
    await tap(tester, find.text('General (no plot)'));
    expect(app.schedulesApi.calls, contains('list upcoming null general null  1'));
    expect(find.text('Buy tools'), findsOneWidget);
    expect(find.text('Slab check'), findsNothing);
    await app.close(tester);
  });

  testWidgets('a plot opens its own schedules and starts new ones on that plot', (tester) async {
    await app.pumpApp(tester, app.up);
    await tester.binding.setSurfaceSize(const Size(412, 1700));
    await go(tester, '/plots/a');
    await tap(tester, find.text('Schedules of this plot'));
    expect(app.schedulesApi.calls, contains('list upcoming null a null  1'));
    expect(find.widgetWithText(InputChip, 'All plots'), findsNothing, reason: 'the plot is fixed here');
    await tap(tester, find.text('Add schedule'));
    expect(find.widgetWithText(OutlinedButton, 'Plot 7'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the calendar marks the days with something and lists the chosen day', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Calendar'));
    expect(app.schedulesApi.calls.where((c) => c.startsWith('occurrences')), isNotEmpty);
    expect(find.textContaining('Today ·'), findsOneWidget);
    expect(find.text('Slab check'), findsOneWidget, reason: "today's schedule is listed under the calendar");
    expect(find.text('Add schedule'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('adding a schedule checks the form and sends only what was entered', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/new');
    await tall(tester);
    await tap(tester, find.text('Save schedule'));
    expect(find.text('Required'), findsOneWidget);
    expect(app.schedulesApi.calls, isNot(contains('create')));

    await tester.enterText(field('Title'), 'Check the roof');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Site visit'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'High'));
    await tap(tester, find.widgetWithText(ChoiceChip, '1 hour before'));
    await tap(tester, find.text('Save schedule'));
    expect(app.schedulesApi.sent?['title'], 'Check the roof');
    expect(app.schedulesApi.sent?['kind'], 'site_visit');
    expect(app.schedulesApi.sent?['priority'], 'high');
    expect(app.schedulesApi.sent?['plotId'], isNull, reason: 'general: no plot');
    expect(app.schedulesApi.sent?['dueTime'], isNull, reason: 'all day');
    expect(app.schedulesApi.sent?['recurrence'], 'none');
    expect(app.schedulesApi.sent?['recurrenceUntil'], isNull);
    expect(app.schedulesApi.sent?['remindBeforeMinutes'], 60);
    expect(app.schedulesApi.sent?['dueDate'], inDays(0));
    expect(find.text('Schedule saved'), findsOneWidget);
    expect(find.text('Schedule'), findsOneWidget, reason: 'the new schedule opens');
    await app.close(tester);
  });

  testWidgets('a repeat asks for an end date, and a plot can be chosen', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/new');
    await tall(tester);
    expect(find.text('Repeat until (optional)'), findsNothing);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Every week'));
    expect(find.text('Repeat until (optional)'), findsOneWidget);
    await tester.enterText(field('Title'), 'Weekly walk');
    await tap(tester, find.widgetWithText(OutlinedButton, 'General (no plot)'));
    await tap(tester, find.text('Plot 5').last);
    await tap(tester, find.text('Save schedule'));
    expect(app.schedulesApi.sent?['recurrence'], 'weekly');
    expect(app.schedulesApi.sent?['plotId'], 'b');
    await app.close(tester);
  });

  testWidgets('the server refusing a schedule is shown and the form is kept', (tester) async {
    app.schedulesApi.refusal = const ApiException(
      ApiFailure.server,
      'This schedule already exists for the same plot, date and time',
      code: 'DUPLICATE',
      status: 409,
    );
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/new');
    await tall(tester);
    await tester.enterText(field('Title'), 'Kept on the form');
    await tap(tester, find.text('Save schedule'));
    expect(find.textContaining('already exists'), findsOneWidget);
    expect(find.text('Kept on the form'), findsOneWidget);
    expect(find.text('Schedule saved'), findsNothing);
    await app.close(tester);
  });

  testWidgets('a schedule opens in full and is marked done', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/1');
    await tall(tester);
    expect(find.text('Slab check'), findsOneWidget);
    expect(find.text('Site visit'), findsOneWidget);
    expect(find.text('11:30 PM'), findsOneWidget);
    expect(find.text('1 hour before'), findsOneWidget);
    await tap(tester, find.text('Mark as done'));
    expect(app.schedulesApi.calls, contains('complete 1'));
    expect(find.text('Marked as done'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a repeating schedule is done for one date and moves on', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/3');
    await tall(tester);
    expect(find.text('Every week'), findsOneWidget);
    await tap(tester, find.text('Done for this date'));
    expect(app.schedulesApi.calls, contains('complete 3'));
    expect(find.text('Done. Moved to the next date'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a supplier reminder can be moved or cancelled but never paid or ticked off from here', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/2');
    await tall(tester);
    expect(find.text('Pay Cauvery Traders'), findsOneWidget);
    expect(find.text('Cauvery Traders'), findsOneWidget);
    expect(find.text('₹12,500'), findsOneWidget);
    expect(find.textContaining('never makes a payment'), findsOneWidget);
    expect(find.text('Mark as done'), findsNothing);
    expect(find.text('Done for this date'), findsNothing);
    expect(find.text('Open supplier'), findsOneWidget);
    expect(find.text('Reschedule'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('rescheduling asks for the date and the time', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/3');
    await tall(tester);
    await tap(tester, find.text('Reschedule'));
    expect(find.text('Move to'), findsOneWidget);
    await tap(tester, find.text('OK'));
    await tap(tester, find.text('OK'));
    expect(app.schedulesApi.calls, contains('reschedule 3'));
    expect(app.schedulesApi.sent?['dueDate'], isA<String>());
    expect(app.schedulesApi.sent?.containsKey('dueTime'), isTrue);
    expect(find.textContaining('Moved to'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('cancelling asks first, and keeps the schedule if you change your mind', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/3');
    await tall(tester);
    await tap(tester, find.text('Cancel schedule'));
    expect(find.text('Cancel all repeats?'), findsOneWidget);
    await tap(tester, find.text('Keep it'));
    expect(app.schedulesApi.calls, isNot(contains('cancel 3')));
    await tap(tester, find.text('Cancel schedule'));
    await tap(tester, find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel schedule')));
    expect(app.schedulesApi.calls, contains('cancel 3'));
    expect(find.text('Schedule cancelled'), findsOneWidget);
    expect(find.textContaining('Cancelled on'), findsOneWidget);
    expect(find.text('Mark as done'), findsNothing, reason: 'nothing more can be done to it');
    await app.close(tester);
  });

  testWidgets('a refusal from the server is shown on the schedule', (tester) async {
    app.schedulesApi.refusal = refused;
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/1');
    await tall(tester);
    await tap(tester, find.text('Mark as done'));
    expect(find.text(refused.message), findsOneWidget);
    expect(find.text('Marked as done'), findsNothing);
    await app.close(tester);
  });

  testWidgets('a done schedule is read only', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/5');
    await tall(tester);
    expect(find.textContaining('Done on'), findsOneWidget);
    for (final label in ['Mark as done', 'Reschedule', 'Edit', 'Cancel schedule']) {
      expect(find.text(label), findsNothing, reason: label);
    }
    await app.close(tester);
  });

  testWidgets('editing fills the form and sends the change', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/3/edit');
    await tall(tester);
    expect(find.text('Buy tools'), findsOneWidget);
    await tester.enterText(field('Title'), 'Buy more tools');
    await tap(tester, find.text('Save schedule'));
    expect(app.schedulesApi.calls, contains('update 3'));
    expect(app.schedulesApi.sent?['title'], 'Buy more tools');
    expect(app.schedulesApi.sent?['recurrence'], 'weekly');
    await app.close(tester);
  });

  testWidgets('a supplier payment reminder needs a supplier and an amount, and pays nothing', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules/supplier/new');
    await tall(tester);
    await tap(tester, find.text('Save reminder'));
    expect(find.text('Choose the supplier'), findsNWidgets(2), reason: 'the button and the message');
    expect(find.text('Required'), findsOneWidget);
    expect(find.textContaining('does not pay the supplier'), findsOneWidget);
    expect(app.schedulesApi.calls, isNot(contains('createSupplierReminder')));

    await tap(tester, find.widgetWithText(OutlinedButton, 'Choose the supplier'));
    await tap(tester, find.byType(ListTile).first);
    await tester.enterText(field('Amount (₹)'), '0');
    await tap(tester, find.text('Save reminder'));
    expect(find.text('Must be more than zero'), findsOneWidget);
    await tester.enterText(field('Amount (₹)'), '2,500.50');
    await tap(tester, find.text('Save reminder'));
    expect(app.schedulesApi.sent?['amount'], '2500.50');
    expect(app.schedulesApi.sent?['supplierId'], isNotNull);
    expect(app.schedulesApi.sent?['dueDate'], inDays(0));
    expect(
      app.suppliersApi.calls.where((c) => c.toLowerCase().contains('pay')),
      isEmpty,
      reason: 'no payment was made',
    );
    await app.close(tester);
  });

  testWidgets('reminders are put on the phone for what is coming, and nothing is doubled', (tester) async {
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules');
    expect(app.notifications.initialised, isTrue);
    final ids = app.notifications.pending.keys.toSet();
    expect(ids, contains(reminderId('2', inDays(2))), reason: 'the supplier reminder, 9:00 on its day');
    expect(ids, contains(reminderId('3', inDays(4))));
    expect(ids, isNot(contains(reminderId('4', inDays(-3)))), reason: 'overdue');
    expect(ids, isNot(contains(reminderId('5', inDays(-5)))), reason: 'done');
    expect(ids, isNot(contains(reminderId('6', inDays(-6)))), reason: 'cancelled');
    final supplier = app.notifications.pending[reminderId('2', inDays(2))]!;
    expect(supplier.title, 'Pay Cauvery Traders');
    expect(supplier.body, contains('Supplier payment due'));
    expect(supplier.body, contains('₹12,500'));
    expect(supplier.payload, '2');
    expect(
      supplier.at,
      DateTime.utc(
        int.parse(inDays(2).substring(0, 4)),
        int.parse(inDays(2).substring(5, 7)),
        int.parse(inDays(2).substring(8, 10)),
        9,
      ),
    );
    expect(app.notifications.pending.length, app.notifications.pending.keys.toSet().length);
    await app.close(tester);
  });

  testWidgets('cancelling or finishing a schedule removes its reminder', (tester) async {
    await app.pumpApp(tester, app.up);
    final id = reminderId('2', inDays(2));
    expect(app.notifications.pending, contains(id));
    await go(tester, '/schedules/2');
    await tall(tester);
    await tap(tester, find.text('Cancel schedule'));
    await tap(tester, find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel schedule')));
    expect(app.notifications.pending, isNot(contains(id)));
    expect(app.notifications.cancelledEver, contains(id));
    await app.close(tester);
  });

  testWidgets('signing out removes every reminder from the phone', (tester) async {
    await app.pumpApp(tester, app.up);
    expect(app.notifications.pending, isNotEmpty);
    await app.openAccount(tester);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Admin sign in'), findsOneWidget);
    expect(app.notifications.pending, isEmpty, reason: 'nothing of the business rings on a signed-out phone');
    await app.close(tester);
  });

  testWidgets('tapping a reminder opens its schedule, also when the tap started the app', (tester) async {
    await app.pumpApp(tester, app.up);
    app.notifications.tap!('2');
    await tester.pumpAndSettle();
    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('Cauvery Traders'), findsOneWidget);
    await app.close(tester);

    app.notifications = FakeNotificationPlatform()..launched = '3';
    await app.pumpApp(tester, app.up);
    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('Buy tools'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('without the permission a banner asks for it, and reminders start once it is given', (tester) async {
    app.notifications = FakeNotificationPlatform(allowed: false);
    await app.pumpApp(tester, app.up);
    expect(app.notifications.pending, isEmpty);
    await go(tester, '/schedules');
    expect(find.textContaining('Reminders are off'), findsOneWidget);
    await tap(tester, find.text('Allow notifications'));
    expect(app.notifications.requests, 1);
    expect(find.textContaining('Reminders are off'), findsNothing);
    expect(app.notifications.pending, isNotEmpty, reason: 'set as soon as it is allowed');
    await app.close(tester);
  });

  testWidgets('a refused permission sends the person to the settings', (tester) async {
    app.notifications = FakeNotificationPlatform(allowed: false)..grantsOnRequest = false;
    await app.pumpApp(tester, app.up);
    await go(tester, '/schedules');
    await tap(tester, find.text('Allow notifications'));
    expect(find.textContaining('Reminders are off'), findsOneWidget);
    expect(find.text('Open notification settings'), findsOneWidget);
    await tap(tester, find.text('Open notification settings'));
    expect(app.notifications.settingsOpened, 1);
    expect(app.notifications.pending, isEmpty);
    await app.close(tester);
  });

  testWidgets('offline, saved schedules can be read and searched but nothing can be changed', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await app.pumpApp(tester, app.up, saved: database);
    await go(tester, '/schedules');
    await go(tester, '/schedules/3');
    await app.close(tester);

    app.schedulesApi.failure = offline;
    app.dashboard.failure = offline;
    await app.pumpApp(tester, app.down, network: false, saved: database);
    await go(tester, '/schedules');
    expect(find.text('Buy tools'), findsOneWidget);
    expect(find.textContaining('Saved copy'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add schedule')).onPressed, isNull);
    expect(
      tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Add supplier payment reminder')).onPressed,
      isNull,
    );

    await tester.enterText(find.byType(TextField), 'tools');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Buy tools'), findsOneWidget);
    expect(find.text('Slab check'), findsNothing);

    await go(tester, '/schedules/3');
    await tall(tester);
    expect(find.text('Every week'), findsOneWidget, reason: 'a saved schedule opens offline');
    for (final label in ['Done for this date', 'Reschedule', 'Edit', 'Cancel schedule']) {
      expect(
        tester
            .widget<ButtonStyleButton>(
              find
                  .ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))
                  .first,
            )
            .onPressed,
        isNull,
        reason: label,
      );
    }
    expect(
      app.schedulesApi.calls.where((c) => RegExp('^(create|update|complete|cancel|reschedule)').hasMatch(c)),
      isEmpty,
    );
    await app.close(tester);
  });
}
