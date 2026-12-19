# API

Base address: `http://<host>:5000/api/v1`. The Android emulator reaches the development machine at `10.0.2.2`.

## Endpoints

| Method and path | Purpose | Success | Failure |
|---|---|---|---|
| `GET /api/v1/health` | Server is running | `{ "status": "ok", "uptimeSeconds": 12 }` | - |
| `GET /api/v1/health/database` | Database answers | `{ "status": "ok", "latencyMs": 40 }` | 503 |
| `GET /health` | Uptime monitors; no envelope | `{ "status": "ok" }` | - |

These need no sign-in. Every endpoint added by a feature module goes behind `requireAdmin`.

## Sign-in

| Method and path | Needs a token | Purpose |
|---|---|---|
| `POST /auth/login` | No | Email and password for a token |
| `GET /auth/me` | Yes | The signed-in admin; checks the token |
| `POST /auth/logout` | Yes | Ends this token on the server |

Send the token as `Authorization: Bearer <token>`. It lasts `JWT_EXPIRES_IN` (default 12h); there is no refresh token.

`POST /api/v1/auth/login`

```json
{ "email": "admin@example.com", "password": "<password>" }
```

```json
{ "success": true,
  "data": { "token": "<jwt>", "tokenType": "Bearer", "expiresAt": "2026-12-19T03:00:00.000Z",
            "admin": { "id": "<uuid>", "email": "admin@example.com" } } }
```

A wrong password, an unknown email and a disabled account get the same answer (401):

```json
{ "success": false,
  "error": { "code": "INVALID_CREDENTIALS", "message": "Email or password is incorrect" },
  "requestId": "..." }
```

`GET /api/v1/auth/me`

```json
{ "success": true,
  "data": { "admin": { "id": "<uuid>", "email": "admin@example.com", "lastLoginAt": "2026-12-18T15:00:00.000Z" },
            "expiresAt": "2026-12-19T03:00:00.000Z" } }
```

`POST /api/v1/auth/logout` (no body)

```json
{ "success": true, "data": { "loggedOut": true } }
```

A token stops working when it expires (`TOKEN_EXPIRED`), after logout, when the password changes or when the account is
disabled (`UNAUTHORIZED`). Logout stores the token's id and expiry in `app_settings` under `auth.revoked_tokens`.
Ten failed sign-ins from one address in 15 minutes are refused (`TOO_MANY_ATTEMPTS`); the count restarts with the server.

## Dashboard

All need a token, and all only read.

| Method and path | Purpose |
|---|---|
| `GET /dashboard` | Every figure on the Home screen |
| `GET /dashboard/transactions` | Posted expenses and later payments, newest first, paged |
| `GET /dashboard/upcoming` | Pending payment reminders and planned work, nearest first, paged |

`period` is `all` (default), `today`, `month`, `year` (from 1 April) or `custom` with `from` and `to`
(`YYYY-MM-DD`). Named periods end today in India. `page` (default 1) and `limit` (default 25, at most 100) page the two
lists; `upcoming` takes no period.

`GET /api/v1/dashboard?period=month`

```json
{ "success": true, "data": {
    "today": "2026-12-18",
    "period": { "key": "month", "from": "2026-12-01", "to": "2026-12-18" },
    "expenses": { "total": "75000.00", "today": "8000.00", "thisMonth": "75000.00",
                  "byCategory": [{ "id": "<uuid>", "name": "Cement", "type": "material", "amount": "75000.00" }] },
    "money": { "received": "100000.00", "paidOut": "60000.00", "balance": "177000.00",
               "balanceByType": [{ "type": "cash", "amount": "12000.00" }] },
    "plots": { "total": 14, "active": 12, "onHold": 1, "completed": 1, "cancelled": 0 },
    "projects": { "total": 3, "notStarted": 0, "inProgress": 3, "onHold": 0, "completed": 0, "cancelled": 0 },
    "progress": { "stages": 4, "pending": 1, "inProgress": 2, "onHold": 0, "completed": 1, "averagePercent": 45 },
    "suppliers": { "outstanding": "45000.00", "count": 2 },
    "wages": { "unpaid": "7000.00", "workers": 1 },
    "labour": { "total": "62000.00", "wages": "50000.00", "contractorBills": "12000.00",
                "daysWorked": "41.5", "activeWorkers": 6, "presentToday": 4 } } }
```

