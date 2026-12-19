# RD Construction Management (Android)

Flutter 3.44 / Dart 3.12. Android only. The app talks to the Node backend and to nothing else: no Supabase keys and no
database access. One administrator; no customer or employee login.

## Status

Features 1 to 12 are built: sign-in, dashboard, plots and projects, customers (Parties), categories and materials (account
menu), expenses, suppliers and payments (Parties), labour and attendance (Parties, Workers), the construction diary and
schedules and reminders (account menu), and the Reports tab. Details of each are in the sections below.

Plots: list, search and filters, details, add and edit, and each plot's construction project and stages. Screens read
saved copies when offline; every change needs the server.

## Dashboard

- Home shows the server's figures with a date filter; "View all" opens the paged lists.
- Each successful reply is saved on the phone as sent. Offline, the saved copy is shown with the time it was fetched;
  a period never fetched says it cannot be loaded.
- Nothing is added up or recalculated on the phone.

## Run

Start the backend first (`npm run dev` in `backend/`), then from `mobile/`:

```powershell
flutter pub get
```

Generate the database code. `*.g.dart` files are not committed, so do this after cloning and after any table change:

```powershell
dart run build_runner build
```

| Target | Command |
|---|---|
| Android emulator | `flutter run` |
| Phone over USB | `adb reverse tcp:5000 tcp:5000`, then `flutter run --dart-define=API_BASE_URL=http://127.0.0.1:5000/api/v1` |
| Phone on the same Wi-Fi | Copy `.env.example` to `device.env`, set the computer's IP, then `flutter run --dart-define-from-file=device.env` |
| Production build | Copy `.env.example` to `production.env`, then `flutter build apk --release --dart-define-from-file=production.env` |

Over Wi-Fi, Windows Firewall must allow incoming connections on port 5000 on a private network.

## Sign-in and session

- Every screen except splash and sign-in needs a session; the router enforces it for any address.
- The token is kept in secure storage and restored at start. It is checked with `GET /auth/me`.
- If the server cannot be reached, an unexpired session opens in view-only mode and is checked when it returns.
- An expired or refused token returns to the sign-in screen.
- Sign out removes the token and the saved data on the phone, and ends the token on the server when it is reachable.
  Offline, the server copy simply expires.
- Signing in needs a connection.

## Configuration

| Name | Default | Rule |
|---|---|---|
| `APP_ENV` | `development` | `development` or `production` |
| `API_BASE_URL` | Debug: `http://10.0.2.2:5000/api/v1`. Production and release: `https://construction-management-ueo3.onrender.com/api/v1` | Ends with `/api/v1`. Production and every release build need `https`, so `http`, `localhost` and `10.0.2.2` are refused there |

A build with unusable settings shows a message instead of the app. These values are inside the APK and are public.
`*.env` files are not committed.

## Release signing

A release build is always signed with the release key and never with the debug key: without the signing details it stops
with an error. Create the key once, keep it safe, and back up **both** the keystore and `key.properties` somewhere private
outside the repository. If the key is lost, an installed app can no longer be updated, only replaced.

```powershell
keytool -genkeypair -storetype PKCS12 -keystore android/upload-keystore.jks -alias rdhomes -keyalg RSA -keysize 4096 -validity 10950
```

Then create `android/key.properties`:

```
storeFile=upload-keystore.jks
storePassword=<the password you chose>
keyAlias=rdhomes
keyPassword=<the same password>
```

Both files are ignored by Git. Build with `flutter build apk --release --dart-define-from-file=production.env`; the
output is `build/app/outputs/flutter-apk/app-release.apk`. Check the signature with
`apksigner verify --print-certs app-release.apk` (it must not say "Android Debug").

## Architecture

```
lib/
  main.dart            reads configuration, starts Riverpod
  app/                 App widget, router, app-wide providers
  core/config/         AppConfig
  core/network/        Dio setup, ApiClient, auth interceptor
  core/errors/         ApiException
  core/storage/        secure token storage
  core/theme/          colours, fonts, component styles
  core/widgets/        AppButton, AppTextField, AppCard, AppLoader, ErrorView
  data/remote/api/     one class per group of endpoints, and ApiListSource
  data/local/          Drift tables, database, CacheStore and the list of datasets
  data/repositories/   CachedRepository
  features/            splash, auth, shell, home; one folder per module
```

- Flow: screen → Riverpod provider → `…Api` class → `ApiClient` → backend. Screens never use Dio directly.
- Errors: everything from the API becomes an `ApiException` with a message safe to show. `ErrorView` displays it.
- Providers are not retried automatically (reads refresh again when the connection returns), and `ApiClient` never repeats a request. A money write passes an
  `idempotencyKey`, one per user action (`docs/financial_logic.md` 5.5).
- Money stays text from the API to the screen; never `double`.
- Timeouts: 10 s to connect, 20 s to send and to receive.
- The session token is kept with `flutter_secure_storage`; Android backup is off. It is cleared when the server refuses it.
- Routes: `/` splash, `/login`, then `/home`, `/plots`, `/expenses`, `/parties`, `/reports` in one shell.

