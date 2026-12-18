// What the supplier and payment endpoints send. Amounts stay text, so nothing is rounded on the way to the screen.
// Suppliers only: nothing here is a customer payment, receipt or due.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();
List<T> _list<T>(Object? json, T Function(Object? item) read) => [
  for (final item in (json as List? ?? const [])) read(item),
];

/// What the supplier list is narrowed to. [status] is `active`, `inactive` or `all`; [owing] keeps only those owed money.
typedef SupplierQuery = ({String search, String status, bool owing});

const allSuppliers = (search: '', status: 'active', owing: false);

const supplierStatuses = {'active': 'Active', 'inactive': 'Inactive', 'all': 'All'};
const supplierRoles = {'supplier': 'Supplier', 'contractor': 'Contractor'};

/// A bill list is narrowed by whether it still owes money.
const billStates = {'all': 'All', 'open': 'Unpaid', 'paid': 'Paid'};

const paymentStatuses = {'posted': 'Posted', 'reversed': 'Cancelled', 'all': 'All'};
const paymentStatusLabels = {'posted': 'Posted', 'reversed': 'Cancelled'};
const billPaymentLabels = {'unpaid': 'Unpaid', 'part_paid': 'Part paid', 'paid': 'Paid'};
const methodLabels = {'cash': 'Cash', 'bank': 'Bank transfer', 'upi': 'UPI', 'cheque': 'Cheque', 'other': 'Other'};

/// A payment history filter set. A null [supplierId] is every supplier.
typedef PaymentQuery = ({String search, String status, String? supplierId, String? from, String? to});

const allPayments = (search: '', status: 'posted', supplierId: null, from: null, to: null);

class Supplier {
  Supplier.fromJson(Object? json) : this._(_map(json));

  Supplier._(Map<String, dynamic> map)
    : id = map['id'] as String,
      code = map['code'] as String,
      name = map['name'] as String,
      phone = map['phone'] as String?,
      alternatePhone = map['alternatePhone'] as String?,
      email = map['email'] as String?,
      address = map['address'] as String?,
      notes = map['notes'] as String?,
      isActive = map['isActive'] as bool,
      roles = [for (final role in (map['roles'] as List? ?? const [])) role as String],
      billed = map['billed'] as String,
      paid = map['paid'] as String,
      outstanding = map['outstanding'] as String,
      billCount = map['billCount'] as int;

  final String id, code, name, billed, paid, outstanding;
  final String? phone, alternatePhone, email, address, notes;
  final bool isActive;
  final List<String> roles;
  final int billCount;

  String get roleLabel => roles.map((r) => supplierRoles[r] ?? r).join(', ');
  bool get isOwed => outstanding != '0.00';
}

class SupplierList {
  const SupplierList(this.items, this.total, this.due, this.owing);

  factory SupplierList.fromJson(Object? json) {
    final map = _map(json);
    return SupplierList(
      _list(map['items'], Supplier.fromJson),
      map['total'] as int,
      map['due'] as String,
      map['owing'] as int,
    );
  }

  final List<Supplier> items;
  final int total, owing;

  /// What is owed to every supplier in this list.
  final String due;
}

class SupplierBill {
  SupplierBill.fromJson(Object? json) : this._(_map(json));

  SupplierBill._(Map<String, dynamic> map)
    : id = map['id'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      description = (map['description'] as String?) ?? '',
      invoiceNumber = map['invoiceNumber'] as String?,
      paymentTerms = map['paymentTerms'] as String,
      plotName = map['plotName'] as String?,
      total = map['total'] as String,
      paid = map['paid'] as String,
      balance = map['balance'] as String,
      paymentStatus = map['paymentStatus'] as String;

  final String id, number, date, description, paymentTerms, total, paid, balance, paymentStatus;
  final String? invoiceNumber, plotName;
}

class BillList {
  const BillList(this.items, this.total, this.outstanding);

  factory BillList.fromJson(Object? json) {
    final map = _map(json);
    return BillList(_list(map['items'], SupplierBill.fromJson), map['total'] as int, map['outstanding'] as String);
  }

  final List<SupplierBill> items;
  final int total;
  final String outstanding;
}

class PaymentRow {
  PaymentRow.fromJson(Object? json) : this._(_map(json));

  PaymentRow._(Map<String, dynamic> map)
    : id = map['id'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      status = map['status'] as String,
      method = map['method'] as String,
      amount = map['amount'] as String,
      accountName = map['accountName'] as String,
      billCount = map['billCount'] as int,
      supplierId = map['supplierId'] as String?,
      supplierName = map['supplierName'] as String?,
      referenceNumber = map['referenceNumber'] as String?;

  final String id, number, date, status, method, amount, accountName;
  final int billCount;
  final String? supplierId, supplierName, referenceNumber;
}

class PaymentList {
  const PaymentList(this.items, this.total, this.amount);

  factory PaymentList.fromJson(Object? json) {
    final map = _map(json);
    return PaymentList(_list(map['items'], PaymentRow.fromJson), map['total'] as int, map['amount'] as String);
  }

  final List<PaymentRow> items;
  final int total;

  /// The posted payments in this list. Cancelled ones are not counted.
  final String amount;
}

class PaymentAllocation {
  PaymentAllocation.fromJson(Object? json) : this._(_map(json));

  PaymentAllocation._(Map<String, dynamic> map)
    : expenseId = map['expenseId'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      description = (map['description'] as String?) ?? '',
      plotName = map['plotName'] as String?,
      total = map['total'] as String,
      allocated = map['allocated'] as String;

  final String expenseId, number, date, description, total, allocated;
  final String? plotName;
}

class PaymentDetail extends PaymentRow {
  PaymentDetail.fromJson(Object? json) : this._(_map(json));

  // ignore: use_super_parameters
  PaymentDetail._(Map<String, dynamic> map)
    : notes = map['notes'] as String?,
      transactionNumber = map['transactionNumber'] as String?,
      accountType = map['accountType'] as String,
      allocations = _list(map['allocations'], PaymentAllocation.fromJson),
      super._(map);

  final String? notes, transactionNumber;
  final String accountType;
  final List<PaymentAllocation> allocations;
}
