import 'package:intl/intl.dart';

import '../models/task.dart';

/// The sample calendar file has fixed dates, which would soon all be overdue.
/// This moves every date by the same number of days, so the first deadline is
/// always the day after [now]; times, gaps and texts stay as they are.
String shiftSampleCalendar(String ics, DateTime now) {
  final dates = RegExp(r'^((?:DTSTART|DTEND|DUE)[^:\r\n]*:)(\d{8})', multiLine: true);
  DateTime day(Match m) => DateTime.parse('${m.group(2)}T00Z'); // UTC, so every day is 24 hours

  final days = dates.allMatches(ics).map(day);
  if (days.isEmpty) return ics;
  final first = days.reduce((a, b) => a.isBefore(b) ? a : b);
  final shift = DateTime.utc(now.year, now.month, now.day + 1).difference(first);
  final format = DateFormat('yyyyMMdd');
  return ics.replaceAllMapped(dates, (m) => '${m.group(1)}${format.format(day(m).add(shift))}');
}

/// Sample tasks for demo mode (FR-25). Deadlines are relative to [now], so
/// the demo always shows a realistic mix of urgent, later and overdue tasks.
List<Task> buildDemoTasks(DateTime now) {
  Task t(String title, String description, Duration? fromNow) => Task(
        id: Task.newId(),
        sourceId: 'demo',
        sourceType: SourceType.demo,
        sourceName: SourceType.demo.label,
        title: title,
        description: description,
        deadline: fromNow == null ? null : now.add(fromNow),
      );

  return [
    t('מטלה 3 — מבני נתונים',
        'מימוש עץ AVL ב-Java. יש להגיש קובץ ZIP עם קוד ודוח של עד 3 עמודים, כולל ניתוח סיבוכיות.',
        const Duration(days: 2)),
    t('דוח מעבדה בפיזיקה', 'דוח על ניסוי המטוטלת: מטרה, מהלך, תוצאות, ניתוח שגיאות ומסקנות.',
        const Duration(days: 5)),
    t('הכנה לבוחן אמצע — אלגוריתמים', 'בוחן בכיתה על פרקים 1-4, חומר סגור.', const Duration(days: 9)),
    t('סיכום מאמר — אינטראקציית אדם-מחשב', 'סיכום של עמוד אחד למאמר מאתר הקורס, כולל שתי שאלות לדיון.',
        const Duration(hours: 30)),
    t('פגישת הנחיה עם המרצה', 'פגישה בזום על התקדמות הפרויקט.', const Duration(hours: 20)),
    t('מצגת קבוצתית — אבטחת מידע', 'מצגת של 10 דקות על מתקפת פישינג: רקע, מהלך ודרכי הגנה.',
        const Duration(days: 12)),
    t('מייל למרצה — בקשת הארכה', 'לשלוח מייל עם בקשה להארכה במטלה 4 ולצרף אישור מילואים.',
        const Duration(hours: 6)),
    t('תרגיל בית 4 — הסתברות', 'פתרון 6 שאלות מחוברת התרגילים.', const Duration(days: -1)),
    t('לקרוא פרק 7 בספר הקורס', '', null),
  ];
}
