import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/models/task.dart';
import 'package:taskflow_copilot/state/task_store.dart';

void main() {
  final deadline = DateTime.utc(2026, 12, 15, 21, 59);

  Task sample() => Task(
        id: 'abc',
        sourceId: 'src1',
        sourceType: SourceType.ical,
        sourceName: 'לוח מערכת הלמידה',
        externalId: 'uid-1@moodle',
        title: 'מטלה 3 — מבני נתונים',
        description: 'מימוש עץ AVL',
        deadline: deadline,
        category: TaskCategory.preparable,
        complexity: 4,
        estimatedHours: 6,
        status: TaskStatus.draftReady,
        confidence: 0.82,
        reason: 'הנחיות ברורות ומפורטות',
      );

  test('JSON round trip keeps every field', () {
    final original = sample();
    final back = Task.fromJson(original.toJson());
    expect(back.toJson(), original.toJson());
    expect(back.deadline, deadline);
    expect(back.status, TaskStatus.draftReady);
    expect(back.category, TaskCategory.preparable);
  });

  test('copyWith can clear nullable fields', () {
    final t = sample().copyWith(deadline: null, category: null);
    expect(t.deadline, isNull);
    expect(t.category, isNull);
    expect(t.title, sample().title);
  });

  test('overdue only when the deadline has passed', () {
    expect(sample().isOverdue(DateTime.utc(2026, 12, 16)), isTrue);
    expect(sample().isOverdue(DateTime.utc(2026, 12, 14)), isFalse);
    expect(sample().copyWith(deadline: null).isOverdue(DateTime.utc(2030)), isFalse);
  });

  test('store persists through the local repository and enforces the state machine', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = TaskStore(LocalTaskRepository(prefs));
    await store.addTask(sample());
    await store.changeStatus('abc', TaskStatus.awaitingApproval);

    final reloaded = TaskStore(LocalTaskRepository(prefs));
    await reloaded.load();
    expect(reloaded.tasks.single.status, TaskStatus.awaitingApproval);
    expect(() => reloaded.changeStatus('abc', TaskStatus.detected).then((_) {}), returnsNormally);
  });

  test('store refuses an illegal status change', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TaskStore(LocalTaskRepository(await SharedPreferences.getInstance()));
    await store.addTask(sample().copyWith(status: TaskStatus.completed));
    expect(store.changeStatus('abc', TaskStatus.draftReady), throwsA(anything));
    expect(store.byId('abc')!.status, TaskStatus.completed);
  });
}
