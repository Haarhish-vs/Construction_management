// What the labour endpoints send. Amounts stay text, so nothing is rounded on the way to the screen, and nothing is
// added up here: every total, paid and unpaid wage is the server's figure. Workers only: no customer money anywhere.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();
List<T> _list<T>(Object? json, T Function(Object? item) read) => [
  for (final item in (json as List? ?? const [])) read(item),
];

const attendanceLabels = {'full_day': 'Present', 'half_day': 'Half day', 'absent': 'Absent'};
const workerStatuses = {'active': 'Active', 'inactive': 'Inactive', 'all': 'All'};
const dayStatuses = {'all': 'All', 'draft': 'Draft', 'posted': 'Posted', 'reversed': 'Cancelled'};
const dayStatusLabels = {'draft': 'Draft', 'posted': 'Posted', 'reversed': 'Cancelled'};
const wagePaymentStatuses = {'posted': 'Posted', 'reversed': 'Cancelled', 'all': 'All'};
const wagePaymentStatusLabels = {'posted': 'Posted', 'reversed': 'Cancelled'};
const termLabels = {'paid_now': 'Paid now', 'pay_later': 'Pay later'};

/// What the worker list is narrowed to. A null [plotId] is every plot; [owed] keeps only workers with unpaid wages.
typedef WorkerQuery = ({String search, String status, String? plotId, bool owed});

const allWorkers = (search: '', status: 'active', plotId: null, owed: false);

/// What the day list is narrowed to.
typedef DayQuery = ({String status, String? plotId, String? from, String? to});

const allDays = (status: 'all', plotId: null, from: null, to: null);

/// The labour summary of one plot (or every plot) for a date range.
typedef LabourScope = ({String? plotId, String? from, String? to});

const wholeLabour = (plotId: null, from: null, to: null);

/// Wages per day or per month ([by] is `day` or `month`).
typedef WageQuery = ({String by, String? plotId, String? from, String? to});

typedef WagePaymentQuery = ({String status, String? workerId, String? plotId, String? from, String? to});

const allWagePayments = (status: 'posted', workerId: null, plotId: null, from: null, to: null);

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// `2026-12` as `Dec 2026`.
String monthLabel(String period) {
  final parts = period.split('-');
  final month = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
  return month < 1 || month > 12 ? period : '${_months[month - 1]} ${parts[0]}';
}

/// How many attendance units there are, without a trailing ".0": 1 day, 2.5 days, 3 days.
String daysText(num days) {
  final text = days == days.roundToDouble() ? days.toStringAsFixed(0) : days.toStringAsFixed(1);
  return '$text ${days == 1 ? 'day' : 'days'}';
}

class Totals {
  Totals.fromJson(Object? json) : this._(_map(json));

  Totals._(Map<String, dynamic> map)
    : full = map['full'] as int,
      half = map['half'] as int,
      absent = map['absent'] as int,
      days = map['days'] as num,
      workers = map['workers'] as int,
      wages = map['wages'] as String,
      paid = map['paid'] as String,
      unpaid = map['unpaid'] as String;

  final int full, half, absent, workers;

  /// Attendance units: a full day is 1, a half day 0.5.
  final num days;
  final String wages, paid, unpaid;

  int get present => full + half;
}

class PlotTotals {
  PlotTotals.fromJson(Object? json) : this._(_map(json));

  PlotTotals._(Map<String, dynamic> map)
    : plotId = map['plotId'] as String,
      plotName = map['plotName'] as String,
      totals = Totals.fromJson(map);

  final String plotId, plotName;
  final Totals totals;
}

class WorkerTotals {
  WorkerTotals.fromJson(Object? json) : this._(_map(json));

  WorkerTotals._(Map<String, dynamic> map)
    : workerId = map['workerId'] as String,
      name = map['name'] as String,
      code = map['code'] as String,
      totals = Totals.fromJson(map);

  final String workerId, name, code;
  final Totals totals;
}

class TodayTotals {
  TodayTotals.fromJson(Object? json) : this._(_map(json));

  TodayTotals._(Map<String, dynamic> map) : totals = Totals.fromJson(map), notMarked = map['notMarked'] as int;

  final Totals totals;

  /// Active workers with no attendance today.
  final int notMarked;
}

class LabourSummary {
  LabourSummary.fromJson(Object? json) : this._(_map(json));

  LabourSummary._(Map<String, dynamic> map)
    : asOf = map['asOf'] as String,
      totalWorkers = (map['workers'] as Map)['total'] as int,
      activeWorkers = (map['workers'] as Map)['active'] as int,
      today = TodayTotals.fromJson(map['today']),
      thisMonth = Totals.fromJson(map['thisMonth']),
      all = Totals.fromJson(map['all']),
      range = Totals.fromJson(map['range']),
      byPlot = _list(map['byPlot'], PlotTotals.fromJson),
      byWorker = _list(map['byWorker'], WorkerTotals.fromJson);

