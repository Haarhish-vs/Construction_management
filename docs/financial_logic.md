# Financial logic

Stage 3, approved 2026-12-18. It covers every money rule of the app: what is stored, what is checked and how
each figure on screen is calculated.

Each rule is marked:

| Mark | Meaning |
|---|---|
| **DB** | Enforced by the live database (migrations `002`-`008`). |
| **009** | Enforced by the live database since migration `009` (applied and verified 2026-12-18). |
| **APP** | The backend must enforce or apply it. Nothing in the database does. |

All writes go through the Node.js backend. PostgreSQL is the source of truth.

## 1. Conventions

| Topic | Rule |
|---|---|
| Money | Rupees with two decimals, `numeric(14,2)`. Rounding is half away from zero. No floating point in backend or app (**APP**). |
| Today, dates | India time (`Asia/Kolkata`). A transaction date is a calendar date, without a time. |
| Status | `draft` (no effect), `posted` (counts), `reversed` (cancelled, never counts again). |
| Counting | Totals use **posted** records only. Drafts and cancelled records are excluded. |
| Display | Indian grouping. Short forms such as `₹45K` are for display only; calculate with full values. |

## 2. Excluded

No customer payments, receipts, instalments, dues or outstanding balances. Customers only own plots.

- `plots.construction_budget` and `final_estimate` are planning figures, never amounts owed.
- `plots.purchase_amount` is on no screen and is in **no** total (**APP**).
- "Add money" records money entering an account with a free-text source. It is not linked to a customer and there are
  no per-customer money totals.

## 3. Operations and validation

Common to all: a payment or transaction amount is greater than 0 (**DB**), money is never dated after today
(**DB**), one database transaction and one request key per action (5.5).

### 3.1 Bill (expense with items)

Save in this order: draft, items, post, then any payment (**DB**).

| Rule | Mark |
|---|---|
| Plot is optional (a bill with no plot is a general company expense, migration 010); supplier is optional | DB |
| At least one item; quantity > 0, rate >= 0 | DB |
| `line_total = round(quantity * rate, 2)`; `total = sum(line_total)` | DB |
| `paid_now`: paid in full by posted payments in the same operation | DB |
| `pay_later`: a supplier is required | DB |
| Total greater than 0 | 009 |
| Bill date not after today | 009 |
| The supplier has the role `supplier` or `contractor`, not only `worker` (checked when posted) | 009 |
| The supplier is active | APP |
| A `paid_now` payment is dated on the bill date and pays only that bill | APP |

### 3.2 Labour day (attendance)

| Rule | Mark |
|---|---|
| Saved like a bill, with attendance instead of items; no supplier | DB |
| A worker belongs to one plot and is marked only on that plot's days; two plots need two worker records | DB |
| One attendance per worker per date; another worker can be added for that date in a new entry | DB |
| Attendance date equals expense date | DB |
| Wage starts as rate x 1 (full), 0.5 (half), 0 (absent); may be edited before posting; absent is 0 | DB |
| `total = sum(wage)`; a day with everyone absent has total 0 and no payment | DB |
| A worker with attendance keeps their plot and party | DB |
| Paid from an account = `paid_now`; "Unpaid" = `pay_later` | DB |
| Date not after today | 009 |
| Only active workers | APP |
| With no daily rate, the wage must be typed for each present worker | APP |

### 3.3 Payments

| | Supplier | Wage | Direct |
|---|---|---|---|
| Pays | That supplier's bills | Labour expenses | Bills with no supplier |
| Party | Required | Worker, or none for a whole day | None |
| Partial amounts | Yes | Yes, with a worker | No, always the full bill |
| Transaction type | `supplier_payment` | `wage_payment` | `expense_payment` |

| Rule | Mark |
|---|---|
| Fully allocated: `amount = sum(allocations)` | DB |
| No bill is paid beyond its total; no worker beyond their wage | DB |
| Without a named worker the whole day is paid | DB |
| One specific account is chosen; the method fits its type (cash, UPI, bank or cheque) | DB |
| Payment date not after today | DB |
| Payment date not before the date of any bill it pays | 009 |
| The account is active | APP |
| The app proposes allocating to the oldest bill first; the user may change it | APP |

