// What the dashboard endpoints send. Money stays as the server's text; nothing here is added up.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();

class Period {
  const Period(this.key, [this.from, this.to]);

  /// `all`, `today`, `month`, `year` or `custom`.
  final String key;

  /// `YYYY-MM-DD`, only for `custom`. The server works out the dates of the other periods.
  final String? from;
  final String? to;

  static const all = Period('all');

  Map<String, String> get query => {'period': key, 'from': ?from, 'to': ?to};

  /// Names the saved copy, so one period's figures are never shown for another.
  String get cacheKey => [key, ?from, ?to].join(':');

  @override
  bool operator ==(Object other) => other is Period && other.cacheKey == cacheKey;

  @override
  int get hashCode => cacheKey.hashCode;
}

class Overview {
  Overview.fromJson(Object? json) : this._(_map(json));

  Overview._(Map<String, dynamic> map)
    : today = map['today'] as String,
      expenses = _map(map['expenses']),
      money = _map(map['money']),
      plots = _map(map['plots']),
      projects = _map(map['projects']),
      progress = _map(map['progress']),
      suppliers = _map(map['suppliers']),
      wages = _map(map['wages']),
      labour = _map(map['labour']);

  /// The server's date (India) when these figures were worked out.
  final String today;
  final Map<String, dynamic> expenses, money, plots, projects, progress, suppliers, wages, labour;

  List<Map<String, dynamic>> get categories => (expenses['byCategory'] as List).map(_map).toList();
  List<Map<String, dynamic>> get balances => (money['balanceByType'] as List).map(_map).toList();
}

class Transaction {
  Transaction.fromJson(Object? json) : this._(_map(json));

  Transaction._(Map<String, dynamic> map)
    : title = map['title'] as String,
      date = map['date'] as String,
      amount = map['amount'] as String,
      plot = map['plot'] as String?,
      party = map['party'] as String?,
      account = map['account'] as String?,
      status = map['status'] as String;

  final String title, date, amount, status;
  final String? plot, party, account;
}

class Upcoming {
  Upcoming.fromJson(Object? json) : this._(_map(json));

  Upcoming._(Map<String, dynamic> map)
    : kind = map['kind'] as String,
      title = map['title'] as String,
      detail = map['detail'] as String,
      date = map['date'] as String,
      amount = map['amount'] as String?,
      status = map['status'] as String,
      overdue = map['overdue'] as bool;

  final String kind, title, detail, date, status;
  final String? amount;
  final bool overdue;
}

class DashboardPage<T> {
  const DashboardPage(this.items, this.total);

  factory DashboardPage.fromJson(Object? json, T Function(Object?) item) {
    final map = _map(json);
    return DashboardPage((map['items'] as List).map(item).toList(), map['total'] as int);
  }

  final List<T> items;
  final int total;
}
