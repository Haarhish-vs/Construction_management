import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/diary_api.dart';
import 'package:construction_management/features/diary/diary_models.dart';

Map<String, Object?> entryJson(
  String id, {
  String date = '2026-12-17',
  String? title = 'Foundation work',
  String? workCompleted = 'Footing concrete poured',
  String? issues,
  String? nextDayPlan = 'Curing',
  String? notes,
  String plotId = '1',
  String plotName = 'Plot 7',
  String plotStatus = 'active',
  String updatedAt = '2026-12-17T10:00:00.000Z',
}) => {
  'id': id,
  'plotId': plotId,
  'plotName': plotName,
  'plotStatus': plotStatus,
  'date': date,
  'title': title,
  'workCompleted': workCompleted,
  'issues': issues,
  'nextDayPlan': nextDayPlan,
  'notes': notes,
  'createdAt': '2026-12-17T10:00:00.000Z',
  'updatedAt': updatedAt,
};

/// The diary endpoints with entries held in memory. It filters and pages the way the server does.
class FakeDiaryApi implements DiaryApi {
  var rows = <Map<String, Object?>>[
    entryJson(
      '1',
      date: '2026-12-18',
      title: 'Slab shuttering',
      workCompleted: 'Shuttering for the first slab',
      issues: 'Steel delivery late',
    ),
    entryJson(
      '2',
      date: '2026-12-18',
      title: null,
      workCompleted: null,
      nextDayPlan: null,
      notes: 'Site visit only',
      plotId: 'b',
      plotName: 'Plot 5',
    ),
    entryJson('3', date: '2026-12-16', title: 'Foundation work'),
  ];
  ApiException? failure;
  ApiException? refusal;
  final calls = <String>[];
  Map<String, Object?>? sent;

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (failure case final error?) throw error;
    return value;
  }

  Future<Object?> _write(String call, Map<String, Object?>? body, Object? value) async {
    sent = body;
    calls.add(call);
    if (refusal case final error?) throw error;
    return value;
  }

  @override
  Future<Object?> list(DiaryQuery query, int page, {int limit = DiaryApi.pageSize}) {
    final term = query.search.toLowerCase();
    final found = [
      for (final row in rows)
        if ((query.plotId == null || row['plotId'] == query.plotId) &&
            (query.from == null || (row['date']! as String).compareTo(query.from!) >= 0) &&
            (query.to == null || (row['date']! as String).compareTo(query.to!) <= 0) &&
            (term.isEmpty ||
                [
                  row['title'],
                  row['workCompleted'],
                  row['issues'],
                  row['nextDayPlan'],
                  row['notes'],
                ].whereType<String>().join(' ').toLowerCase().contains(term)))
          row,
    ]..sort((a, b) => (b['date']! as String).compareTo(a['date']! as String));
    final items = found.skip((page - 1) * limit).take(limit).toList();
    return _answer('list ${query.plotId} ${query.from} ${query.to} ${query.search} $page', {
      'items': items,
      'total': found.length,
    });
  }

  @override
  Future<Object?> entry(String id) => _answer(
    'entry $id',
    rows.firstWhere(
      (row) => row['id'] == id,
      orElse: () =>
          throw const ApiException(ApiFailure.server, 'The diary entry was not found', code: 'NOT_FOUND', status: 404),
    ),
  );

  @override
  Future<Object?> create(Map<String, Object?> body) async {
    final entry = entryJson(
      '9',
      date: body['date']! as String,
      title: _text(body['title']),
      workCompleted: _text(body['workCompleted']),
      issues: _text(body['issues']),
      nextDayPlan: _text(body['nextDayPlan']),
      notes: _text(body['notes']),
      plotId: body['plotId']! as String,
    );
    final saved = await _write('create', body, entry);
    rows.add(entry);
    return saved;
  }

  @override
  Future<Object?> update(String id, Map<String, Object?> body) async {
    final current = rows.firstWhere((row) => row['id'] == id);
    final next = {
      ...current,
      'date': body['date'],
      'title': _text(body['title']),
      'workCompleted': _text(body['workCompleted']),
      'issues': _text(body['issues']),
      'nextDayPlan': _text(body['nextDayPlan']),
      'notes': _text(body['notes']),
      'updatedAt': '2026-12-18T12:00:00.000Z',
    };
    final saved = await _write('update $id', body, next);
    rows[rows.indexOf(current)] = next;
    return saved;
  }

  @override
  Future<void> delete(String id) async {
    await _write('delete $id', null, null);
    rows.removeWhere((row) => row['id'] == id);
  }

  static String? _text(Object? value) => value is String && value.isNotEmpty ? value : null;
}
