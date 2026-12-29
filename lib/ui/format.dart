import 'package:intl/intl.dart';

final DateFormat _deadlineFormat = DateFormat('dd.MM.yyyy HH:mm');

/// Shows a deadline in the device's current time zone (PRD 9.2: time-zone change).
String formatDeadline(DateTime? deadline) =>
    deadline == null ? 'ללא תאריך' : _deadlineFormat.format(deadline.toLocal());

/// "עוד 2 ימים", "עוד 5 שעות", "עבר המועד".
String timeLeftLabel(DateTime? deadline, DateTime now) {
  if (deadline == null) return 'ללא תאריך';
  final diff = deadline.difference(now);
  if (diff.isNegative) return 'עבר המועד';
  if (diff.inDays >= 2) return 'עוד ${diff.inDays} ימים';
  if (diff.inDays == 1) return 'עוד יום';
  if (diff.inHours >= 1) return 'עוד ${diff.inHours} שעות';
  return 'עוד ${diff.inMinutes.clamp(1, 59)} דקות';
}

const List<String> _dayNames = ['ראשון', 'שני', 'שלישי', 'רביעי', 'חמישי', 'שישי', 'שבת'];

/// "ראשון" … "שבת".
String dayName(DateTime date) => _dayNames[date.weekday % 7];

/// "א׳" … "ש׳".
String dayLetter(DateTime date) => '${'אבגדהוש'[date.weekday % 7]}׳';

/// "28.12".
String shortDate(DateTime date) => '${date.day}.${date.month}';

final DateFormat _timeFormat = DateFormat('HH:mm');

/// "23:59", in the device's current time zone.
String timeOfDay(DateTime deadline) => _timeFormat.format(deadline.toLocal());

/// The hours are an estimate (FR-9): "כשעת עבודה", "כשעתיים עבודה", "כ-4 שעות עבודה".
String workLabel(double hours) => switch (hours) {
      1.0 => 'כשעת עבודה',
      2.0 => 'כשעתיים עבודה',
      _ => 'כ-${hours.toStringAsFixed(hours % 1 == 0 ? 0 : 1)} שעות עבודה',
    };

/// "אין משימות", "משימה אחת", "3 משימות".
String tasksLabel(int count) => switch (count) {
      0 => 'אין משימות',
      1 => 'משימה אחת',
      _ => '$count משימות',
    };