  final String asOf;
  final int totalWorkers, activeWorkers;
  final TodayTotals today;
  final Totals thisMonth, all, range;
  final List<PlotTotals> byPlot;
  final List<WorkerTotals> byWorker;
}

class Worker {
  Worker.fromJson(Object? json) : this._(_map(json));

  Worker._(Map<String, dynamic> map)
    : id = map['id'] as String,
      code = map['code'] as String,
      name = map['name'] as String,
      phone = map['phone'] as String?,
      address = map['address'] as String?,
      skill = map['skill'] as String?,
      dailyWage = map['dailyWage'] as String,
      joiningDate = map['joiningDate'] as String?,
      isActive = map['isActive'] as bool,
      notes = map['notes'] as String?,
      plotId = map['plotId'] as String,
      plotName = map['plotName'] as String,
      hasAttendance = map['hasAttendance'] as bool,
      days = map['days'] as num,
      wages = map['wages'] as String,
      paid = map['paid'] as String,
      unpaid = map['unpaid'] as String;

  final String id, code, name, dailyWage, plotId, plotName, wages, paid, unpaid;
  final String? phone, address, skill, joiningDate, notes;
  final bool isActive;

  /// Once marked on a day, a worker keeps their plot.
  final bool hasAttendance;
  final num days;

  bool get isOwed => unpaid != '0.00';

  /// No usual wage is set, so the wage is typed for each day.
  bool get hasNoRate => dailyWage == '0.00';
}

class WorkerList {
  const WorkerList(this.items, this.total, this.unpaid);

  factory WorkerList.fromJson(Object? json) {
    final map = _map(json);
    return WorkerList(_list(map['items'], Worker.fromJson), map['total'] as int, map['unpaid'] as String);
  }

  final List<Worker> items;
  final int total;

  /// Wages still owed to every worker in this list.
  final String unpaid;
}

class AttendanceRow {
  AttendanceRow.fromJson(Object? json) : this._(_map(json));

  AttendanceRow._(Map<String, dynamic> map)
    : id = map['id'] as String,
      expenseId = map['expenseId'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      dayStatus = map['dayStatus'] as String,
      plotName = map['plotName'] as String,
      category = map['category'] as String?,
      status = map['status'] as String,
      units = map['units'] as num,
      rate = map['rate'] as String,
      wage = map['wage'] as String,
      paid = map['paid'] as String,
      unpaid = map['unpaid'] as String;

  final String id, expenseId, number, date, dayStatus, plotName, status, rate, wage, paid, unpaid;
  final String? category;
  final num units;
}

class AttendanceList {
  const AttendanceList(this.items, this.total, this.totals);

  factory AttendanceList.fromJson(Object? json) {
    final map = _map(json);
    return AttendanceList(
      _list(map['items'], AttendanceRow.fromJson),
      map['total'] as int,
      Totals.fromJson(map['totals']),
    );
  }

  final List<AttendanceRow> items;
  final int total;

  /// Posted days only.
  final Totals totals;
}

class OpenDay {
  OpenDay.fromJson(Object? json) : this._(_map(json));

  OpenDay._(Map<String, dynamic> map)
    : expenseId = map['expenseId'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      plotName = map['plotName'] as String,
      wage = map['wage'] as String,
      paid = map['paid'] as String,
      unpaid = map['unpaid'] as String;

  final String expenseId, number, date, plotName, wage, paid, unpaid;
}

class WorkerOwed {
  WorkerOwed.fromJson(Object? json) : this._(_map(json));

  WorkerOwed._(Map<String, dynamic> map) : days = _list(map['days'], OpenDay.fromJson), owed = map['owed'] as String;

  /// Posted days with wages still to pay, oldest first.
  final List<OpenDay> days;
  final String owed;
}

class LabourDayRow {
  LabourDayRow.fromJson(Object? json) : this._(_map(json));

  LabourDayRow._(Map<String, dynamic> map)
    : id = map['id'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      plotId = map['plotId'] as String,
      plotName = map['plotName'] as String,
      status = map['status'] as String,
      paymentTerms = map['paymentTerms'] as String,
      description = (map['description'] as String?) ?? '',
      category = map['category'] as String?,
      categoryId = map['categoryId'] as String?,
      total = map['total'] as String,
      paid = map['paid'] as String,
      unpaid = map['unpaid'] as String,
      full = map['full'] as int,
      half = map['half'] as int,
      absent = map['absent'] as int;

  final String id, number, date, plotId, plotName, status, paymentTerms, description, total, paid, unpaid;
  final String? category, categoryId;
  final int full, half, absent;

  bool get isPosted => status == 'posted';
  bool get isDraft => status == 'draft';
  String get counts => 'Present $full · Half $half · Absent $absent';

  /// For a posted day: how much of it is paid.
  String get paymentLabel => !isPosted
      ? ''
      : unpaid == '0.00'
      ? 'Paid'
      : paid == '0.00'
      ? 'Unpaid'
      : 'Part paid';
}

class DayList {
  const DayList(this.items, this.total, this.wages, this.paid);

