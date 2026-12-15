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
