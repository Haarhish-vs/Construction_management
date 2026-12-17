import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// One cached server table: where it is stored and how a JSON record from the API becomes a row.
class Dataset<D> {
  const Dataset(this.name, this.table, this.fromJson);

  final String name;
  final TableInfo<Table, D> Function(AppDatabase db) table;

  /// Keys are camelCase. Money must arrive as text; a number is refused.
  final D Function(Map<String, dynamic> json) fromJson;
}

abstract final class Datasets {
  static final customers = Dataset<Customer>('customers', (db) => db.customers, Customer.fromJson);
  static final plots = Dataset<Plot>('plots', (db) => db.plots, Plot.fromJson);
  static final constructionProjects = Dataset<ConstructionProject>(
    'construction_projects',
    (db) => db.constructionProjects,
    ConstructionProject.fromJson,
  );
  static final constructionSchedules = Dataset<ConstructionSchedule>(
    'construction_schedules',
    (db) => db.constructionSchedules,
    ConstructionSchedule.fromJson,
  );
  static final dailyNotes = Dataset<DailyNote>('daily_notes', (db) => db.dailyNotes, DailyNote.fromJson);
  static final parties = Dataset<Party>('parties', (db) => db.parties, Party.fromJson);
  static final partyRoleAssignments = Dataset<PartyRoleAssignment>(
    'party_role_assignments',
    (db) => db.partyRoleAssignments,
    PartyRoleAssignment.fromJson,
  );
  static final labourWorkers = Dataset<LabourWorker>('labour_workers', (db) => db.labourWorkers, LabourWorker.fromJson);
  static final labourEntries = Dataset<LabourEntry>('labour_entries', (db) => db.labourEntries, LabourEntry.fromJson);
  static final labourEntryWorkers = Dataset<LabourEntryWorker>(
    'labour_entry_workers',
    (db) => db.labourEntryWorkers,
    LabourEntryWorker.fromJson,
  );
  static final expenseCategories = Dataset<ExpenseCategory>(
    'expense_categories',
    (db) => db.expenseCategories,
    ExpenseCategory.fromJson,
  );
  static final materials = Dataset<MaterialItem>('materials', (db) => db.materials, MaterialItem.fromJson);
  static final expenses = Dataset<Expense>('expenses', (db) => db.expenses, Expense.fromJson);
  static final expenseItems = Dataset<ExpenseItem>('expense_items', (db) => db.expenseItems, ExpenseItem.fromJson);
  static final financialAccounts = Dataset<FinancialAccount>(
    'financial_accounts',
    (db) => db.financialAccounts,
    FinancialAccount.fromJson,
  );
  static final accountTransactions = Dataset<AccountTransaction>(
    'account_transactions',
    (db) => db.accountTransactions,
    AccountTransaction.fromJson,
  );
  static final accountLedgerEntries = Dataset<AccountLedgerEntry>(
    'account_ledger_entries',
    (db) => db.accountLedgerEntries,
    AccountLedgerEntry.fromJson,
  );
  static final payments = Dataset<Payment>('payments', (db) => db.payments, Payment.fromJson);
  static final paymentAllocations = Dataset<PaymentAllocation>(
    'payment_allocations',
    (db) => db.paymentAllocations,
    PaymentAllocation.fromJson,
  );
  static final scheduledPayments = Dataset<ScheduledPayment>(
    'scheduled_payments',
    (db) => db.scheduledPayments,
    ScheduledPayment.fromJson,
  );

  static final all = [
    customers,
    plots,
    constructionProjects,
    constructionSchedules,
    dailyNotes,
    parties,
    partyRoleAssignments,
    labourWorkers,
    labourEntries,
    labourEntryWorkers,
    expenseCategories,
    materials,
    expenses,
    expenseItems,
    financialAccounts,
    accountTransactions,
    accountLedgerEntries,
    payments,
    paymentAllocations,
    scheduledPayments,
  ];
}
