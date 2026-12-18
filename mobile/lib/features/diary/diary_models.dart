// What the diary endpoints send. Plain text per plot and day: no money and no files.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();

/// What the diary list is narrowed to. A null [plotId] is every plot; [from] and [to] are `YYYY-MM-DD`.
typedef DiaryQuery = ({String search, String? plotId, String? from, String? to});

const allDiary = (search: '', plotId: null, from: null, to: null);

class DiaryEntry {
  DiaryEntry.fromJson(Object? json) : this._(_map(json));

  DiaryEntry._(Map<String, dynamic> map)
    : id = map['id'] as String,
      plotId = map['plotId'] as String,
      plotName = map['plotName'] as String,
      plotStatus = map['plotStatus'] as String,
      date = map['date'] as String,
      title = map['title'] as String?,
      workCompleted = map['workCompleted'] as String?,
      issues = map['issues'] as String?,
      nextDayPlan = map['nextDayPlan'] as String?,
      notes = map['notes'] as String?,
      createdAt = DateTime.parse(map['createdAt'] as String),
      updatedAt = DateTime.parse(map['updatedAt'] as String);

  final String id, plotId, plotName, plotStatus, date;
  final String? title, workCompleted, issues, nextDayPlan, notes;
  final DateTime createdAt, updatedAt;

  /// What the list shows as the entry's name: the title, else the first thing written.
  String get heading {
    final text = title ?? workCompleted ?? issues ?? nextDayPlan ?? notes ?? '';
    final line = text.split('\n').first.trim();
    return line.length > 80 ? '${line.substring(0, 80)}…' : line;
  }

  /// A short line under the heading: the work done, or whichever field was written first, when it is not the heading.
  String? get preview {
    final text = title == null ? null : (workCompleted ?? issues ?? nextDayPlan ?? notes);
    return text?.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  bool get hasIssues => issues != null;
}

class DiaryList {
  const DiaryList(this.items, this.total);

  factory DiaryList.fromJson(Object? json) {
    final map = _map(json);
    return DiaryList((map['items'] as List).map(DiaryEntry.fromJson).toList(), map['total'] as int);
  }

  final List<DiaryEntry> items;
  final int total;
}
