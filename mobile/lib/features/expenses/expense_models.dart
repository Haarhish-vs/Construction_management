// What the expense endpoints send. Amounts stay text, so nothing is rounded on the way to the screen.
import 'package:intl/intl.dart';

Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();
List<T> _list<T>(Object? json, T Function(Object? item) read) => [for (final item in json! as List) read(item)];

const expenseStatuses = {'posted': 'Posted', 'draft': 'Draft', 'reversed': 'Cancelled', 'all': 'All'};
const paymentTermLabels = {'paid_now': 'Paid now', 'pay_later': 'Pay later'};
const generalPlot = 'general';

/// A filter set for the expense list. A null plot is every plot; [generalPlot] is company expenses without a plot.
typedef ExpenseQuery = ({
  String search,
  String status,
  String? plotId,
  String? categoryId,
  String? materialId,
  String? from,
  String? to,
});

const allExpenses = (
  search: '',
  status: 'posted',
  plotId: null,
  categoryId: null,
  materialId: null,
  from: null,
  to: null,
);

/// Which expenses the summary covers: a plot, or the whole business, within an optional date range.
typedef SummaryScope = ({String? plotId, String? from, String? to});

const wholeBusiness = (plotId: null, from: null, to: null);

class ExpenseRow {
  ExpenseRow.fromJson(Object? json) : this._(_map(json));

  ExpenseRow._(Map<String, dynamic> map)
    : id = map['id'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      plotId = map['plotId'] as String?,
      plotName = map['plotName'] as String?,
      partyName = map['partyName'] as String?,
      description = (map['description'] as String?) ?? '',
      status = map['status'] as String,
      paymentTerms = map['paymentTerms'] as String,
      total = map['total'] as String,
      amount = map['amount'] as String,
      paid = map['paid'] as String;

  final String id, number, date, description, status, paymentTerms, total, amount, paid;
  final String? plotId, plotName, partyName;

  /// A company expense belongs to no plot.
  String get where => plotName ?? 'Company';
}

class ExpenseList {
  const ExpenseList(this.items, this.total, this.amount);

  /// [json] is `{items, total, amount}` as saved by the API client.
  factory ExpenseList.fromJson(Object? json) {
    final map = _map(json);
    return ExpenseList(_list(map['items'], ExpenseRow.fromJson), map['total'] as int, map['amount'] as String);
  }

  final List<ExpenseRow> items;
  final int total;

  /// The sum of the posted expenses matching the filter. With a category filter, that category's own amount.
  final String amount;
}

class ExpenseLine {
  ExpenseLine.fromJson(Object? json) : this._(_map(json));

  ExpenseLine._(Map<String, dynamic> map)
    : id = map['id'] as String,
      categoryId = map['categoryId'] as String,
      categoryName = map['categoryName'] as String,
      materialId = map['materialId'] as String?,
      materialName = map['materialName'] as String?,
      description = map['description'] as String,
      quantity = map['quantity'] as String,
      unit = map['unit'] as String?,
      rate = map['rate'] as String,
      lineTotal = map['lineTotal'] as String;

  final String id, categoryId, categoryName, description, quantity, rate, lineTotal;
  final String? materialId, materialName, unit;
}

class ExpensePayment {
  ExpensePayment.fromJson(Object? json) : this._(_map(json));

  ExpensePayment._(Map<String, dynamic> map)
    : number = map['number'] as String,
      date = map['date'] as String,
      status = map['status'] as String,
      method = map['method'] as String,
      accountName = map['accountName'] as String,
      amount = map['amount'] as String;

  final String number, date, status, method, accountName, amount;
}

class ExpenseDetail {
  ExpenseDetail.fromJson(Object? json) : this._(_map(json));

  ExpenseDetail._(Map<String, dynamic> map)
    : row = ExpenseRow.fromJson(map),
      partyId = map['partyId'] as String?,
      invoiceNumber = map['invoiceNumber'] as String?,
      invoiceDate = map['invoiceDate'] as String?,
      notes = map['notes'] as String?,
      balance = map['balance'] as String,
      paymentStatus = map['paymentStatus'] as String?,
      isLabour = map['isLabour'] as bool,
      items = _list(map['items'], ExpenseLine.fromJson),
      payments = _list(map['payments'], ExpensePayment.fromJson);

  final ExpenseRow row;
  final String? partyId, invoiceNumber, invoiceDate, notes, paymentStatus;
  final String balance;
  final bool isLabour;
  final List<ExpenseLine> items;
  final List<ExpensePayment> payments;
}

class Account {
  Account.fromJson(Object? json) : this._(_map(json));

  Account._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      type = map['type'] as String,
      balance = map['balance'] as String;