`GET /api/v1/dashboard/transactions?period=all&page=1&limit=20`

```json
{ "success": true,
  "data": [{ "kind": "expense", "id": "<uuid>", "date": "2026-12-18", "amount": "3500.00", "title": "Cement +1 more",
             "plot": "Plot 7", "party": null, "account": "Cash in hand", "status": "paid" }],
  "meta": { "page": 1, "limit": 20, "total": 1 } }
```

`GET /api/v1/dashboard/upcoming`

```json
{ "success": true,
  "data": [{ "kind": "payment", "id": "<uuid>", "date": "2026-12-19", "title": "Sri Murugan Traders",
             "detail": "Supplier payment", "amount": "18000.00", "status": "pending", "overdue": false }],
  "meta": { "page": 1, "limit": 25, "total": 1 } }
```

## Plots and projects

All need a token. Nothing is deleted: a plot, project or stage that is no longer wanted is set to `cancelled`.

| Method and path | Purpose |
|---|---|
| `GET /plots` | Plots by name, paged. `search`, `status`, `project` |
| `POST /plots` | Add a plot and its owner |
| `GET /plots/owners` | Owners already recorded (at most 20). `search` |
| `GET /plots/:id` | Details, spending by category, budget left, project and stages |
| `PATCH /plots/:id` | Change any of the plot's fields |
| `GET /projects` | Projects, paged. `search`, `status`, `plotId` |
| `POST /projects` | Add the construction project of a plot |
| `GET /projects/:id` | A project with its stages |
| `PATCH /projects/:id` | Change a project |
| `POST /projects/:id/stages` | Add a construction stage |
| `PATCH /projects/:id/stages/:stageId` | Change a stage |

- **Plot:** `name` (unique, ignoring case), `ownerName`, `ownerPhone` (7 to 15 digits) are required. Optional:
  `location`, `areaValue` with `areaUnit`, `constructionBudget`, `finalEstimate`, `status`, `notes`. Money and area are
  text numbers. An owner with the same name and phone is reused. Purchase amount is not accepted or returned.
- **Project:** `plotId` and `name` are required; a plot has one project, and a cancelled plot gets none. `status` is
  `not_started`, `in_progress`, `on_hold`, `completed` or `cancelled`. Completing sets `actualCompletionDate` (today
  unless given); reopening clears it.
- **Stage:** `title` is required; `status`, `progressPercent` (0 to 100; a completed stage is 100), planned and actual
  dates, `notes`. A project's `progressPercent` is the average of its stages that are not cancelled.
- **Plot list filters:** `status` is a plot status; `project` is `any`, `none` or a project status. `meta` holds
  `page`, `limit`, `total` and `active` (all active plots).
- **Errors:** `400 VALIDATION_ERROR`, `401 UNAUTHORIZED`, `404 NOT_FOUND`, `409 DUPLICATE`, `422 RULE_VIOLATION`.

## Customers

All need a token. Identity, contact details and plots only: there is no customer money anywhere. Nothing is deleted.

| Method and path | Purpose |
|---|---|
| `GET /customers` | By name, paged. `search` (name, phone, email), `status` = `active` (default), `archived`, `all` |
| `POST /customers` | Add a customer |
| `GET /customers/:id` | Details and their plots |
| `PATCH /customers/:id` | Change details; `isActive: false` archives, `true` restores |
| `POST /customers/:id/plots` | `{ plotId }`: make this customer the plot's owner |
| `POST /customers/:id/plots/:plotId/unlink` | `{ newCustomerId }`: hand the plot to another customer |

- `name` and `phone` are required; `alternatePhone`, `email`, `address`, `notes` are optional.
- The same name (ignoring case) with the same phone is refused (`409 DUPLICATE`). A shared number alone is allowed.
- A customer may own many plots; every plot has exactly one owner, which is why unlinking names the new one.
- An archived customer keeps their plots but cannot be given more (`422 RULE_VIOLATION`). Entering the same name and
  phone on the plot form restores them.

## Responses

```json
{ "success": true, "data": {}, "meta": {} }
```

```json
{
  "success": false,
  "error": { "code": "VALIDATION_ERROR", "message": "The request is not valid",
             "details": [{ "field": "body.amount", "message": "must be more than zero" }] },
  "requestId": "..."
}
```

