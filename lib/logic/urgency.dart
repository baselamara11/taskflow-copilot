import 'dart:math';

import '../models/task.dart';

/// Urgency score 0-100 of FR-16 (PRD 8.1), with one more part, L:
///
///   U = min(100, 100 × (0.6 × E / T + 0.25 × C / 5 + 0.15 × S + 0.5 × L))
///
/// T = hours left until the deadline, at least 1. E = estimated work hours,
/// C = complexity 1-5, S = status factor, L = max(0, 1 − T / 48).
///
/// In the PRD time counts only next to the hours of work, so an email due tonight
/// scored below a project due next week. L grows from 0 to 1 in the last 48 hours,
/// where the reminders of a simple task start (PRD 8.2). Before that nothing changes.
class Urgency {
  const Urgency._();

  static const double lastHours = 48;

  /// S — manual 1 · awaiting approval 0.7 · draft ready 0.5 · detected 0.3.
  static double statusFactor(TaskStatus status) => switch (status) {
        TaskStatus.manualRequired => 1.0,
        TaskStatus.awaitingApproval => 0.7,
        TaskStatus.draftReady => 0.5,
        TaskStatus.detected => 0.3,
        TaskStatus.completed => 0.0,
      };

  /// Score of one task at [now]. Completed tasks and tasks without a deadline score 0.
  static int score(Task task, DateTime now) {
    if (!task.isOpen || task.deadline == null) return 0;
    final hoursLeft = task.deadline!.difference(now).inMinutes / 60.0;
    final t = max(hoursLeft, 1.0);
    final u = 100 *
        (0.6 * task.estimatedHours / t +
            0.25 * task.complexity / 5 +
            0.15 * statusFactor(task.status) +
            0.5 * max(0.0, 1 - t / lastHours));
    return min(100.0, u).round();
  }

  /// Highest urgency first; ties broken by the nearer deadline.
  static List<Task> sort(Iterable<Task> tasks, DateTime now) {
    final list = tasks.toList();
    list.sort((a, b) {
      final byScore = score(b, now).compareTo(score(a, now));
      if (byScore != 0) return byScore;
      final da = a.deadline, db = b.deadline;
      if (da == null || db == null) return (da == null ? 1 : 0) - (db == null ? 1 : 0);
      return da.compareTo(db);
    });
    return list;
  }
}