  factory DayList.fromJson(Object? json) {
    final map = _map(json);
    return DayList(
      _list(map['items'], LabourDayRow.fromJson),
      map['total'] as int,
      map['wages'] as String,
      map['paid'] as String,
    );
  }

  final List<LabourDayRow> items;
  final int total;

  /// Posted days only.
  final String wages, paid;
}

class DayLine {
  DayLine.fromJson(Object? json) : this._(_map(json));

  DayLine._(Map<String, dynamic> map)
    : workerId = map['workerId'] as String,
      name = map['name'] as String,
      code = map['code'] as String,
      skill = map['skill'] as String?,
      status = map['status'] as String,
      units = map['units'] as num,
      rate = map['rate'] as String,
      wage = map['wage'] as String,
      notes = map['notes'] as String?,
      paid = map['paid'] as String,
      unpaid = map['unpaid'] as String;

  final String workerId, name, code, status, rate, wage, paid, unpaid;
  final String? skill, notes;
  final num units;
}

class DayPayment {
  DayPayment.fromJson(Object? json) : this._(_map(json));

  DayPayment._(Map<String, dynamic> map)
    : id = map['id'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      status = map['status'] as String,
      method = map['method'] as String,
      amount = map['amount'] as String,
      accountName = map['accountName'] as String,
      workerName = map['workerName'] as String?;

  final String id, number, date, status, method, amount, accountName;

  /// Null when the whole day was paid at once.
  final String? workerName;
}

class LabourDay {
  LabourDay.fromJson(Object? json) : this._(_map(json));

  LabourDay._(Map<String, dynamic> map)
    : row = LabourDayRow.fromJson(map),
      notes = map['notes'] as String?,
      lines = _list(map['lines'], DayLine.fromJson),
      payments = _list(map['payments'], DayPayment.fromJson);

  final LabourDayRow row;
  final String? notes;
  final List<DayLine> lines;
  final List<DayPayment> payments;
}

class WagePaymentRow {
  WagePaymentRow.fromJson(Object? json) : this._(_map(json));

  WagePaymentRow._(Map<String, dynamic> map)
    : id = map['id'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      status = map['status'] as String,
      method = map['method'] as String,
      amount = map['amount'] as String,
      accountName = map['accountName'] as String,
      workerName = map['workerName'] as String?,
      wholeDay = map['wholeDay'] as bool,
      referenceNumber = map['referenceNumber'] as String?,
      notes = map['notes'] as String?,
      dayCount = map['dayCount'] as int;

  final String id, number, date, status, method, amount, accountName;
  final String? workerName, referenceNumber, notes;
  final bool wholeDay;
  final int dayCount;

  String get who => workerName ?? 'Whole day';
}

class WagePaymentList {
  const WagePaymentList(this.items, this.total, this.amount);

  factory WagePaymentList.fromJson(Object? json) {
    final map = _map(json);
    return WagePaymentList(_list(map['items'], WagePaymentRow.fromJson), map['total'] as int, map['amount'] as String);
  }

  final List<WagePaymentRow> items;
  final int total;
  final String amount;
}

class WageAllocation {
  WageAllocation.fromJson(Object? json) : this._(_map(json));

  WageAllocation._(Map<String, dynamic> map)
    : expenseId = map['expenseId'] as String,
      number = map['number'] as String,
      date = map['date'] as String,
      plotName = map['plotName'] as String,
      total = map['total'] as String,
      allocated = map['allocated'] as String;

  final String expenseId, number, date, plotName, total, allocated;
}

class WagePaymentDetail {
  WagePaymentDetail.fromJson(Object? json) : this._(_map(json));

  WagePaymentDetail._(Map<String, dynamic> map)
    : row = WagePaymentRow.fromJson(map),
      transactionNumber = map['transactionNumber'] as String?,
      allocations = _list(map['allocations'], WageAllocation.fromJson);

  final WagePaymentRow row;
  final String? transactionNumber;
  final List<WageAllocation> allocations;
}

class WageRow {
  WageRow.fromJson(Object? json) : this._(_map(json));

  WageRow._(Map<String, dynamic> map)
    : period = map['period'] as String,
      cumulative = map['cumulative'] as String,
      totals = Totals.fromJson(map);

  /// A date (`2026-12-18`) or a month (`2026-12`).
  final String period;

  /// Wages from the start up to and including this period.
  final String cumulative;
  final Totals totals;
}

class WageList {
  const WageList(this.items, this.total);

  factory WageList.fromJson(Object? json) {
    final map = _map(json);
    return WageList(_list(map['items'], WageRow.fromJson), map['total'] as int);
  }

  final List<WageRow> items;
  final int total;
}