**Partial payments.** "Partly paid at purchase" is saved as `pay_later` followed by a payment in the same operation.
**Supplier advances are not supported**: nothing can be paid without a bill, or above what is owed.

### 3.4 Money in and transfers

| Rule | Mark |
|---|---|
| Money in: a destination account and a source text | DB |
| Transfer: two different accounts; never an expense | DB |
| Date not after today, not before the account's opening date | DB |
| The accounts are active | APP |

### 3.5 Accounts

| Rule | Mark |
|---|---|
| Opening balance >= 0; opening date defaults to today, is not in the future and cannot move past existing entries | DB |
| The type cannot change once the account has entries | DB |
| The opening balance may be edited only while the account has no entries (then no day may become negative) | 009 |
| Entries that were later cancelled still lock the opening balance | 009 |
| The app creates only cash, bank and UPI accounts, not `other` | APP |

**Balance adjustment** (`balance_adjustment`, **009**) is the only way to correct the balance of a used account:

- It raises one account or lowers one account, by an amount greater than 0, with a written reason.
- It is dated not after today and not before the opening date; no day may become negative.
- It is not money received, not an expense and not a transfer.
- It is written to `audit_logs` when posted. A wrong adjustment is cancelled, never edited; only the reason text can
  be edited (audited) and it cannot be blank.
- The backend allows it only on active accounts (**APP**).

### 3.6 Cancellations

A cancellation is one transaction, dated the day it is made (or the original date if later). It is written to
`audit_logs` and cannot be undone (**DB**).

| Cancel | What happens |
|---|---|
| `paid_now` bill or day | Its payment is cancelled, ledger entries are reversed, the expense becomes `reversed` |
| `pay_later` bill or day | Refused while it has posted payments; cancel those first |
| Payment | The whole payment, with every allocation; bills become unpaid again |
| Money in | Refused if the money has since been spent |
| Transfer | Refused if the receiving account no longer has the money |

### 3.7 Locked records

Once posted or cancelled (**DB**):

| Record | Allowed | Refused |
|---|---|---|
| Expense | Edit notes, description, invoice number and date; cancel | Change amount, date, plot, supplier or terms; delete |
| Payment | Edit notes, description, reference number; cancel | Change amount, date, account, party or kind; delete |
| Account transaction | Edit description; cancel | Anything else; delete |
| Allocation | - | Change, delete, or add to a cancelled payment |
| Items, attendance | - | Change, delete or add |
| Ledger entry, audit log | - | Change or delete |

`TRUNCATE` is refused on these tables. To correct a mistake, cancel and enter again.

## 4. Formulas

`Σ` sums posted records only.

### 4.1 Accounts

```
balance(A)            = opening_balance(A) + Σ debit(A) - Σ credit(A)          all ledger entries, adjustments included
balance(A, end of D)  = opening_balance(A) + Σ debit - Σ credit, entry_date <= D
total balance         = Σ balance(A) over every account, active or not
```

A debit is money in, a credit is money out. The ledger holds posting and reversal entries, so balances include both
without filtering on status.

For a period `[from, to]`:

```
period opening = balance(A, end of from - 1)        (not the account's opening_balance)
money in/out   = Σ debit / Σ credit in the period, without balance adjustments, leaving out a transaction
                 whose posting AND reversal are both in the period
adjustments    = Σ debit - Σ credit of balance adjustments in the period, with the same rule
period closing = period opening + money in - money out + adjustments
```

A transfer is money out of one account and into the other. Totals across all accounts exclude transfers. The
"Adjustments" line is shown only when it is not zero; the ledger names each entry "Balance adjustment" (**APP**).

Ledger screen: order by date; within a date money in before money out, then entry time. In that order the running
balance is never negative (**APP**).

### 4.2 Bills and suppliers

