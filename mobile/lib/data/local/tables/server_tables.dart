// Read-only copies of server tables, for viewing offline. There are deliberately no foreign keys (a list may
// be fetched before the records it refers to) and no login, audit or idempotency tables.
import 'package:drift/drift.dart';

@TableIndex(name: 'idx_customers_full_name', columns: {#fullName})
@DataClassName('Customer')
class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get customerCode => text()();
  TextColumn get fullName => text()();
  TextColumn get phone => text()();
  TextColumn get alternatePhone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isActive => boolean()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_plots_customer_id', columns: {#customerId})
@TableIndex(name: 'idx_plots_status', columns: {#status})
@DataClassName('Plot')
class Plots extends Table {
  TextColumn get id => text()();
  TextColumn get customerId => text()();
  TextColumn get plotCode => text()();
  TextColumn get plotName => text()();
  TextColumn get location => text().nullable()();
  TextColumn get areaValue => text().nullable()();
  TextColumn get areaUnit => text().nullable()();
  TextColumn get purchaseAmount => text()();
  TextColumn get constructionBudget => text()();
  TextColumn get status => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get finalEstimate => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_construction_projects_plot_id', columns: {#plotId})
@DataClassName('ConstructionProject')
class ConstructionProjects extends Table {
  TextColumn get id => text()();
  TextColumn get plotId => text()();
  TextColumn get projectName => text()();
  TextColumn get description => text().nullable()();
  TextColumn get startDate => text().nullable()();
  TextColumn get expectedCompletionDate => text().nullable()();
  TextColumn get actualCompletionDate => text().nullable()();
  TextColumn get status => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_construction_schedules_plot_id', columns: {#plotId})
@TableIndex(name: 'idx_construction_schedules_planned_start_date', columns: {#plannedStartDate})
@DataClassName('ConstructionSchedule')
class ConstructionSchedules extends Table {
  TextColumn get id => text()();
  TextColumn get plotId => text()();
  TextColumn get title => text()();
  TextColumn get description => text().nullable()();
  TextColumn get plannedStartDate => text().nullable()();
  TextColumn get plannedEndDate => text().nullable()();
  TextColumn get actualStartDate => text().nullable()();
  TextColumn get actualEndDate => text().nullable()();
  TextColumn get progressPercentage => text()();
  TextColumn get status => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_daily_notes_plot_id', columns: {#plotId})
@TableIndex(name: 'idx_daily_notes_note_date', columns: {#noteDate})
@DataClassName('DailyNote')
class DailyNotes extends Table {
  TextColumn get id => text()();
  TextColumn get plotId => text()();
  TextColumn get noteDate => text()();
  TextColumn get title => text().nullable()();
  TextColumn get workCompleted => text().nullable()();
  TextColumn get issues => text().nullable()();
  TextColumn get nextDayPlan => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_parties_party_name', columns: {#partyName})
@DataClassName('Party')
class Parties extends Table {
  TextColumn get id => text()();
  TextColumn get partyCode => text()();
  TextColumn get partyName => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get alternatePhone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isActive => boolean()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_party_role_assignments_party_id', columns: {#partyId})
@DataClassName('PartyRoleAssignment')
class PartyRoleAssignments extends Table {
  TextColumn get id => text()();
  TextColumn get partyId => text()();
  TextColumn get role => text()();
  TextColumn get createdAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_labour_workers_plot_id', columns: {#plotId})
@TableIndex(name: 'idx_labour_workers_party_id', columns: {#partyId})
@DataClassName('LabourWorker')
class LabourWorkers extends Table {
  TextColumn get id => text()();
  TextColumn get partyId => text()();
  TextColumn get workerCode => text()();
  TextColumn get skillCategory => text().nullable()();
  TextColumn get defaultDailyWage => text()();
  TextColumn get joiningDate => text().nullable()();
  BoolColumn get isActive => boolean()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get plotId => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_labour_entries_expense_id', columns: {#expenseId})
@TableIndex(name: 'idx_labour_entries_entry_date', columns: {#entryDate})
@DataClassName('LabourEntry')
class LabourEntries extends Table {
  TextColumn get id => text()();
  TextColumn get expenseId => text()();
  TextColumn get categoryId => text()();
  TextColumn get entryDate => text()();
  TextColumn get description => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_labour_entry_workers_labour_entry_id', columns: {#labourEntryId})
@TableIndex(name: 'idx_labour_entry_workers_worker_id', columns: {#workerId})
@DataClassName('LabourEntryWorker')
class LabourEntryWorkers extends Table {
  TextColumn get id => text()();
  TextColumn get labourEntryId => text()();
  TextColumn get workerId => text()();
  TextColumn get attendanceStatus => text()();
  TextColumn get dailyWageSnapshot => text()();
  TextColumn get attendanceUnits => text().nullable()();
  TextColumn get wageAmount => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ExpenseCategory')
class ExpenseCategories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get categoryType => text()();
  IntColumn get displayOrder => integer()();
  BoolColumn get isSystem => boolean()();
  BoolColumn get isActive => boolean()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_materials_category_id', columns: {#categoryId})
@DataClassName('MaterialItem')
class Materials extends Table {
  TextColumn get id => text()();
  TextColumn get categoryId => text()();
  TextColumn get materialName => text()();
  TextColumn get defaultUnit => text().nullable()();
  BoolColumn get isActive => boolean()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_expenses_plot_id', columns: {#plotId})
@TableIndex(name: 'idx_expenses_party_id', columns: {#partyId})
@TableIndex(name: 'idx_expenses_expense_date', columns: {#expenseDate})
@DataClassName('Expense')
class Expenses extends Table {
  TextColumn get id => text()();
  TextColumn get expenseNumber => text()();
  TextColumn get plotId => text()();
  TextColumn get partyId => text().nullable()();
  TextColumn get expenseDate => text()();
  TextColumn get invoiceNumber => text().nullable()();
  TextColumn get invoiceDate => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get totalAmount => text()();
  TextColumn get status => text()();
  TextColumn get postedAt => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get paymentTerms => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_expense_items_expense_id', columns: {#expenseId})
@TableIndex(name: 'idx_expense_items_category_id', columns: {#categoryId})
@DataClassName('ExpenseItem')
class ExpenseItems extends Table {
  TextColumn get id => text()();
  TextColumn get expenseId => text()();
  TextColumn get categoryId => text()();
  TextColumn get materialId => text().nullable()();
  TextColumn get itemDescription => text()();
  TextColumn get quantity => text()();
  TextColumn get unit => text().nullable()();
  TextColumn get unitPrice => text()();
  TextColumn get lineTotal => text().nullable()();
  TextColumn get createdAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('FinancialAccount')
class FinancialAccounts extends Table {
  TextColumn get id => text()();
  TextColumn get accountName => text()();
  TextColumn get accountType => text()();
  TextColumn get institutionName => text().nullable()();
  TextColumn get accountReference => text().nullable()();
  TextColumn get openingBalance => text()();
  BoolColumn get isActive => boolean()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get openingDate => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_account_transactions_transaction_date', columns: {#transactionDate})
@TableIndex(name: 'idx_account_transactions_source_account_id', columns: {#sourceAccountId})
@TableIndex(name: 'idx_account_transactions_destination_account_id', columns: {#destinationAccountId})
@DataClassName('AccountTransaction')
class AccountTransactions extends Table {
  TextColumn get id => text()();
  TextColumn get transactionNumber => text()();
  TextColumn get transactionType => text()();
  TextColumn get paymentId => text().nullable()();
  TextColumn get sourceAccountId => text().nullable()();
  TextColumn get destinationAccountId => text().nullable()();
  TextColumn get transactionDate => text()();
  TextColumn get amount => text()();
  TextColumn get description => text().nullable()();
  TextColumn get status => text()();
  TextColumn get postedAt => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get moneySource => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_account_ledger_entries_account_id', columns: {#accountId})
@TableIndex(name: 'idx_account_ledger_entries_entry_date', columns: {#entryDate})
@TableIndex(name: 'idx_account_ledger_entries_transaction_id', columns: {#transactionId})
@DataClassName('AccountLedgerEntry')
class AccountLedgerEntries extends Table {
  TextColumn get id => text()();
  TextColumn get transactionId => text()();
  TextColumn get accountId => text()();
  TextColumn get entryType => text()();
  TextColumn get amount => text()();
  TextColumn get entryDate => text()();
  TextColumn get description => text().nullable()();
  TextColumn get createdAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_payments_party_id', columns: {#partyId})
@TableIndex(name: 'idx_payments_account_id', columns: {#accountId})
@TableIndex(name: 'idx_payments_payment_date', columns: {#paymentDate})
@DataClassName('Payment')
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get paymentNumber => text()();
  TextColumn get partyId => text().nullable()();
  TextColumn get accountId => text()();
  TextColumn get paymentDate => text()();
  TextColumn get amount => text()();
  TextColumn get paymentMethod => text()();
  TextColumn get referenceNumber => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get status => text()();
  TextColumn get postedAt => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get paymentKind => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_payment_allocations_payment_id', columns: {#paymentId})
@TableIndex(name: 'idx_payment_allocations_expense_id', columns: {#expenseId})
@DataClassName('PaymentAllocation')
class PaymentAllocations extends Table {
  TextColumn get id => text()();
  TextColumn get paymentId => text()();
  TextColumn get expenseId => text()();
  TextColumn get allocatedAmount => text()();
  TextColumn get createdAt => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_scheduled_payments_party_id', columns: {#partyId})
@TableIndex(name: 'idx_scheduled_payments_due_date', columns: {#dueDate})
@TableIndex(name: 'idx_scheduled_payments_status', columns: {#status})
@DataClassName('ScheduledPayment')
class ScheduledPayments extends Table {
  TextColumn get id => text()();
  TextColumn get partyId => text()();
  TextColumn get expenseId => text().nullable()();
  TextColumn get amount => text()();
  TextColumn get dueDate => text()();
  TextColumn get status => text()();
  TextColumn get description => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get autoCompletedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