`meta` and `details` appear only when needed. Show `message` to the user and branch on `code`.

| Status | Codes |
|---|---|
| 400 | `VALIDATION_ERROR`, `INVALID_INPUT`, `INVALID_JSON`, `INVALID_VALUE`, `BAD_REQUEST` |
| 401 | `INVALID_CREDENTIALS`, `UNAUTHORIZED`, `TOKEN_EXPIRED` |
| 404 | `NOT_FOUND` |
| 409 | `DUPLICATE`, `REFERENCE_CONFLICT`, `RECORD_LOCKED`, `IDEMPOTENCY_KEY_REUSED`, `BUSY` |
| 413 | `PAYLOAD_TOO_LARGE` |
| 422 | `RULE_VIOLATION` (a money rule, with its reason), `MISSING_VALUE` |
| 429 | `TOO_MANY_REQUESTS`, `TOO_MANY_ATTEMPTS` |
| 500 | `INTERNAL_ERROR` |
| 503 | `DATABASE_UNAVAILABLE` |

## Conventions

| Topic | Rule |
|---|---|
| Bodies | JSON, at most 100 KB. Unknown fields are refused |
| Field names | `camelCase` |
| Ids | UUID |
| Money | Text with at most two decimals, such as `"1250.50"`. Never a number |
| Dates | `YYYY-MM-DD`, India calendar |
| Lists | `?page=1&limit=25` (limit at most 100); page information in `meta` |
| Money writes | Header `Idempotency-Key`: one per user action, reused on retry |
| Tracing | `X-Request-Id` is returned on every response |
| Versioning | Breaking changes get a new prefix (`/api/v2`) |
| Corrections | Posted records are cancelled, not deleted: no `DELETE` for money records |

## Categories and materials

All need a token. The master lists for expenses. Nothing is deleted: switch a category or material off instead, and
old bills keep their own category, material and unit. No schema change is needed. `database/seeds/expense_categories.sql`
adds the 16 starting categories (run once, by hand, in the SQL Editor); categories are shared, so every plot offers them.
Expense lines (Feature 6) store `category_id`, so plot and overall reports can filter and total by category, and the
list is read from `GET /categories`, never hard-coded in the app.

| Method and path | Purpose |
|---|---|
| `GET /categories` | Paged. `search`, `status` = `all` (default), `active`, `inactive`, `type` = `material`, `labour`, `other` |
| `POST /categories` | `{name, type}` |
| `GET /categories/:id` | One category |
| `PATCH /categories/:id` | `name`, `type`, `isActive` |
| `GET /materials` | Paged. `search` (also matches category), `status`, `categoryId` |
| `POST /materials` | `{name, categoryId, unit?}` |
| `GET /materials/units` | Units in use plus the usual ones, for suggestions |
| `GET /materials/:id` | One material |
| `PATCH /materials/:id` | `name`, `categoryId`, `unit`, `isActive` |

- **Category:** `id`, `name`, `type`, `isActive`, `isSystem`, `displayOrder`, `materialCount`, `usedCount` (bill lines using it).
- **Material:** `id`, `name`, `categoryId`, `categoryName`, `categoryActive`, `unit`, `isActive`, `usedCount`.
- **Rules:** names are unique ignoring capitals (materials within their category). A category used on bills cannot change
  type; one with materials cannot become labour. Materials cannot go under labour or inactive categories.
- **Errors:** `400 VALIDATION_ERROR`, `401 UNAUTHORIZED`, `404 NOT_FOUND`, `409 DUPLICATE`, `422 RULE_VIOLATION`.

## Expenses

All need a token. Every write also needs an `Idempotency-Key` header (any unique text, up to 100 characters): the same
key with the same body returns the first result and changes nothing twice; the same key with a different body is
`409 IDEMPOTENCY_KEY_REUSED`. A bill belongs to a plot, or to the company when `plotId` is `null` (migration 010).
Reports use the **expense date**, count **posted** bills (paid or not) and leave out drafts and cancelled bills.