## Packages in use

| Package | Use |
|---|---|
| `flutter_riverpod` | State and dependencies |
| `go_router` | Navigation |
| `dio` | HTTP |
| `flutter_secure_storage` | Session token |
| `drift` (with `sqlite3`, `path_provider`) | Local database |
| `connectivity_plus` | Network changes |
| `intl` | Dates and sync times |
| `table_calendar` | Calendar view of schedules |
| `flutter_local_notifications`, `timezone` | Reminders (see Schedules and reminders). Pinned below 23: version 23 needs Android SDK 37 and Gradle plugin 9.1 |

Every package above is imported by the app. `excel`, `pdf`, `printing` and `fl_chart` were removed in the production
cleanup because nothing used them.

Fonts: Montserrat and Inter from [google/fonts](https://github.com/google/fonts), SIL Open Font License
(`assets/fonts/`). Logo: `assets/images/rd_homes_logo.jpg`.

## Offline

Saved data is for viewing. PostgreSQL, through the backend, is the only source of truth.

### Synchronization flow

```
screen → CachedRepository.load()
           1. saved copy, if there is one  → shown as "saved copy"
           2. fetch every page from the API
              ok      → replace the table in one transaction, record the time → "up to date"
              failed  → saved copy with its time (network, timeout, 429, 5xx, unreadable reply)
                        error, nothing from the phone (401, 403, 404 and other refusals)
```

Synchronization is one way (server to phone) and happens when data is asked for: opening a screen, Refresh, or the
connection coming back. There is no background sync.

### Local database

`rd_cache.sqlite` in the app's private storage. Columns mirror the server's, in camelCase in JSON. Money, dates and
timestamps are text, exactly as sent; money arriving as a number is refused. Schema version 1.

| Table | Indexed by (besides `id`) |
|---|---|
| `customers` | `full_name` |
| `plots` | `customer_id`, `status` |
| `construction_projects` | `plot_id` |
| `construction_schedules` | `plot_id`, `planned_start_date` |
| `daily_notes` | `plot_id`, `note_date` |
| `parties` | `party_name` |
| `party_role_assignments` | `party_id` |
| `labour_workers` | `plot_id`, `party_id` |
| `labour_entries` | `expense_id`, `entry_date` |
| `labour_entry_workers` | `labour_entry_id`, `worker_id` |
| `expense_categories` | |
| `materials` | `category_id` |
| `expenses` | `plot_id`, `party_id`, `expense_date` |
| `expense_items` | `expense_id`, `category_id` |
| `financial_accounts` | |
| `account_transactions` | `transaction_date`, `source_account_id`, `destination_account_id` |
| `account_ledger_entries` | `account_id`, `entry_date`, `transaction_id` |
| `payments` (supplier, wage, direct) | `party_id`, `account_id`, `payment_date` |
| `payment_allocations` | `payment_id`, `expense_id` |
| `scheduled_payments` | `party_id`, `due_date`, `status` |

Bookkeeping: `sync_states` (when each dataset was fetched or invalidated), `cached_summaries` (balances, outstanding
and totals as the server sent them; the app never works them out) and `cache_meta` (which server the data came from).

Not cached: `admin_users`, `audit_logs`, `idempotency_keys`, `schema_migrations`, `sync_devices`, `app_settings`,
`expense_attachments`. No foreign keys, because lists are fetched independently.

### Cache invalidation

| When | What happens |
|---|---|
| A successful fetch | The whole dataset is replaced, so records removed on the server disappear |
| A write changes a dataset (modules call `CacheStore.invalidate`, then refresh) | Marked "out of date" until fetched again |
| 5 minutes after a fetch | No longer called "up to date"; shown with its time |
| The connection drops | Shown as a saved copy at once |
| `API_BASE_URL` changes | Everything saved is deleted |
| The schema version changes, up or down | Tables are dropped and recreated |
| Sign-out | Everything saved is deleted |

Saved data does not expire. It stays viewable, with its time, however old it is.

### Restrictions

- Every request other than GET and HEAD is refused unless the server and database answer. It is dropped, not queued.
- A write that was sent but not answered is reported as "may have been saved". It is not repeated automatically.
- No passwords, tokens or keys go into SQLite. The session token stays in secure storage.
- The database file is not encrypted. It relies on Android's app sandbox, and backup is off.

### Adding data for a screen

```dart
final categoriesProvider = StreamProvider.autoDispose((ref) {
  ref.watch(isOnlineProvider); // fetch again when the connection returns
  final repository = CachedRepository.list(
    ref.watch(cacheStoreProvider),
    Datasets.expenseCategories,
    ApiListSource(ref.watch(apiClientProvider), '/expense-categories', ExpenseCategory.fromJson),
  );
  return repository.load();
});
```

Show it with `CachedDataView`, which adds the "up to date" or "saved copy" line. A list endpoint must accept `page` and
`limit` (up to 100) and return camelCase records.

### Troubleshooting

| Symptom | Check |
|---|---|
| Missing `app_database.g.dart` or unknown `ExpenseCategory` | Run `dart run build_runner build` |
| Banner says the server cannot be reached | Is the backend running, and does `/api/v1/health/database` answer? Over USB, was `adb reverse` run again after reconnecting? |
| Saved data disappeared | The server address or app version changed. Connect and refresh |
| "Saved data could not be read" | Clear the app's storage in Android settings, then connect and refresh |

## Checks

```powershell
flutter analyze
```

```powershell
flutter test
```

```powershell
flutter build apk --debug
```

Offline behaviour is covered by `test/data/`, `test/core/offline_test.dart` and `test/app/`.

To test sign-in against a backend with a **test** database and admin, add
`--dart-define=TEST_EMAIL=… --dart-define=TEST_PASSWORD=…` to the command below.

To test against a running backend:

```powershell
flutter test test/connectivity --dart-define=CONNECT_URL=http://127.0.0.1:5000/api/v1
```

## Expenses

`lib/features/expenses/` holds the Expenses tab, a plot's own expenses (`/plots/:id/expenses`), the add and edit form and
the detail screen. Lists, summaries and an opened bill are cached through Drift so they can be read offline with a "Saved
copy" or "Out of date" line; creating, editing, posting and cancelling need the server and are never queued.
Categories and materials come from the server, not from the app.

## Suppliers and payments

- Parties has Suppliers beside Customers. A supplier shows what is owed, its bills and its payments; "Record payment"
  proposes the oldest bills first, and the split can be changed as long as every rupee goes to a bill and no bill is
  paid beyond its balance. Payment history is under the supplier list.
- Saved copies of suppliers, bills and payments are shown offline with their time. Recording and cancelling payments,
  and adding or editing suppliers, need the server and are never queued.
- The phone adds nothing up: owed, paid and balances are the server's figures.

## Labour and attendance

- Parties has Workers beside Suppliers and Customers: a list with search, status, plot and "wages owed" filters, and a
  Labour dashboard (workers, today's attendance, wages paid and unpaid, plot-wise comparison, today / this month /
  custom dates). The Home Labour section and a plot's "Labour of this plot" open the same dashboard.
- A worker belongs to one plot (Add worker, or "Assign an existing worker" on the plot's labour page). A worker keeps
  their plot once marked on a day.
- Mark attendance: pick the plot and date, mark each worker Present, Half day or Absent, and save a draft or post.
  The usual wage is used unless a wage is typed; workers with no usual wage need it typed. Wages are worked out by the
  server. A posted day is final: cancel it and mark it again to correct it.
- Wages can be paid per worker ("Pay wages", oldest days first, split can be changed) or for a whole day. Payments can
  be cancelled, never edited. Attendance days, daily and monthly wages and payments have their own lists.
- Saved copies are shown offline with their time and an "Out of date" line when something changed. Every write needs
  the server and is never queued.

## Construction diary

Account menu, then Construction diary: entries grouped by day with Today / This month / custom dates, plot filter and text
search. A plot's page has "Diary of this plot". Add, edit and delete need the server; saved pages show offline with their time.

## Schedules and reminders

Account menu, then Schedules and reminders: Upcoming, Overdue, Completed, Cancelled and a Calendar, with search and kind,
priority and plot filters. A plot's page has "Schedules of this plot". Add, edit, reschedule, complete and cancel need the
server; saved pages show offline with their time. Supplier payment reminders can be added there too: they only remind and
never pay.

Reminders are Android local notifications (flutter_local_notifications), set in the Asia/Kolkata zone, 9:00 for all-day
schedules, optionally earlier by 15 minutes, 1 hour or 1 day. The app puts the next 60 days (at most 60 reminders) on the
phone each time the schedules are fetched or read from the saved copy, with an id made from the schedule and its date, so a
reminder is never doubled and cancelled, finished or moved ones are removed. Signing out removes them all. They are set with
`inexactAllowWhileIdle`, so they may arrive a few minutes late but need no special alarm permission. Android 13 and later
asks for the notification permission; a banner on the schedules screen asks again or opens the phone's settings. Tapping a
reminder opens its schedule, also when the tap starts the app.

## Reports

The Reports tab is a hub of eleven reports: Overview, plot-wise, daily and monthly, category-wise, material-wise,
company expenses, labour and attendance, suppliers, accounts (with each account's entries), progress, and schedules.
They share a period filter (All time, Today, This month, Custom range) and, where it applies, a plot filter, and show
figures and a detailed table with a total row. They are read only and work from the saved copy offline, with the time it was
saved. Exporting to PDF or CSV is not included: the app has no safe way to hand a file to another app, because it has no
file sharing and requests no storage permission.

## Accounts

Account menu, then Accounts (also "Manage accounts" on Home): every account with its balance from the ledger and the total;
add, edit, switch off and on; Add money, Transfer and Adjust balance; and each account's entries with the balance after each.
Money in, transfers and adjustments can be cancelled from the entries. Forms that pay from an account (bills paid now, supplier
payments, wage payments) offer only active accounts and link to Add account when there is none. Marking attendance never
needs an account. Everything here needs the server; saved copies show offline.
