// What the report endpoints send. Money stays as the server's text; nothing here is added up on the phone.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();
List<T> _list<T>(Object? json, T Function(Object?) parse) => [for (final e in json! as List) parse(e)];

class SeriesPoint {
  SeriesPoint.fromJson(Object? json) : this._(_map(json));

  SeriesPoint._(Map<String, dynamic> map)
    : period = map['period'] as String,
      amount = map['amount'] as String,
      count = map['count'] as int;

  /// `YYYY-MM-DD` for a day, `YYYY-MM` for a month.
  final String period, amount;
  final int count;
}

class ExpenseSeries {
  ExpenseSeries.fromJson(Object? json) : this._(_map(json));

  ExpenseSeries._(Map<String, dynamic> map)
    : total = map['total'] as String,
      count = map['count'] as int,
      items = _list(map['items'], SeriesPoint.fromJson);

  final String total;
  final int count;
  final List<SeriesPoint> items;
}

class Reconciliation {
  Reconciliation.fromJson(Object? json) : this._(_map(json));

  Reconciliation._(Map<String, dynamic> map)
    : overall = _map(map['expenses'])['overall'] as String,
      plots = _map(map['expenses'])['plots'] as String,
      general = _map(map['expenses'])['general'] as String,
      expenseDifference = _map(map['expenses'])['difference'] as String,
      labourDayTotals = _map(map['labour'])['dayTotals'] as String,
      labourWorkerWages = _map(map['labour'])['workerWages'] as String,
      labourDifference = _map(map['labour'])['difference'] as String,
      supplierBilled = _map(map['suppliers'])['billed'] as String,
      supplierPaid = _map(map['suppliers'])['paid'] as String,
      supplierOutstanding = _map(map['suppliers'])['outstanding'] as String,
      wagesPosted = _map(map['wages'])['wages'] as String,
      wagesPaid = _map(map['wages'])['paid'] as String,
      wagesUnpaid = _map(map['wages'])['unpaid'] as String,
      accountsTotal = _map(map['accounts'])['total'] as String,
      accountsFromLedger = _map(map['accounts'])['fromLedger'] as String,
      accountsDifference = _map(map['accounts'])['difference'] as String,
      reconciled = map['reconciled'] as bool;

  final String overall, plots, general, expenseDifference;
  final String labourDayTotals, labourWorkerWages, labourDifference;
  final String supplierBilled, supplierPaid, supplierOutstanding;
  final String wagesPosted, wagesPaid, wagesUnpaid;
  final String accountsTotal, accountsFromLedger, accountsDifference;
  final bool reconciled;
}

class AccountPeriod {
  AccountPeriod.fromJson(Object? json) : this._(_map(json));

  AccountPeriod._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      type = map['type'] as String,
      isActive = map['isActive'] as bool,
      opening = map['opening'] as String,
      moneyIn = map['moneyIn'] as String,
      moneyOut = map['moneyOut'] as String,
      transferIn = map['transferIn'] as String,
      transferOut = map['transferOut'] as String,
      adjustments = map['adjustments'] as String,
      closing = map['closing'] as String,
      balance = map['balance'] as String;

  final String id, name, type, opening, moneyIn, moneyOut, transferIn, transferOut, adjustments, closing, balance;
  final bool isActive;
}

class AccountsReport {
  AccountsReport.fromJson(Object? json) : this._(_map(json));

  AccountsReport._(Map<String, dynamic> map)
    : from = _map(map['scope'])['from'] as String,
      to = _map(map['scope'])['to'] as String,
      totals = _map(map['totals']).cast<String, String>(),
      items = _list(map['items'], AccountPeriod.fromJson);

  final String from, to;

  /// opening, moneyIn, moneyOut, adjustments, closing and balance across every account. Transfers are not in or out.
  final Map<String, String> totals;
  final List<AccountPeriod> items;
}

const entryKindLabels = {
  'money_in': 'Money in',
  'account_transfer': 'Transfer',
  'balance_adjustment': 'Balance adjustment',
  'supplier_payment': 'Supplier payment',
  'wage_payment': 'Wage payment',
  'expense_payment': 'Bill payment',
};

class StatementEntry {
  StatementEntry.fromJson(Object? json) : this._(_map(json));

  StatementEntry._(Map<String, dynamic> map)
    : date = map['date'] as String,
      isMoneyIn = map['direction'] == 'debit',
      amount = map['amount'] as String,
      number = map['number'] as String,
      kind = map['kind'] as String,
      description = map['description'] as String?,
      source = map['source'] as String?,
      reversal = map['reversal'] as bool,
      transactionId = map['transactionId'] as String,
      status = map['status'] as String,
      balance = map['balance'] as String;

  final String date, amount, number, kind, balance, transactionId, status;
  final String? description, source;
  final bool isMoneyIn, reversal;

  String get label => '${entryKindLabels[kind] ?? kind}${reversal ? ' (cancelled)' : ''}';

  /// Money in, a transfer or an adjustment that is still posted can be cancelled from here. Payments are cancelled with
  /// the bill or payment they belong to.
  bool get canCancel =>
      !reversal && status == 'posted' && const {'money_in', 'account_transfer', 'balance_adjustment'}.contains(kind);
}

class Statement {
  Statement.fromJson(Object? json, int total) : this._(_map(json), total);

  Statement._(Map<String, dynamic> map, this.total)
    : name = _map(map['account'])['name'] as String,
      type = _map(map['account'])['type'] as String,
      from = _map(map['scope'])['from'] as String,
      to = _map(map['scope'])['to'] as String,
      items = _list(map['items'], StatementEntry.fromJson);

  final String name, type, from, to;
  final List<StatementEntry> items;
  final int total;
}
