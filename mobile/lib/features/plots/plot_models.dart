// What the plot endpoints send. Money stays as the server's text; nothing here is worked out.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();

const plotStatuses = {'active': 'Active', 'on_hold': 'On hold', 'completed': 'Completed', 'cancelled': 'Cancelled'};
const projectStatuses = {
  'not_started': 'Not started',
  'in_progress': 'In progress',
  'on_hold': 'On hold',
  'completed': 'Completed',
  'cancelled': 'Cancelled',
};
const stageStatuses = {
  'pending': 'Pending',
  'in_progress': 'In progress',
  'completed': 'Completed',
  'on_hold': 'On hold',
  'cancelled': 'Cancelled',
};

/// What the plot list is narrowed to.
typedef PlotQuery = ({String search, String? status, String? project});

const allPlots = (search: '', status: null, project: null);

class Owner {
  Owner.fromJson(Object? json) : this._(_map(json));
  Owner._(Map<String, dynamic> map) : name = map['name'] as String, phone = map['phone'] as String;

  final String name, phone;
}

class Plot {
  Plot.fromJson(Object? json) : this._(_map(json));

  Plot._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      location = map['location'] as String?,
      status = map['status'] as String,
      owner = Owner.fromJson(map['owner']),
      constructionBudget = map['constructionBudget'] as String,
      finalEstimate = map['finalEstimate'] as String?,
      spent = map['spent'] as String,
      projectStatus = map['projectStatus'] as String?,
      progressPercent = map['progressPercent'] as int?;

  final String id, name, status, constructionBudget, spent;
  final String? location, finalEstimate, projectStatus;
  final Owner owner;
  final int? progressPercent;
}

class PlotList {
  const PlotList(this.items, this.total, this.active);

  factory PlotList.fromJson(Object? json) {
    final map = _map(json);
    return PlotList((map['items'] as List).map(Plot.fromJson).toList(), map['total'] as int, map['active'] as int);
  }

  final List<Plot> items;

  /// How many match, and how many plots are active altogether.
  final int total, active;
}

class PlotDetail {
  PlotDetail.fromJson(Object? json) : this._(_map(json));

  PlotDetail._(Map<String, dynamic> map)
    : plot = Plot.fromJson(map),
      notes = map['notes'] as String?,
      areaValue = map['areaValue'] as String?,
      areaUnit = map['areaUnit'] as String?,
      budgetLeft = map['budgetLeft'] as String?,
      budgetUsedPercent = map['budgetUsedPercent'] as int?,
      categories = (map['spendingByCategory'] as List).map(_map).toList(),
      project = map['project'] == null ? null : Project.fromJson(map['project']);

  final Plot plot;
  final String? notes, areaValue, areaUnit;

  /// Null when the plot has no budget. Negative when over it.
  final String? budgetLeft;
  final int? budgetUsedPercent;
  final List<Map<String, dynamic>> categories;
  final Project? project;
}

class Project {
  Project.fromJson(Object? json) : this._(_map(json));

  Project._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      description = map['description'] as String?,
      startDate = map['startDate'] as String?,
      expectedCompletionDate = map['expectedCompletionDate'] as String?,
      actualCompletionDate = map['actualCompletionDate'] as String?,
      status = map['status'] as String,
      notes = map['notes'] as String?,
      progressPercent = map['progressPercent'] as int?,
      stages = (map['stages'] as List).map(Stage.fromJson).toList();

  final String id, name, status;
  final String? description, startDate, expectedCompletionDate, actualCompletionDate, notes;
  final int? progressPercent;
  final List<Stage> stages;
}

class Stage {
  Stage.fromJson(Object? json) : this._(_map(json));

  Stage._(Map<String, dynamic> map)
    : id = map['id'] as String,
      title = map['title'] as String,
      status = map['status'] as String,
      progressPercent = map['progressPercent'] as int,
      plannedStartDate = map['plannedStartDate'] as String?,
      plannedEndDate = map['plannedEndDate'] as String?,
      actualStartDate = map['actualStartDate'] as String?,
      actualEndDate = map['actualEndDate'] as String?,
      notes = map['notes'] as String?;

  final String id, title, status;
  final int progressPercent;
  final String? plannedStartDate, plannedEndDate, actualStartDate, actualEndDate, notes;
}
