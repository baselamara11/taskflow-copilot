import '../models/task.dart';

/// Category filter values, including "not classified yet".
enum CategoryFilter { preparable, manual, unclassified }

/// Filters and search of the main screen (FR-21). Null fields mean "all".
class TaskFilter {
  const TaskFilter({this.sourceId, this.status, this.category, this.query = ''});

  final String? sourceId;
  final TaskStatus? status;
  final CategoryFilter? category;
  final String query;

  static const TaskFilter none = TaskFilter();

  bool get isActive => sourceId != null || status != null || category != null || query.trim().isNotEmpty;

  TaskFilter copyWith({
    Object? sourceId = _keep,
    Object? status = _keep,
    Object? category = _keep,
    String? query,
  }) =>
      TaskFilter(
        sourceId: identical(sourceId, _keep) ? this.sourceId : sourceId as String?,
        status: identical(status, _keep) ? this.status : status as TaskStatus?,
        category: identical(category, _keep) ? this.category : category as CategoryFilter?,
        query: query ?? this.query,
      );

  bool matches(Task t) {
    if (sourceId != null && t.sourceId != sourceId) return false;
    // Completed tasks are hidden unless the user asks for them.
    if (status == null && !t.isOpen) return false;
    if (status != null && t.status != status) return false;
    if (category != null) {
      final ok = switch (category!) {
        CategoryFilter.preparable => t.category == TaskCategory.preparable,
        CategoryFilter.manual => t.category == TaskCategory.manual,
        CategoryFilter.unclassified => t.category == null,
      };
      if (!ok) return false;
    }
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty &&
        !t.title.toLowerCase().contains(q) &&
        !t.description.toLowerCase().contains(q)) {
      return false;
    }
    return true;
  }

  List<Task> apply(Iterable<Task> tasks) => tasks.where(matches).toList();
}

const Object _keep = Object();

/// The three counters at the top of S3.
class TaskCounters {
  const TaskCounters({required this.urgent, required this.awaiting, required this.manual});

  /// Open tasks due within [urgentWindow] (and not overdue).
  final int urgent;
  final int awaiting;
  final int manual;

  static const Duration urgentWindow = Duration(hours: 72);

  factory TaskCounters.of(Iterable<Task> tasks, DateTime now) {
    var urgent = 0, awaiting = 0, manual = 0;
    for (final t in tasks.where((t) => t.isOpen)) {
      final d = t.deadline;
      if (d != null && d.isAfter(now) && d.difference(now) <= urgentWindow) urgent++;
      if (t.status == TaskStatus.awaitingApproval) awaiting++;
      if (t.status == TaskStatus.manualRequired) manual++;
    }
    return TaskCounters(urgent: urgent, awaiting: awaiting, manual: manual);
  }
}
