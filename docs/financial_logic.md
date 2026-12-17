# Financial logic

Rules enforced by the database. All of them are live (migrations up to `008`, applied 2026-12-18). The numbers
in headings name the migration that adds each rule.

## Payments

Money paid against an expense goes through `payments` and `payment_allocations`.

| `payment_kind` | Party | May pay | Transaction type |
|---|---|---|---|
| `supplier` | Supplier | That supplier's bills | `supplier_payment` |
| `wage` | Worker, or none for a whole day | Labour expenses | `wage_payment` |
| `direct` | None | Expenses with no supplier and no attendance | `expense_payment` |

Money can also move as `account_transfer` or `money_in` (needs a source).

- Supplier outstanding = that supplier's posted bills less posted allocations to them. Wage payments never count.
- Account balance = opening balance + ledger debits (money in) - ledger credits (money out).

## Saving an expense (`008`)

In one transaction: insert the expense as `draft`, add its items or attendance, set it to `posted`, then add any
payment. Lines cannot be written to a posted or cancelled expense.

- A bill needs at least one item, and its amount equals the sum of `line_total` (each line rounded to paise).
- A labour expense has attendance and no items; its amount equals the sum of the wages.

## Workers and attendance (`006`, `007`)

- A worker belongs to one plot and can only be marked on that plot's days. Someone working on two plots needs a
  separate worker record (and party) for each.
- The wage starts as rate x 1, 0.5 or 0 and can be edited while the day is a draft. Absent is always 0.
- One attendance per worker per date. Another worker can be added for the same date with a new entry.
  Cancelling an expense frees its dates.
- The attendance date equals the expense date.
- A worker with attendance keeps their plot and party.

## Accounts (`006`, `008`)

- The opening date defaults to today and cannot be in the future. No money movement may be dated before it, so set
  an earlier opening date before entering older transactions.
- The opening date cannot move past existing entries.
- The type of an account with entries cannot change.

## Locked records (D11)

Once an expense, payment or account transaction is **posted or cancelled**:

| Record | Allowed | Refused |
|---|---|---|
| Expense | Edit notes, description, invoice number and date; cancel | Change amount, date, plot, supplier or payment terms; delete |
| Payment | Edit notes, description, reference number; cancel | Change amount, date, account, party or kind; delete |
| Account transaction | Edit description; cancel | Anything else; delete |
| Allocation | - | Change, delete, or add to a cancelled payment |
| Ledger entry, audit log | - | Change or delete |
| Attendance of a posted day | - | Change, delete or add (`008`) |
| Items of a posted bill (`008`) | - | Change, delete or add |

`TRUNCATE` is refused on these tables (`008`).

To correct a mistake, cancel the record and enter it again. The app's "edit" buttons can only offer the text fields.

Cancelling adds opposite ledger entries dated that day (or the original date if later) and writes to `audit_logs`.
A paid-now expense and its payment are cancelled together. A pay-later bill with payments is cancelled after them.

## Supplier advances are not supported

Every posted payment must be fully allocated to existing bills. Money cannot be paid to a supplier before there is
a bill, and a payment cannot exceed what is owed. Supporting advances would need a new migration and a rule for how
an advance appears in supplier outstanding.

## Balances and dates

- No account may be below zero at the end of any day. Enter money received, with its real date, before entering the
  spending that used it.
- Money cannot be posted with a future date (India time).
- Two payments from one account, or against one bill, are processed one after the other.

## What the backend must do

- Save expenses as draft, then lines, then posted.
- Set `app.admin_id` in each transaction, so `audit_logs` records who acted.
- Save a request key in `idempotency_keys` in the same transaction as the money movement.
- Retry once on a serialization failure or deadlock.
- Ask which account when more than one has the chosen type.

## Not covered

- `expense_attachments` is not locked; file uploads are outside the product.
- An opening balance can still be edited, as long as no day becomes negative.
- Account `is_active` is not checked when posting.
- `anon` and `authenticated` still hold table privileges. Row level security blocks their row access.
