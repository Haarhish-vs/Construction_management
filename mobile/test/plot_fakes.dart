import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/plots_api.dart';
import 'package:construction_management/features/plots/plot_models.dart';

Map<String, Object?> plotJson(String id, {String name = 'Plot 7', String status = 'active', String? project}) => {
  'id': id,
  'name': name,
  'location': 'Anna Nagar',
  'status': status,
  'owner': {'id': 'o-$id', 'name': 'Kumar', 'phone': '9840000001'},
  'areaValue': '2400.000',
  'areaUnit': 'sq ft',
  'constructionBudget': '500000.00',
  'finalEstimate': '540000.00',
  'spent': '86000.00',
  'projectId': project == null ? null : 'p1',
  'projectStatus': project,
  'progressPercent': project == null ? null : 40,
};

class FakePlotsApi implements PlotsApi {
  /// The plots on the "server", one per line of the list.
  var plots = <Map<String, Object?>>[
    plotJson('a', project: 'in_progress'),
    plotJson('b', name: 'Plot 5', status: 'on_hold'),
  ];
  var hasProject = true;
  ApiException? failure;
  ApiException? refusal;
  final calls = <String>[];
  Map<String, Object?>? sent;

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (failure case final error?) throw error;
    return value;
  }

  Future<T> _write<T>(String call, Map<String, Object?> body, T value) async {
    sent = body;
    calls.add(call);
    if (refusal case final error?) throw error;
    return value;
  }

  Map<String, Object?> detail(String id) => {
    ...plots.firstWhere((p) => p['id'] == id),
    'notes': null,
    'budgetLeft': '414000.00',
    'budgetUsedPercent': 17,
    'spendingByCategory': [
      {'id': 'c', 'name': 'Cement', 'amount': '28000.00'},
    ],
    'project': !hasProject || id != 'a'
        ? null
        : {
            'id': 'p1',
            'name': 'Kumar house',
            'description': null,
            'startDate': '2026-02-01',
            'expectedCompletionDate': null,
            'actualCompletionDate': null,
            'status': 'in_progress',
            'notes': null,
            'progressPercent': 40,
            'stages': [
              {
                'id': 's1',
                'title': 'Foundation',
                'status': 'in_progress',
                'progressPercent': 40,
                'plannedStartDate': null,
                'plannedEndDate': '2026-03-01',
                'actualStartDate': null,
                'actualEndDate': null,
                'notes': null,
              },
            ],
          },
  };

  @override
  Future<Object?> list(PlotQuery query, int page) {
    final found = plots
        .where((p) => query.status == null || p['status'] == query.status)
        .where((p) => (p['name']! as String).toLowerCase().contains(query.search.toLowerCase()))
        .toList();
    final first = (page - 1) * PlotsApi.pageSize;
    return _answer('list ${query.status} ${query.search} $page', {
      'items': found.skip(first).take(PlotsApi.pageSize).toList(),
      'total': found.length,
      'active': plots.where((p) => p['status'] == 'active').length,
    });
  }

  @override
  Future<Object?> plot(String id) => _answer('plot $id', detail(id));

  @override
  Future<List<Owner>> owners(String search) => _answer('owners', [
    Owner.fromJson(const {'name': 'Meena', 'phone': '9840000009'}),
  ]);

  @override
  Future<Object?> createPlot(Map<String, Object?> body) async {
    await _write('create', body, null);
    plots.add(plotJson('n', name: body['name']! as String));
    return detail('n');
  }

  @override
  Future<Object?> updatePlot(String id, Map<String, Object?> body) async {
    await _write('update $id', body, null);
    plots.firstWhere((p) => p['id'] == id)['name'] = body['name'];
    return detail(id);
  }

  @override
  Future<void> createProject(Map<String, Object?> body) => _write('createProject', body, null);

  @override
  Future<void> updateProject(String id, Map<String, Object?> body) => _write('updateProject $id', body, null);

  @override
  Future<void> addStage(String projectId, Map<String, Object?> body) => _write('addStage $projectId', body, null);

  @override
  Future<void> updateStage(String projectId, String stageId, Map<String, Object?> body) =>
      _write('updateStage $projectId $stageId', body, null);
}
