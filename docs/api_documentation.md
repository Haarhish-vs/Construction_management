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
