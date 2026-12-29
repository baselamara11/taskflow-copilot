import 'dart:async';

import 'package:intl/intl.dart';

import '../models/task.dart';

class DraftGenerationException implements Exception {
  DraftGenerationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Builds prep outputs (FR-11) with explicit points to verify (FR-12).
///
/// This class builds them from templates on the device. With the AI turned on,
/// the language model writes them instead (see TaskAi) under the same rules:
/// * academic work gets an outline, a requirements summary or a checklist —
///   never a full solution (PRD 7.4);
/// * every output has at least one point to verify.
class DraftGenerator {
  const DraftGenerator({this.latency = const Duration(milliseconds: 500)});

  /// Simulated processing time, so the UI shows its progress state (NFR-2).
  final Duration latency;

  /// NFR-17: give up after 30 seconds with a clear message.
  static const Duration timeout = Duration(seconds: 30);

  static final DateFormat _date = DateFormat('dd.MM.yyyy HH:mm');

  static const List<String> _academicStems = [
    'מטלה', 'מטלת', 'תרגיל', 'עבודה', 'פרויקט', 'דוח', 'דו"ח', 'סמינר', 'הצעת', 'מאמר',
    'assignment', 'homework', 'project', 'essay', 'report', 'paper',
  ];
  /// An exam that is written at home is coursework too. "מבחינה" (in terms of) is not an exam.
  static final RegExp _exam = RegExp(
    r'(?<![א-ת])[ובהכלש]{0,2}(?:מבחן|בחינ[הת]|בוחן)|\b(?:exams?|quiz|midterm)\b',
    caseSensitive: false,
  );
  static const List<String> _messageStems = ['מייל', 'מכתב', 'תשובה', 'email', 'reply', 'letter'];

  static bool _has(Task t, List<String> stems) {
    final text = '${t.title} ${t.description}'.toLowerCase();
    return stems.any(text.contains);
  }

  static bool isAcademic(Task task) =>
      (_has(task, _academicStems) || _exam.hasMatch('${task.title} ${task.description}')) &&
      !_has(task, _messageStems);

  /// PRD 7.4: no full draft for academic work.
  static List<DraftKind> allowedKinds(Task task) => isAcademic(task)
      ? const [DraftKind.outline, DraftKind.summary, DraftKind.checklist]
      : DraftKind.values;

  static DraftKind defaultKind(Task task) {
    if (_has(task, _messageStems)) return DraftKind.draft;
    if (isAcademic(task)) return DraftKind.outline;
    if (_has(task, const ['סיכום', 'summary'])) return DraftKind.summary;
    if (_has(task, const ['מצגת', 'presentation', 'slides'])) return DraftKind.outline;
    return DraftKind.checklist;
  }

  /// Async generation as the UI uses it: progress, timeout and a clear failure.
  Future<Draft> generate(Task task, DraftKind kind) async {
    try {
      return await Future<Draft>.delayed(latency, () => build(task, kind)).timeout(timeout);
    } on TimeoutException {
      throw DraftGenerationException('לא הצלחנו להכין טיוטה כרגע — נסו שוב, או עברו לטיפול ידני');
    }
  }

  static void ensureAllowed(Task task, DraftKind kind) {
    if (!allowedKinds(task).contains(kind)) {
      throw DraftGenerationException('למטלות אקדמיות מכינים שלד, סיכום דרישות או רשימת בדיקה בלבד');
    }
  }

  /// Builds the output synchronously from the task text.
  static Draft build(Task task, DraftKind kind) {
    ensureAllowed(task, kind);
    final reqs = requirements(task.description);
    final deadline = _deadline(task);

    final content = switch (kind) {
      DraftKind.outline => _outline(task, reqs),
      DraftKind.summary => _summary(task, reqs, deadline),
      DraftKind.checklist => _checklist(task, reqs, deadline),
      DraftKind.draft => _message(task),
    };

    return Draft(kind: kind, content: content, verifyPoints: verifyPoints(task, kind));
  }

  static String _deadline(Task task) =>
      task.deadline == null ? 'לא נקבע' : _date.format(task.deadline!.toLocal());