```
paid(bill)      = Σ allocations of posted payments to it
balance(bill)   = total - paid
bill status     = Unpaid (paid = 0) | Part paid (0 < paid < total) | Paid (paid = total)
billed(S)       = Σ total of posted expenses with party = S, including paid-now bills
paid(S)         = Σ paid(bill) over those bills
outstanding(S)  = billed(S) - paid(S)                  never negative
supplier due    = Σ outstanding(S);  "suppliers to pay" = number of S with outstanding > 0
outstanding(S, as of D) = the same, with bill date <= D and payment date <= D
```

Wages and direct payments never enter supplier figures.

### 4.3 Wages

For one worker and one labour day:

```
paid = wage                         if the day was paid as a whole (wage payment with no worker)
     = Σ that worker's allocations   otherwise
unpaid = wage - paid                status: Paid | Part paid | Unpaid
unpaid wages(worker) = Σ unpaid over their posted days
days(worker)         = Σ attendance units (full 1, half 0.5)
present on a day     = workers not marked absent
```

### 4.4 Spending

```
spent(filter)   = Σ total of posted expenses matching plot and date      by expense date, paid or not
by category     = Σ line_total by item category  +  Σ labour day total by the day's category
quantity        = Σ item quantity, separately for each unit (bags and kg are never added)
budget used %   = round(spent(plot) / construction_budget * 100);   not shown when the budget is 0
budget left     = construction_budget - spent(plot);                may be negative (over budget)
```

The category totals always add up to `spent`. Exceeding the budget is shown, never blocked (**APP**).
A category filter on the expense list shows a mixed bill with that category's amount only (**APP**).

## 5. Dates, balance, safety

### 5.1 Dates and back-dated entries
- A past date is allowed if the account was already open on it and no day's balance becomes negative (**DB**).
- Money received must be entered, with its real date, before the spending that used it (**DB**).
- A back-dated entry changes the reports and balances of that period. Reports are always calculated from current
  records; there is no period closing (**APP**).
- Cancelling changes past **expense** reports (the expense disappears from its own date). The **account** statement
  keeps the original entry on its date and shows the reversal on the cancellation date. This is intended.

### 5.2 Insufficient balance
No account may be below zero at the end of any day. The whole operation is refused and nothing is saved (**DB**). The
app names the account and date, and offers another account or, for a bill with a supplier or a labour day,
"Pay later" (**APP**).

### 5.3 Partial payments and reversals
See 3.3 and 3.6. Paid and unpaid status is always derived from allocations, never stored.

### 5.4 Concurrency
- Two operations on one account, or on one bill, run one after the other; the second sees the first (**DB**).
- Opposite transfers do not deadlock (**DB**). Other rare deadlocks or serialization errors: the backend retries the
  whole operation once (**APP**).

### 5.5 Duplicate requests
The app creates one key per user action and reuses it on retry. The backend stores it in `idempotency_keys` in the
same transaction as the write (**APP**). A repeat returns the first result; the same key with different content is
refused (**APP**).

## 6. Dashboard and reports

### 6.1 Home

| Figure | Calculation |
|---|---|
| Total expenses | `spent` for all plots and dates |
| Today / This month | `spent` for today / from the 1st to today |
| Active plots | Plots with status `active` |
| Supplier due | Σ outstanding |
| Labour | Attendance wages + contractor labour bills, all dates (formula below) |
| Cash, bank and UPI balance | Total balance |
| Upcoming | Pending payment reminders and planned site work, nearest first; overdue = date before today |
| Recent transactions | Posted expenses, plus payments made later against pay-later bills, newest first (**APP**) |

```
Labour = Σ total of posted labour days (expenses with attendance)
       + Σ line_total of items in labour-type categories on posted bills
```

Nothing is counted twice: a labour day has no items and a bill has no attendance. Payments are never added, so paid
and unpaid labour both count once. A contractor labour bill is an item in a category whose `category_type` is
`labour`, whoever the bill is from.

The other Home figures (added with the dashboard):