| Method and path | Purpose |
|---|---|
| `GET /expenses` | Paged. `status` = `posted` (default), `draft`, `reversed`, `all`; `plotId` (an id, or `general` for company bills), `categoryId`, `materialId`, `partyId`, `paymentTerms`, `from`, `to`, `search` |
| `GET /expenses/summary` | Totals (all, today, this month, `from`..`to`), `byCategory` (all categories, zeros included), `byMaterial`, and `byPlot` (only when no `plotId` is given). Same `plotId`, `from`, `to` |
| `GET /expenses/options` | Accounts with their balance and the suppliers, for the form |
| `POST /expenses` | Create. `action` = `post` (default) or `draft` |
| `GET /expenses/:id` | Bill, items, payments, balance and payment status |
| `PATCH /expenses/:id` | Draft: any field and the items. Posted: only `description`, `invoiceNumber`, `invoiceDate`, `notes` |
| `POST /expenses/:id/post` | Post a draft. `paid_now` bills need `accountId` (and `paymentMethod` for a bank account) |
| `POST /expenses/:id/cancel` | Cancel a posted bill; a paid-now payment is reversed and the money returns to the account |
| `DELETE /expenses/:id` | Delete a **draft** only |

Create example:

```json
{
  "plotId": null,
  "expenseDate": "2026-12-18",
  "description": "Cement for slab",
  "paymentTerms": "paid_now",
  "accountId": "<account id>",
  "items": [{ "categoryId": "<Cement id>", "quantity": "2.5", "unit": "bags", "rate": "100.10" }],
  "action": "post"
}
```

- **Totals:** `lineTotal = round(quantity x rate, 2)`; `total` = sum of the line totals (2.5 x 100.10 = 250.25).
- **Paid now:** posted, then paid in full from `accountId` on the bill date. **Pay later:** a supplier is required and the
  bill stays unpaid (`paymentStatus` = `unpaid`, `balance` = total) until Feature 7 records supplier payments.
- **Labour:** attendance days already count under their category in the summaries; a bill never repeats them, so wages
  are not counted twice. A labour day with attendance must belong to a plot.
- **Category amount on a list:** with `categoryId`, each row's `amount` is that category's share of the bill.
- **Quantities** are never added across units: the material summary lists one quantity per unit.
- **Errors:** `400 VALIDATION_ERROR` (including a missing `Idempotency-Key`), `401 UNAUTHORIZED`, `404 NOT_FOUND`,
  `409 IDEMPOTENCY_KEY_REUSED`, `422 RULE_VIOLATION` (for example "Insufficient balance in account ...", a future date,
  a supplier that is not a supplier, a posted bill that is edited beyond its text, a pay-later bill with payments cancelled).


## Suppliers and payments

Suppliers and contractors are `parties` with a supplier or contractor role. Workers and customers never appear here.
Outstanding = posted bills minus the allocations of posted payments, so it counts pay-later bills and a paid-now bill's
own payment, and ignores drafts and cancelled bills or payments. Money is text with two decimals. Every write needs an
`Idempotency-Key` header: the same key and body returns the first result, the same key with a different body is
`409 IDEMPOTENCY_KEY_REUSED`.

| Method and path | Purpose |
|---|---|
| `GET /suppliers?page&limit&search&status=active|inactive|all&owing=true&sort=name|outstanding` | List with `meta.due` (total owed) and `meta.owing` (suppliers owed money) |
| `POST /suppliers` | Add: `name`, optional `phone`, `alternatePhone`, `email`, `address`, `notes`, `role` (`supplier` or `contractor`) |
| `GET /suppliers/:id` | Details with `billed`, `paid`, `outstanding`, `billCount` |
| `PATCH /suppliers/:id` | Edit, including `isActive`. Suppliers are switched off, never deleted |
| `GET /suppliers/:id/bills?state=open|paid|all&from&to&page&limit` | Bills with `paid`, `balance`, `paymentStatus` (`unpaid`, `part_paid`, `paid`); `meta.outstanding` |
| `GET /suppliers/:id/payments?status=posted|reversed|all&from&to&page` | Payment history of one supplier |
| `GET /payments?supplierId&accountId&status&from&to&search&page` | All payments; the total excludes cancelled ones |
| `GET /payments/:id` | One payment with the bills it paid (`allocations`) and its account transaction number |
| `POST /payments` | Record a supplier payment |
| `POST /payments/:id/cancel` | Cancel the whole payment |

Record a payment:

