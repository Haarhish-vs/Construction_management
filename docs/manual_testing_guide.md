# Manual testing guide

Use this before sharing the app. Test on a copy of the data or with clearly named test records (prefix them "TEST"),
because bills, payments and wage days can only be cancelled, never deleted. Install the release APK on a phone with a
working internet connection; the app talks to the Render server.

## 0. Before you start
1. The server answers: open `https://construction-management-ueo3.onrender.com/api/v1/health` in a browser. The first call after
   a quiet spell can take up to a minute.
2. Uninstall any older RD Homes app first (the release build is signed with a different key), then install the APK.
3. Allow notifications when asked.

## 1. Sign-in and session
- Wrong password: a clear error, nothing stored. Right password: Home opens.
- Close and reopen the app: still signed in. Account button, Sign out: back at sign-in.
- Switch on airplane mode: the app shows "offline" and saved data; sign-in itself needs a connection.

## 2. Accounts (do this first; everything that pays needs one)
1. Account menu, Accounts. Check the existing accounts are listed once, with the right balances.
2. Add account: a cash account with an opening balance; then two bank accounts. Empty name shows "Required"; a duplicate name is refused.
3. Open an account: balance, details, entries. Edit it; switch one off (it disappears from payment forms) and on again.
4. Add money to a bank account with a source. Transfer between two accounts: both balances change, the total does not.
5. Adjust balance down with a reason, then up. A transfer or adjustment larger than the balance is refused.
6. Cancel the money you added (entries list, Cancel entry). The balance goes back. Cancelling money that was already spent is refused.
7. Home: balance equals the Accounts total; Money received counts the money in, not transfers.

## 3. Plots and projects
- Add a plot (name, owner name and phone, budget). Search, filter by status, open details, edit.
- Add its project and stages; change a stage's progress. Progress on the plot and Home follows.

## 4. Customers, categories and materials
- Parties, Customers: add, edit, link and unlink plots, archive and restore.
- Account menu, Categories and materials: the 16 standard categories exist; add a category and a material under it; switch them off and on.

## 5. Expenses (each plot, each way of paying)
1. Add expense, Paid now, from the cash account: the amount leaves that account once. Add a category, material, quantity and rate; the line total and bill total update.
2. Add expense, Pay later with a supplier and no account: no account is asked for and no money moves.
3. A paid-now bill larger than the account balance is refused with a clear message and nothing is saved.
4. A general company expense (no plot). Save a draft, edit it, post it; delete another draft.
5. Open the plot: Expenses of this plot shows the bills, today and this month, and all categories. Filters and search work.
6. Cancel a paid-now bill: the money returns to the account and the plot total drops.

## 6. Suppliers and payments
- Parties, Suppliers: add one; owed equals pay-later bills less payments.
- Record payment: choose an active account, pay part of what is owed, then the rest. More than owed is refused. Check the account balance after each.
- Cancel a payment: the bill is unpaid again and the money returns. Payment history filters by supplier and date.

## 7. Labour and attendance
1. Parties, Workers: add a worker with a plot and a daily wage (and one with no wage).
2. Mark attendance: no account and no "paid now" appear. Mark present, half day and absent; post. The wages are owed, account balances do not change, and the plot's expenses rise by the wages once.
3. Pay wages for one worker: choose an account, pay part, then the rest. Only the payment moves money. Unpaid wages fall each time.
4. Pay a whole day. Cancel a payment, then the day (a day with payments cannot be cancelled first).
5. A worker cannot be marked twice on one date; a posted day cannot be edited.
6. Labour dashboard: today's attendance, wages paid and unpaid, plot comparison.

## 8. Diary and schedules
- Diary: add, edit and delete an entry for a plot; filter by date and plot.
- Schedules: add a task, a site visit with a time two minutes ahead, an inspection, and a weekly repeat. Complete, reschedule, cancel. Add a supplier payment reminder (it only reminds).
- Close the app and wait: the reminder notification appears; tapping it opens that schedule. Calendar and the Overdue tab show the right items.

## 9. Reports (compare each with the screens above)
- Overview: totals, the plots plus company split, and "Everything reconciles."
- By date, plot, category, material, company; Labour; Suppliers; Accounts (and an account's entries); Progress; Schedules. Try Today, This month and a custom range.

## 10. Offline and recovery
- Open a few screens online, then airplane mode: they still show with "Saved copy" and a time; every Add or Save button is disabled.
- Turn the connection back on: pull Refresh, the data is current and buttons work again.

## 11. Edge cases worth trying once
- Two quick taps on a Save button: only one record is created.
- Rotate or minimise the app in the middle of a form, then return.
- A very long name; an amount with paise (for example 1250.50); a date far in the past.
- Sign out and in: reminders for the old session are gone.

## What to report
For anything wrong, note the screen, what you did, what you expected and what happened, plus the time, so the server log can be found.
