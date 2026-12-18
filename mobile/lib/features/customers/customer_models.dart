// What the customer endpoints send: identity, contact details and plots. No customer money of any kind.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();

/// What the customer list is narrowed to. [status] is `active`, `archived` or `all`.
typedef CustomerQuery = ({String search, String status});

const allCustomers = (search: '', status: 'active');

const customerStatuses = {'active': 'Active', 'archived': 'Archived', 'all': 'All'};

class Customer {
  Customer.fromJson(Object? json) : this._(_map(json));

  Customer._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      phone = map['phone'] as String,
      alternatePhone = map['alternatePhone'] as String?,
      email = map['email'] as String?,
      address = map['address'] as String?,
      notes = map['notes'] as String?,
      isActive = map['isActive'] as bool,
      plots = [for (final plot in (map['plots'] as List? ?? const [])) CustomerPlot.fromJson(plot)];

  final String id, name, phone;
  final String? alternatePhone, email, address, notes;
  final bool isActive;
  final List<CustomerPlot> plots;
}

/// A plot as seen from its owner. The list sends only name and place.
class CustomerPlot {
  CustomerPlot.fromJson(Object? json) : this._(_map(json));

  CustomerPlot._(Map<String, dynamic> map)
    : id = map['id'] as String?,
      name = map['name'] as String,
      location = map['location'] as String?,
      status = map['status'] as String?,
      spent = map['spent'] as String?;

  final String name;
  final String? id, location, status, spent;
}

class CustomerList {
  const CustomerList(this.items, this.total);

  factory CustomerList.fromJson(Object? json) {
    final map = _map(json);
    return CustomerList((map['items'] as List).map(Customer.fromJson).toList(), map['total'] as int);
  }

  final List<Customer> items;
  final int total;
}

class CustomerDetail extends Customer {
  CustomerDetail.fromJson(Object? json) : super._(_map(json));
}
