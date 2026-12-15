import '../models/task.dart';
import 'ics_parser.dart';
import 'task_state_machine.dart';

/// Result of one import / sync run.
class MergeResult {
  MergeResult({required this.toSave, required this.added, required this.updated, required this.unchanged});

  /// New and changed tasks that must be written to storage.
  final List<Task> toSave;
  final int added;
  final int updated;
  final int unchanged;

  String get summary => 'נוספו $added · עודכנו $updated · ללא שינוי $unchanged';
}

/// Turns imported items into tasks without creating duplicates (FR-6),
/// and marks deadline changes from the source (FR-7).
class TaskMerger {
  const TaskMerger._();

  static String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// A task with the same title and the same deadline from another source is the same task.
  static bool _sameTitleAndDeadline(Task t, IcsItem item) =>
      t.deadline != null &&
      item.due != null &&
      t.deadline!.isAtSameMomentAs(item.due!) &&
      _norm(t.title) == _norm(item.summary);

  static MergeResult merge({
    required List<Task> existing,
    required List<IcsItem> items,
    required String sourceId,
    required String sourceName,
  }) {
    final byExternal = <String, Task>{
      for (final t in existing)
        if (t.sourceId == sourceId && t.externalId != null) t.externalId!: t,
    };
    final working = {for (final t in existing) t.id: t};
    final seenUids = <String>{};
    final toSave = <String, Task>{};
    var added = 0, updated = 0, unchanged = 0;

    for (final item in items) {
      if (!seenUids.add(item.uid)) continue; // same UID twice in one file

      // Rule 1: same external id from the same source. Rule 2: same title + deadline from another source.
      final match = byExternal[item.uid] ??
          working.values.where((t) => t.sourceId != sourceId && _sameTitleAndDeadline(t, item)).firstOrNull;

      if (match == null) {
        final task = Task(
          id: Task.newId(),
          sourceId: sourceId,
          sourceType: SourceType.ical,
          sourceName: sourceName,
          externalId: item.uid,
          title: item.summary,
          description: item.description,
          deadline: item.due,
        );
        working[task.id] = task;
        byExternal[item.uid] = task;
        toSave[task.id] = task;
        added++;
        continue;
      }

      // Cross-source match: keep the existing task as is (it is already in the list).
      if (match.sourceId != sourceId) {
        unchanged++;
        continue;
      }

      final next = applyChanges(match, item);
      if (identical(next, match)) {
        unchanged++;
      } else {
        working[next.id] = next;
        byExternal[item.uid] = next;
        toSave[next.id] = next;
        updated++;
      }
    }

    return MergeResult(toSave: toSave.values.toList(), added: added, updated: updated, unchanged: unchanged);
  }

  /// Applies source changes to an existing task. Returns the same instance when nothing changed.
  ///
  /// * deadline changed -> new deadline + "עודכן" marker, status unchanged (PRD 9.3 last note)
  /// * title/description changed on an open task -> back to "זוהה" for re-classification (PRD 9.3)
  static Task applyChanges(Task task, IcsItem item) {
    final deadlineChanged = !_sameMoment(task.deadline, item.due);
    final textChanged = task.title != item.summary || task.description != item.description;
    if (!deadlineChanged && !textChanged) return task;

    var next = task.copyWith(
      title: item.summary,
      description: item.description,
      deadline: item.due,
      deadlineUpdated: deadlineChanged ? true : task.deadlineUpdated,
    );
    if (textChanged && TaskStateMachine.canTransition(next.status, TaskStatus.detected)) {
      next = TaskStateMachine.transition(next, TaskStatus.detected);
    }
    return next;
  }

  static bool _sameMoment(DateTime? a, DateTime? b) =>
      (a == null && b == null) || (a != null && b != null && a.isAtSameMomentAs(b));
}