  final String id, name, type, balance;
}

class Supplier {
  Supplier.fromJson(Object? json) : this._(_map(json));

  Supplier._(Map<String, dynamic> map) : id = map['id'] as String, name = map['name'] as String;

  final String id, name;
}

/// The accounts to pay from and the suppliers to name. Plots and categories come from their own lists.
class ExpenseOptions {
  ExpenseOptions.fromJson(Object? json) : this._(_map(json));

  ExpenseOptions._(Map<String, dynamic> map)
    : accounts = _list(map['accounts'], Account.fromJson),
      suppliers = _list(map['suppliers'], Supplier.fromJson);

  final List<Account> accounts;
  final List<Supplier> suppliers;
}

class CategoryTotal {
  CategoryTotal.fromJson(Object? json) : this._(_map(json));

  CategoryTotal._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      type = map['type'] as String,
      amount = map['amount'] as String,
      count = map['count'] as int;

  final String id, name, type, amount;
  final int count;
}

class MaterialTotal {
  MaterialTotal.fromJson(Object? json) : this._(_map(json));

  MaterialTotal._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      categoryName = map['categoryName'] as String,
      amount = map['amount'] as String,
      quantities = _list(
        map['quantities'],
        (q) => (unit: _map(q)['unit'] as String?, quantity: _map(q)['quantity'] as String),
      );

  final String id, name, categoryName, amount;

  /// One quantity per unit: bags and kg are never added.
  final List<({String? unit, String quantity})> quantities;

  String get quantityText =>
      [for (final q in quantities) '${trimQuantity(q.quantity)} ${q.unit ?? ''}'.trim()].join(' + ');
}

class PlotTotal {
  PlotTotal.fromJson(Object? json) : this._(_map(json));

  PlotTotal._(Map<String, dynamic> map)
    : plotId = map['plotId'] as String?,
      name = map['name'] as String,
      amount = map['amount'] as String,
      count = map['count'] as int;

  final String? plotId;
  final String name, amount;
  final int count;
}

class ExpenseSummary {
  ExpenseSummary.fromJson(Object? json) : this._(_map(json));

  ExpenseSummary._(Map<String, dynamic> map)
    : asOf = map['asOf'] as String,
      all = _map(map['totals'])['all'] as String,
      today = _map(map['totals'])['today'] as String,
      thisMonth = _map(map['totals'])['thisMonth'] as String,
      range = _map(map['totals'])['range'] as String,
      count = _map(map['totals'])['count'] as int,
      byCategory = _list(map['byCategory'], CategoryTotal.fromJson),
      byMaterial = _list(map['byMaterial'], MaterialTotal.fromJson),
      byPlot = map['byPlot'] == null ? null : _list(map['byPlot'], PlotTotal.fromJson);

  /// The date the figures were worked out for ("today"), in India.
  final String asOf;

  /// Cumulative, today, this month and the chosen date range. All by expense date, posted only.
  final String all, today, thisMonth, range;
  final int count;
  final List<CategoryTotal> byCategory;
  final List<MaterialTotal> byMaterial;

  /// Only when no single plot was asked for. The company's own expenses are one of the rows.
  final List<PlotTotal>? byPlot;
}

/// "10.000" is "10"; "2.500" is "2.5". The server keeps three decimals.
String trimQuantity(String quantity) =>
    quantity.contains('.') ? quantity.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : quantity;

/// `quantity x rate`, rounded half up to the paisa, for the line total shown while typing. Display only: the server
/// works out the real figure. Returns null when either is not a valid number.
String? lineTotalPreview(String quantity, String rate) {
  final q = RegExp(r'^(\d{1,9})(?:\.(\d{1,3}))?$').firstMatch(quantity.trim());
  final r = RegExp(r'^(\d{1,12})(?:\.(\d{1,2}))?$').firstMatch(rate.trim().replaceAll(',', ''));
  if (q == null || r == null) return null;
  final milli = BigInt.parse(q[1]! + (q[2] ?? '').padRight(3, '0'));
  final paise = BigInt.parse(r[1]! + (r[2] ?? '').padRight(2, '0'));
  final product = milli * paise;
  final rounded = (product + BigInt.from(500)) ~/ BigInt.from(1000);
  return paiseText(rounded);
}

String paiseText(BigInt paise) {
  final text = paise.abs().toString().padLeft(3, '0');
  return '${paise.isNegative ? '-' : ''}${text.substring(0, text.length - 2)}.${text.substring(text.length - 2)}';
}

BigInt paiseOf(String amount) {
  final parts = amount.split('.');
  return BigInt.parse(parts.first) * BigInt.from(100) +
      BigInt.parse((parts.length > 1 ? parts[1] : '').padRight(2, '0').substring(0, 2));
}

String isoDate(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