```json
{
  "supplierId": "6f0c...",
  "accountId": "a41b...",
  "amount": "5000.00",
  "paymentDate": "2026-12-18",
  "paymentMethod": "bank",
  "referenceNumber": "UTR123",
  "allocations": [
    { "expenseId": "b1...", "amount": "4000.00" },
    { "expenseId": "b2...", "amount": "1000.00" }
  ]
}
```

- **Allocations** are optional. Leave them out and the oldest posted bills are paid first. When given, they must be this
  supplier's posted, unpaid bills, each no more than its balance, and add up to exactly `amount`.
- **No advances:** `amount` cannot exceed what the supplier is owed (`422`, "advances are not supported").
- **Account:** it must be active, hold enough money (`422 Insufficient balance`), and fit the method (`bank` or
  `cheque` only from a bank account). The date cannot be in the future or before a bill it pays.
- **Concurrency:** payments to one supplier are serialised, so two requests cannot pay the same bill twice.
- **Cancel:** reverses every allocation and the ledger entries and puts the money back; the bills become unpaid again.
  A payment that settled a paid-now bill cannot be cancelled on its own: cancel that bill instead. A cancelled payment
  stays listed and cannot be cancelled again.
- **Errors:** `400 VALIDATION_ERROR`, `401 UNAUTHORIZED`, `404 NOT_FOUND`, `409 DUPLICATE` (same name or phone),
  `409 IDEMPOTENCY_KEY_REUSED`, `422 RULE_VIOLATION`.

## Labour and attendance

A worker is a `parties` row with the `worker` role plus a `labour_workers` row, and belongs to **one plot**. One
attendance day is one posted `expenses` row (no supplier, with a plot and an expense date) plus a `labour_entries`
row and one `labour_entry_workers` line per worker. That expense *is* the labour cost: attendance wages are never
added again as another expense, so plot spending, the dashboard and `GET /expenses/summary` count them once.
Money is text with two decimals; every money write needs an `Idempotency-Key` header (same key and body returns the
first result, same key with another body is `409 IDEMPOTENCY_KEY_REUSED`). Nothing is deleted except an unposted
draft day.

| Method and path | Purpose |
|---|---|
| `GET /labour/summary?plotId&from&to` | Workers (`total`, `active`), `today` (full, half, absent, `notMarked`), `thisMonth`, `all`, `range`, and `byPlot` (all plots) or `byWorker` (one plot). Each block has `full`, `half`, `absent`, `days`, `wages`, `paid`, `unpaid` |
| `GET /labour/wages?by=day|month&plotId&workerId&from&to&page` | Wages per day or month, with the running `cumulative` |
| `GET /labour/workers?search&status=active|inactive|all&plotId&attendance=any|none&wages=any|owed&sort=name|unpaid&page&limit` | Workers with `wages`, `paid`, `unpaid`, `days`; `meta.unpaid` |
| `POST /labour/workers` | Add: `name`, `plotId`, `dailyWage` (`0` = typed each day), optional `phone`, `address`, `skill`, `joiningDate`, `notes` |
| `GET /labour/workers/:id`, `PATCH /labour/workers/:id` | Details; edit, including `isActive` and `plotId` |
| `GET /labour/workers/:id/attendance?state=all|unpaid&status&from&to&page` | One worker's attendance history with `totals` |
| `GET /labour/workers/:id/owed` | Posted days with wages still unpaid, oldest first, and the total `owed` |
| `GET /labour/days?plotId&workerId&status&state&from&to&page` | Attendance days with counts and wages; `meta.wages`, `meta.paid` (posted days only) |
| `POST /labour/days` | Mark a day (see below) |
| `GET /labour/days/:id`, `PUT /labour/days/:id` | Details with workers and payments; replace a **draft** |
| `POST /labour/days/:id/post` | Post a draft; paid-now days need `accountId` (and `paymentMethod` for bank accounts) |
| `POST /labour/days/:id/cancel` | Cancel a posted day |
| `DELETE /labour/days/:id` | Discard a draft |
| `GET /labour/payments?workerId&plotId&status&from&to&page`, `GET /labour/payments/:id` | Wage payments with the days they paid |
| `POST /labour/payments` | Pay a worker's wages, or a whole day |
| `POST /labour/payments/:id/cancel` | Cancel a wage payment |

Mark a day:

