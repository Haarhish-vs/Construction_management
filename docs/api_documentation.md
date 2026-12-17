# API

Base address: `http://<host>:5000/api/v1`. The Android emulator reaches the development machine at `10.0.2.2`.

## Endpoints

| Method and path | Purpose | Success | Failure |
|---|---|---|---|
| `GET /api/v1/health` | Server is running | `{ "status": "ok", "uptimeSeconds": 12 }` | - |
| `GET /api/v1/health/database` | Database answers | `{ "status": "ok", "latencyMs": 40 }` | 503 |
| `GET /health` | Uptime monitors; no envelope | `{ "status": "ok" }` | - |

These need no sign-in. Every endpoint added by a feature module will require it (login: Feature Module 1).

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
| 404 | `NOT_FOUND` |
| 409 | `DUPLICATE`, `REFERENCE_CONFLICT`, `RECORD_LOCKED`, `IDEMPOTENCY_KEY_REUSED`, `BUSY` |
| 413 | `PAYLOAD_TOO_LARGE` |
| 422 | `RULE_VIOLATION` (a money rule, with its reason), `MISSING_VALUE` |
| 429 | `TOO_MANY_REQUESTS` |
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
