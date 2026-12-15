import '../models/task.dart';

/// Thrown when code tries a status change that PRD 9.3 does not allow.
class InvalidTransitionException implements Exception {
  InvalidTransitionException(this.from, this.to);

  final TaskStatus from;
  final TaskStatus to;

  @override
  String toString() => 'מעבר לא חוקי: "${from.label}" ← "${to.label}"';
}

/// The task state machine of FR-15. Every status change in the app goes
/// through [transition], so a task can only move along the arrows of PRD 9.3.
class TaskStateMachine {
  const TaskStateMachine._();

  /// Allowed transitions (PRD 9.3 table, one row per arrow).
  static const Map<TaskStatus, Set<TaskStatus>> allowed = {
    TaskStatus.detected: {
      TaskStatus.draftReady, // classified "preparable", confidence >= 0.6, prep output created
      TaskStatus.manualRequired, // classified "manual", confidence < 0.6, or AI unavailable
    },
    TaskStatus.draftReady: {
      TaskStatus.awaitingApproval, // user approved the draft
      TaskStatus.manualRequired, // user rejected the draft or changed the classification
      TaskStatus.detected, // description changed in the source -> re-classify
    },
    TaskStatus.awaitingApproval: {
      TaskStatus.draftReady, // user asked to regenerate
      TaskStatus.completed, // user marked as submitted
      TaskStatus.detected, // description changed in the source
    },
    TaskStatus.manualRequired: {
      TaskStatus.draftReady, // user changed to "preparable" and a prep output was created
      TaskStatus.completed, // user marked as done
      TaskStatus.detected, // description changed in the source
    },
    TaskStatus.completed: {
      TaskStatus.manualRequired, // user re-opened the task
    },
  };

  static bool canTransition(TaskStatus from, TaskStatus to) =>
      allowed[from]?.contains(to) ?? false;

  /// Only the user closes a task, and only from these statuses (PRD 9.3).
  static bool canComplete(TaskStatus status) =>
      canTransition(status, TaskStatus.completed);

  /// Returns a copy of [task] in status [to], or throws [InvalidTransitionException].
  static Task transition(Task task, TaskStatus to) {
    if (!canTransition(task.status, to)) {
      throw InvalidTransitionException(task.status, to);
    }
    return task.copyWith(status: to);
  }
}