```json
{
  "plotId": "6f0c...",
  "date": "2026-12-18",
  "paymentTerms": "pay_later",
  "action": "post",
  "lines": [
    { "workerId": "w1...", "status": "full_day" },
    { "workerId": "w2...", "status": "half_day" },
    { "workerId": "w3...", "status": "full_day", "wage": "650" },
    { "workerId": "w4...", "status": "absent" }
  ]
}
```

Pay wages (a worker, oldest days first or as allocated) or a whole day:

```json
{ "workerId": "w1...", "accountId": "a41b...", "amount": "1000.00",
  "allocations": [ { "expenseId": "d1...", "amount": "800.00" }, { "expenseId": "d2...", "amount": "200.00" } ] }
{ "dayId": "d1...", "accountId": "a41b..." }
```

**Wage calculation.** The server works every wage out; the app never adds anything up.
- *Present* (`full_day`): the worker's usual daily wage, or the `wage` typed for that day. A worker with no usual
  wage (`dailyWage` `0`) needs the wage typed.
- *Half day*: half the usual wage, rounded half up to the paisa (usual ₹701 gives ₹350.50; ₹705.50 gives ₹352.75),
  or the typed `wage`. *Absent*: always `0.00`; a typed wage is refused.
- The wage actually used is stored on the line (`wage`) with the usual wage then (`rate`), so a later change to a
  worker's usual wage never changes an old day. The day's total is the sum of its lines.
- *Unpaid* for a worker = their posted wages minus their posted payments. A paid-now day is paid whole when posted.
- Example: Murugan (usual ₹800) present, Selvi (usual ₹700) half day, Kumar absent = ₹800 + ₹350 + ₹0 = ₹1,150.
  Paying Murugan ₹1,000 while he is owed ₹800 on 15 Dec and ₹800 on 18 Dec pays ₹800 and ₹200; ₹600 is still owed.

**Rules**
- One attendance per worker per date (`422`, "already marked"); attendance must be on the worker's own plot, the
  worker must be active, and the date cannot be in the future.
- A **posted** day is final: its attendance and wages cannot be edited or deleted. Correct it by cancelling the day
  and marking it again. A pay-later day with active wage payments must have those payments cancelled first; cancelling
  a paid-now day also reverses its payment and puts the money back.
- A worker cannot change plot once they have attendance (`422`): add them again on the other plot.
- **Payments:** the amount cannot exceed what is owed (`422`, "advances are not supported"), allocations must be this
  worker's posted unpaid days and add up exactly, the account must be active, hold enough money
  (`422 Insufficient balance`) and fit the method, and the date cannot be in the future or before a day it pays.
  Payments to one worker are serialised, so two requests cannot pay the same wage twice. A payment that settled a
  paid-now day is undone by cancelling that day.
- **Errors:** `400 VALIDATION_ERROR`, `401 UNAUTHORIZED`, `404 NOT_FOUND`, `409 DUPLICATE` (same name or phone on the
  plot), `409 IDEMPOTENCY_KEY_REUSED`, `422 RULE_VIOLATION`.

## Construction diary

Plain-text notes per plot and day, stored in `daily_notes` (no migration needed). No money, no files. Always for a plot;
an entry can be edited or deleted at any time. The plot of an entry cannot change.

| Method and path | Purpose |
|---|---|
| `GET /diary?plotId&from&to&search&page&limit` | Entries newest day first; `meta.total` |
| `POST /diary` | `plotId`, `date`, and at least one of `title`, `workCompleted`, `issues`, `nextDayPlan`, `notes` |
| `GET /diary/:id` | One entry with `plotName`, `plotStatus`, `createdAt`, `updatedAt` |
| `PATCH /diary/:id` | Any of `date` and the text fields; `null` or `""` clears a field; the entry must still say something |
| `DELETE /diary/:id` | Removes the entry for good |

Rules: the date cannot be in the future (India time); a cancelled plot takes no new entries (`422`) but its old entries can
be read and corrected; unknown plot `404`; unknown fields `400`; text is trimmed, empty text is stored as nothing.

## Schedules and reminders

The admin's own tasks, site visits, inspections and construction activities (table `schedules`, migration 011), plus the
supplier payment reminders that already exist in `scheduled_payments`, read together as one list. A schedule never pays,
posts or changes any financial record, and a supplier reminder is settled only by the existing rule that marks it paid
when the supplier's bills are paid. Nothing is deleted: a schedule is cancelled. `construction_schedules` (the construction
stages of a project) is not used here.

