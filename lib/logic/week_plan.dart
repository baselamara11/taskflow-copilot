import '../models/task.dart';

/// One day of the week view, with everything that is due on it.
class DayPlan {
  const DayPlan(this.date, this.tasks);

  /// The start of the day, in the device's time zone.
  final DateTime date;

  /// By time of day. Completed tasks are listed too, but not counted.
  final List<Task> tasks;

  Iterable<Task> get open => tasks.where((t) => t.isOpen);

  /// Estimated work for what is still open and due on this day.
  double get hours => open.fold(0, (sum, t) => sum + t.estimatedHours);

  /// More work than fits in one working day: worth starting earlier.
  bool get isHeavy => hours > WeekPlan.workingDay;
}

/// The deadlines of seven days in a row (FR-22). Page 0 starts today, page 1
/// starts a week from today, page -1 started a week ago.
class WeekPlan {
  const WeekPlan._(this.days, this.overdue, this.undated);

  static const double workingDay = 8;

  factory WeekPlan.of(Iterable<Task> tasks, DateTime now, {int page = 0}) {
    // Counting days inside DateTime() keeps every day at midnight,
    // also across the end of a month and when the clock changes.
    DateTime day(int i) => DateTime(now.year, now.month, now.day + 7 * page + i);

    final byDay = <DateTime, List<Task>>{for (var i = 0; i < 7; i++) day(i): []};
    for (final t in tasks) {
      final d = t.deadline?.toLocal(); // stored as an absolute moment, shown in the current time zone
      if (d != null) byDay[DateTime(d.year, d.month, d.day)]?.add(t);
    }
    for (final list in byDay.values) {
      list.sort((a, b) => a.deadline!.compareTo(b.deadline!));
    }

    final today = DateTime(now.year, now.month, now.day);
    final open = tasks.where((t) => t.isOpen);
    return WeekPlan._(
      [for (final e in byDay.entries) DayPlan(e.key, e.value)],
      open.where((t) => t.deadline?.isBefore(today) ?? false).length,
      open.where((t) => t.deadline == null).length,
    );
  }

  final List<DayPlan> days;

  /// Open tasks that no page from today on can show: due before today, or without a date.
  final int overdue;
  final int undated;

  int get openCount => days.fold(0, (sum, d) => sum + d.open.length);
  double get hours => days.fold(0, (sum, d) => sum + d.hours);
}
