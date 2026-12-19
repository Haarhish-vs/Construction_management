// What the accounts endpoints send. Money stays as the server's text; the ledger in PostgreSQL is the only source of a balance.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();

const accountTypeLabels = {'cash': 'Cash', 'bank': 'Bank', 'upi': 'UPI'};

class FinanceAccount {
  FinanceAccount.fromJson(Object? json) : this._(_map(json));

  FinanceAccount._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      type = map['type'] as String,
      institutionName = map['institutionName'] as String?,
      accountReference = map['accountReference'] as String?,
      notes = map['notes'] as String?,
      isActive = map['isActive'] as bool,
      openingBalance = map['openingBalance'] as String,
      openingDate = map['openingDate'] as String,
      balance = map['balance'] as String,
      hasEntries = map['hasEntries'] as bool;

  final String id, name, type, openingBalance, openingDate, balance;
  final String? institutionName, accountReference, notes;
  final bool isActive, hasEntries;

  String get typeLabel => accountTypeLabels[type] ?? type;
}

class AccountList {
  const AccountList(this.items, this.balance, this.activeBalance);

  factory AccountList.fromJson(Object? json) {
    final map = _map(json);
    return AccountList(
      [for (final e in map['items'] as List) FinanceAccount.fromJson(e)],
      map['balance'] as String,
      map['activeBalance'] as String,
    );
  }

  final List<FinanceAccount> items;

  /// Every account, active or not, from the ledger; and the active ones alone.
  final String balance, activeBalance;
}