Dates and times are the wall clock in India (Asia/Kolkata): `dueDate` is `YYYY-MM-DD` and `dueTime` is `HH:MM`, or `null` for
an all-day schedule. "Today" and "overdue" are decided on the India clock. A repeating schedule is **one** row: completing it
moves `dueDate` to the next date (and records `lastCompletedOn`), so no copy is made.

| Method and path | Purpose |
|---|---|
| `GET /schedules?view&kind&plotId&priority&from&to&search&page&limit` | `view` is `upcoming`, `overdue`, `completed`, `cancelled` or `all`; `plotId` may be `general`; `kind` may be `supplier_due`; `meta.total` |
| `GET /schedules/summary` | `overdue`, `dueToday`, `thisWeek`, `upcoming`, `completed`, `highPriority`, `asOf`, `time` |
| `GET /schedules/occurrences?from&to&plotId` | Every date in the range (at most 93 days) with something on it, repeats expanded, for the calendar and phone reminders |
| `POST /schedules` | `title`, `dueDate` (not in the past); optional `kind`, `plotId`, `description`, `dueTime`, `priority`, `recurrence`, `recurrenceUntil`, `remindBeforeMinutes` |
| `GET /schedules/:id` | A schedule or a supplier reminder |
| `PATCH /schedules/:id` | Edit a pending schedule (or a reminder's `amount`, `dueDate`, `description`) |
| `POST /schedules/:id/reschedule` | `{dueDate, dueTime?}` |
| `POST /schedules/:id/complete` | Done; a repeat moves to its next date; a supplier reminder is refused (it is settled automatically) |
| `POST /schedules/:id/cancel` | Cancels a schedule, a whole repeat, or a supplier reminder |
| `POST /schedules/supplier-reminders` | `{supplierId, amount, dueDate, description?}`; reminds only, never pays |

Item fields: `source` (`schedule` or `supplier`), `kind` (`construction_activity`, `site_visit`, `inspection`, `task`,
`supplier_due`), `status` (`pending`, `completed`, `cancelled`), `state` (`overdue`, `today`, `upcoming`, `completed`,
`cancelled`), `priority` (`low`, `normal`, `high`), `recurrence` (`none`, `daily`, `weekly`, `monthly`), `plotId`/`plotName`
(`null` = general), `amount`, `supplierId`, `supplierName`, `auto` (settled by the database).

**Repeats.** A monthly schedule keeps its day of the month, or the last day of a shorter month (31 Jan, 28 Feb, 31 Mar). Done
early, the next date follows its own date; done late, it follows today, on the same weekday or day of the month. When the
next date would pass `recurrenceUntil`, completing it completes the schedule.

**Rules.** The same title, plot, kind, date and time cannot be pending twice (`409`); the same supplier, amount and date
cannot have two open reminders (`409`). A cancelled plot takes no new schedules (`422`). Completed and cancelled schedules
cannot be changed (`422`). Dates in the past are refused on create and reschedule (`400`), but an overdue schedule can be
edited without moving its date.

## Reports

Reports only read. Each screen takes its figures from the endpoint that already owns the calculation, so no rule is
written twice; the four endpoints below are the only ones added for reports. All follow `docs/financial_logic.md`
(4.1 accounts, 4.2 suppliers, 4.3 wages, 4.4 spending, 6.2 reports): expenses are counted on the **expense date**, paid or
unpaid, posted only, so cancelled bills are left out.

| Report | Source |
|---|---|
| Overview | `GET /dashboard?period` and `GET /reports/reconciliation` |
| Plot-wise, category-wise, material-wise, company expenses | `GET /expenses/summary?plotId&from&to` (`plotId=general` is the company) |
| Daily and monthly expenses | `GET /reports/expenses/series?by=day|month&plotId&from&to` |
| Labour and attendance | `GET /labour/summary` and `GET /labour/wages` |
| Suppliers | `GET /suppliers?owing=true` |
| Accounts | `GET /reports/accounts?from&to` and `GET /reports/accounts/:id/statement` |
| Progress | `GET /plots` and the dashboard progress figures |
| Schedules | `GET /schedules/summary` |

New endpoints:
- `GET /reports/expenses/series`: `{scope, total, count, items:[{period, amount, count}]}`. `period` is `YYYY-MM-DD` or
  `YYYY-MM`; `plotId` may be a plot, `general` or left out. A daily range is at most 366 days.
- `GET /reports/reconciliation?from&to`: overall expenses against the same expenses split into plots plus the company,
  labour days against the wages written on their workers, supplier bills less allocated payments, posted wages less
  payments, and the account balances against opening balances plus every ledger entry. Each `difference` is `0.00` and
  `reconciled` is `true` when everything agrees.
- `GET /reports/accounts?from&to`: for each account `opening`, `moneyIn`, `moneyOut` (both include transfers, shown
  again as `transferIn` and `transferOut`), `adjustments`, `closing`, `balanceAtEnd` and `balance`; `totals` leave out
  transfers. Dates default to this month up to today.
- `GET /reports/accounts/:id/statement?from&to&page&limit`: the entries with the balance after each, money in before
  money out on a day; `reversal: true` marks the cancelling entry of a cancelled transaction.

**Calculation examples.** Plot A has a paid-now bill of 4,000 today and a pay-later labour day of 600 two days ago; plot B an
unpaid bill of 1,500; the company a bill of 250; and one bill of 800 that was cancelled.
- Overall expenses = 4,000 + 600 + 1,500 + 250 = 6,350. The cancelled 800 is not counted, the unpaid 1,500 is, and the 600
  wage day is counted once, as a labour day. Plots (6,100) + company (250) = 6,350.
- Supplier owes 1,500 − 1,000 paid = 500. Unpaid wages = 600 − 0 = 600.
- Cash starts at 10,000 and a month later has an adjustment of +200, 4,000 paid for the bill, 1,000 paid to the supplier and
  1,000 transferred to the bank. Money out = 6,000 (of which 1,000 is the transfer); closing = 10,000 + 200 − 6,000 = 4,200.
  Across all accounts the transfer is neither money in nor money out. Money that came in and was cancelled in the same
  period is left out of both.

## Accounts

Cash, bank and UPI accounts and the money moved between them (tables `financial_accounts`, `account_transactions`,
`account_ledger_entries`; no migration was needed). The PostgreSQL ledger is the only source of a balance. The database
refuses any balance below zero on any day, any date before the account opened or after today, and any change to a posted
record; a mistake is cancelled (reversed), never edited or deleted. Every money write needs an `Idempotency-Key` header: a
repeat returns the first result, and the same key with other content is `409`.

| Method and path | Purpose |
|---|---|
| `GET /accounts?status=active|inactive|all&search` | Accounts with `balance`, `openingBalance`, `openingDate`, `isActive`, `hasEntries`; `meta.balance` is every account's total, `meta.activeBalance` the active ones |
| `POST /accounts` | `name`, `type` (`cash`, `bank`, `upi`), optional `institutionName`, `accountReference`, `notes`, `openingBalance` (default 0), `openingDate` (default today). The name must be new (`409`) |
| `GET /accounts/:id`, `PATCH /accounts/:id` | Details; edit, switch off or on (`isActive`). The opening balance, date and type change only while the account has no entries |
| `POST /accounts/money-in` | `{accountId, amount, source, date?, notes?}`. Money the business puts in or gets from its own sources. Not a customer payment, not an expense |
| `POST /accounts/transfers` | `{fromAccountId, toAccountId, amount, date?, notes?}`. One debit and one credit together; not income, not an expense |
| `POST /accounts/adjustments` | `{accountId, direction: increase|decrease, amount, reason, date?}`. Needs a reason and is written to the audit log |
| `POST /accounts/transactions/:id/cancel` | Cancels money in, a transfer or an adjustment. Refused when the money has since been used. Payments are cancelled with their bill or payment |
| `GET /accounts/transactions?accountId&kind&status&page` | Money in, transfers and adjustments, newest first |
| `GET /reports/accounts/:id/statement` | Every entry with the balance after it, with `transactionId` and `status` |

**How other modules use accounts.** A paid-now bill needs an active account and takes exactly its total from it, once; a
pay-later bill needs no account and moves no money. A supplier payment or a wage payment takes only the amount paid, from the
account chosen at that moment. The app posts attendance as wages owed (`pay_later`) and never asks for an account; paying
the workers is a separate step ("Pay wages"). The API still accepts a labour day paid at posting, which is why `paid_now`
exists in `POST /labour/days`, but the app does not offer it.