| Figure | Calculation |
|---|---|
| Money received | Σ posted "money in" by transaction date. Transfers, adjustments and opening balances are not money received |
| Money paid out | Σ posted payments by payment date, of every kind |
| Unpaid wages | Σ (total - paid) over posted labour days, all dates |
| Construction progress | Simple average of `progress_percentage` over stages that are not cancelled, on plots that are not cancelled |
| Upcoming dates | A reminder's due date; a stage not started by its planned start; a stage in progress by its planned end |

A period filter applies to expenses, categories, money received and paid out, labour and recent transactions. Balances,
supplier due, unpaid wages, plots, projects, progress and upcoming are always as of now.

A cancelled entry is left out of money received and paid out altogether, from its own date. An account statement
(4.1) still shows it with its reversal, so the two can differ for a period that contains only one of the two.

A project's progress is the same average over its own plot's stages. A plot's owner is entered with the plot (name and
phone, kept in `customers`); this adds no customer money of any kind.

### 6.2 Reports

| Report | Contents |
|---|---|
| Date report | `spent` and by category for the period. The monthly chart uses Monday-Sunday weeks, cut at the month's first and last day |
| Plot-wise | `spent`, by category, budget used and left; all dates |
| Category and material | Amount, quantity by unit and the bill lines, by period and plot |
| Labour-wise | One plot: wages and days per worker, from attendance only |
| Supplier outstanding | `outstanding` per supplier as of today, with reminder due dates |
| Account-wise | Period opening, money in, money out, adjustments and closing for each account |

Periods include today:

| Period | Dates |
|---|---|
| Today / Yesterday | That day only |
| 4 days / 15 days | Today and the 3 or 14 days before |
| Daily | One day |
| Weekly | Monday to Sunday |
| Monthly / This month | From the 1st; up to today for the current month |
| Yearly | Financial year, 1 April to 31 March, shown as `2026-27`; up to today for the current year |
| Custom | Both ends included |

### 6.3 Reminders
`scheduled_payments` are notes only. They never change a balance or an outstanding figure, and their amount may
differ from what is owed (**APP**).

Completion (**009**). A supplier's `pending` and `due` reminders become `paid`, with `auto_completed_at` set, when
that supplier's outstanding reaches zero because:

- a supplier payment on a pay-later bill is posted, or
- the last unpaid pay-later bill is cancelled.

| Case | Result |
|---|---|
| Paid-now purchase | Completes nothing |
| Reminder cancelled, or marked paid by hand | Left as it is |
| Payment cancelled and money is owed again | Reminders completed since that payment go back to `pending` |
| Bill cancelled to be re-entered, completing reminders | They stay completed; add the reminder again |
| Reminder created when nothing is owed | Stays `pending` until one of the two events above |

## 7. What the backend must do

- Save expenses as draft, then lines, then posted.
- Set `app.admin_id` in each transaction, so `audit_logs` records who acted.
- Use a request key for every money write (5.5).
- Retry once on a serialization failure or deadlock.
- Ask which account when more than one has the chosen type.
- Correct a used account's balance with an adjustment and its reason.
- Show database refusals as plain messages; never work around them.
- Offer "edit" only for text fields on posted records.

## 8. Stage 3 decisions

| Decision | Where |
|---|---|
| No future-dated expense, no zero bill, no bill in a worker's name, no payment before its bill: enforced by the database | 3.1-3.3, `009` |
| Inactive accounts are refused by the backend | 3.3, 3.4 |
| Home Labour is attendance wages plus contractor labour bills | 6.1 |
| Weeks run Monday to Sunday; the year is April to March | 6.2 |
| Supplier reminders complete themselves when nothing is owed | 6.3, `009` |
| A used account's opening balance is locked; corrections are adjustments | 3.5, `009` |

All of these database rules are live. The only zero total allowed is a labour day with everyone absent.

## 9. Not covered

- `expense_attachments` is not locked; file uploads are outside the product.
- `anon` and `authenticated` still hold table privileges. Row level security blocks their row access.