  /// Whether the task has no draft, or only the automatic one that nobody has
  /// worked on yet, so that a new classification may replace it.
  static bool isUntouched(Task task) {
    final draft = task.draft;
    if (draft == null) return true;
    final kind = defaultKind(task);
    return draft.kind == kind &&
        !draft.approved &&
        !draft.verified.contains(true) &&
        draft.content == build(task, kind).content;
  }

  /// Splits the description into short requirement phrases.
  static List<String> requirements(String description) => description
      .split(RegExp(r'[.\n;:]|,\s*(?=כולל|ו|יש)'))
      .map((s) => s.trim())
      .where((s) => s.length >= 3)
      .take(8)
      .toList();

  static bool _isPresentation(Task t) => _has(t, const ['מצגת', 'presentation', 'slides']);

  static String _outline(Task task, List<String> reqs) {
    final b = StringBuffer('שלד: ${task.title}\n\n');
    if (_isPresentation(task)) {
      b.writeln('שקף 1 — פתיחה: הנושא ומה נלמד היום');
      var n = 2;
      for (final r in reqs) {
        b.writeln('שקף ${n++} — $r');
      }
      b.writeln('שקף $n — סיכום ושאלות');
      return b.toString().trimRight();
    }
    b
      ..writeln('1. מבוא')
      ..writeln('   • מה נדרש: ${reqs.isNotEmpty ? reqs.first : task.title}')
      ..writeln('   • מטרה ותוצר סופי')
      ..writeln('2. גוף העבודה');
    final body = reqs.length > 1 ? reqs.skip(1) : const ['פירוט השלבים העיקריים'];
    for (final r in body) {
      b.writeln('   • $r');
    }
    b
      ..writeln('3. בדיקות')
      ..writeln('   • בדקו שכל דרישה בסעיף 1-2 מכוסה')
      ..writeln('4. סיכום ומסקנות');
    return b.toString().trimRight();
  }

  static String _summary(Task task, List<String> reqs, String deadline) {
    final b = StringBuffer('סיכום דרישות: ${task.title}\n\n');
    if (reqs.isEmpty) {
      b.writeln('• לא נמצא תיאור מפורט — בדקו את הדרישות במקור');
    } else {
      for (final r in reqs) {
        b.writeln('• $r');
      }
    }
    b
      ..writeln()
      ..writeln('מועד: $deadline')
      ..writeln('היקף משוער: ${task.estimatedHours.toStringAsFixed(task.estimatedHours % 1 == 0 ? 0 : 1)} שעות · מורכבות ${task.complexity}/5');
    return b.toString().trimRight();
  }

  static String _checklist(Task task, List<String> reqs, String deadline) {
    final b = StringBuffer('רשימת בדיקה: ${task.title}\n\n');
    for (final r in reqs) {
      b.writeln('☐ $r');
    }
    b
      ..writeln('☐ לבדוק את פורמט ההגשה הנדרש')
      ..writeln('☐ לעבור על הכל לפני ההגשה')
      ..writeln('☐ להגיש עד $deadline');
    return b.toString().trimRight();
  }

  static String _message(Task task) {
    final body = task.description.isEmpty ? '[פרטו כאן את הבקשה]' : task.description;
    return 'שלום רב,\n\n'
        'אני פונה בנושא: ${task.title}.\n'
        '$body\n\n'
        'אשמח לתשובתך.\n'
        'תודה מראש,\n'
        '[שם מלא]';
  }

  /// What the user always has to check, whoever wrote the output (FR-12).
  static List<String> verifyPoints(Task task, DraftKind kind) {
    final points = <String>['מועד ההגשה (${_deadline(task)}) — ודאו מול המקור או הסילבוס'];
    final numbers = RegExp(r'\d+(?:[.,-]\d+)?').allMatches(task.description).map((m) => m.group(0)!).toSet();
    if (numbers.isNotEmpty) {
      points.add('הנתונים המספריים (${numbers.take(4).join(', ')}) — ודאו שהועתקו נכון');
    }
    if (kind == DraftKind.draft) {
      points
        ..add('שם הנמען ופרטי הפנייה')
        ..add('ניסוח הבקשה — שהוא משקף בדיוק את מה שאתם צריכים');
    } else if (isAcademic(task)) {
      points.add('פורמט קובץ ההגשה ומגבלות ההיקף');
    }
    if (task.description.trim().isEmpty) {
      points.add('לא היה תיאור למשימה — השלימו את הדרישות מהמקור');
    }
    return points;
  }
}
