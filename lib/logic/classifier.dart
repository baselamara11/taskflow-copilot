import 'dart:math';

import '../models/task.dart';

/// Output of the classifier (PRD 11.4, "what it returns").
class ClassificationResult {
  const ClassificationResult({
    required this.category,
    required this.complexity,
    required this.estimatedHours,
    required this.confidence,
    required this.reason,
    required this.needsReview,
  });

  /// Applies the limits that hold whoever classified the task: without a
  /// description at most 0.55 sure (PRD 9.2), below 0.6 "manual" and "to check"
  /// (FR-10), and a reason of up to 20 words (FR-8).
  factory ClassificationResult.checked({
    required TaskCategory category,
    required int complexity,
    required double estimatedHours,
    required double confidence,
    required String reason,
    required bool hasDescription,
  }) {
    final limit = hasDescription ? 1.0 : RuleBasedClassifier.titleOnlyConfidence;
    final sure = (min(confidence, limit) * 100).round() / 100; // compared as it is shown
    final unsure = sure < RuleBasedClassifier.reviewThreshold;
    return ClassificationResult(
      category: unsure ? TaskCategory.manual : category,
      complexity: complexity,
      estimatedHours: estimatedHours,
      confidence: sure,
      reason: RuleBasedClassifier.limitWords(reason, 20),
      needsReview: unsure,
    );
  }

  final TaskCategory category;
  final int complexity;
  final double estimatedHours;
  final double confidence;
  final String reason;
  final bool needsReview;
}

/// Classifies a task at once, on the device. The language model needs time and a
/// connection, so it comes after this and refines the result (see TaskAi).
abstract class TaskClassifier {
  ClassificationResult classify(String title, String description);
}

class _Rule {
  const _Rule(this.stem, this.category, this.complexity);

  /// Matched as a substring, so a stem like "פגיש" covers פגישה / פגישת.
  final String stem;
  final TaskCategory category;
  final int complexity;
}

/// Keyword rules of PRD 11.4 ("when the AI is unavailable: classify by fixed rules").
/// FR-8 category, FR-9 complexity + hours, FR-10 confidence with the 0.6 threshold.
class RuleBasedClassifier implements TaskClassifier {
  const RuleBasedClassifier();

  static const double reviewThreshold = 0.6;
  static const double titleOnlyConfidence = 0.55;

  static const TaskCategory _p = TaskCategory.preparable;
  static const TaskCategory _m = TaskCategory.manual;

  static const List<_Rule> _rules = [
    // Can be prepared in advance: written work, summaries, messages.
    _Rule('פרויקט', _p, 5), _Rule('סמינריונ', _p, 5), _Rule('project', _p, 5),
    _Rule('מטלה', _p, 4), _Rule('מטלת', _p, 4), _Rule('עבודה', _p, 4), _Rule('עבודה סמינריונ', _p, 5),
    _Rule('דוח', _p, 4), _Rule('דו"ח', _p, 4),
    _Rule('הצעת', _p, 4), _Rule('מצגת', _p, 3), _Rule('assignment', _p, 4), _Rule('report', _p, 4),
    _Rule('proposal', _p, 4), _Rule('slides', _p, 3), _Rule('presentation', _p, 3),
    _Rule('תרגיל', _p, 3), _Rule('סיכום', _p, 3), _Rule('מאמר', _p, 3), _Rule('מסמך', _p, 3),
    _Rule('homework', _p, 3), _Rule('summary', _p, 3), _Rule('essay', _p, 4), _Rule('document', _p, 3),
    _Rule('מייל', _p, 1), _Rule('מכתב', _p, 1), _Rule('תשובה', _p, 1), _Rule('email', _p, 1),
    _Rule('reply', _p, 1), _Rule('draft', _p, 2), _Rule('טיוטה', _p, 2), _Rule('הכנה ל', _p, 3),
    // Must be done by the user in person.
    _Rule('מבחן', _m, 4), _Rule('בחינ', _m, 4), _Rule('exam', _m, 4),
    _Rule('בוחן', _m, 2), _Rule('שאלון', _m, 2), _Rule('quiz', _m, 2), _Rule('test', _m, 2),
    _Rule('פגיש', _m, 1), _Rule('ראיון', _m, 1), _Rule('meeting', _m, 1), _Rule('interview', _m, 1),
    _Rule('מעבד', _m, 2), _Rule('lab', _m, 2), _Rule('נוכחות', _m, 1), _Rule('attendance', _m, 1),
    _Rule('לקרוא', _m, 2), _Rule('קריאה', _m, 2), _Rule('reading', _m, 2),
  ];

  /// Hours per complexity level (FR-9 estimate). Level 4 is the example of PRD 8.1.
  static const Map<int, double> hoursFor = {1: 1, 2: 2, 3: 3, 4: 6, 5: 10};

  @override
  ClassificationResult classify(String title, String description) {
    final t = title.toLowerCase();
    final d = description.toLowerCase();
    final described = hasDescription(description);

    var prepScore = 0, manualScore = 0;
    final prepHits = <String>[], manualHits = <String>[];
    _Rule? kind;
    var kindAt = t.length;
    for (final r in _rules) {
      final at = t.indexOf(r.stem);
      final inTitle = at >= 0;
      final inDesc = d.contains(r.stem);
      if (!inTitle && !inDesc) continue;
      final weight = (inTitle ? 2 : 0) + (inDesc ? 1 : 0);
      if (r.category == _p) {
        prepScore += weight;
        prepHits.add(r.stem);
      } else {
        manualScore += weight;
        manualHits.add(r.stem);
      }
      if (inTitle && (at < kindAt || (at == kindAt && r.stem.length > kind!.stem.length))) {
        kind = r;
        kindAt = at;
      }
    }

    // The first known word of the title says what the task is: an email about an
    // assignment is still an email. Without one it is most likely a small errand.
    var complexity = kind?.complexity ?? 2;
    if (description.length > 300) complexity = min(5, complexity + 1);
    final hours = hoursFor[complexity]!;

    if (prepScore == 0 && manualScore == 0) {
      return ClassificationResult(
        category: _m,
        complexity: complexity,
        estimatedHours: hours,
        confidence: 0.4,
        reason: 'לא זוהו מילות מפתח מוכרות — כדאי לבדוק ולסווג ידנית',
        needsReview: true,
      );
    }

    final preparable = prepScore > manualScore;
    final margin = (prepScore - manualScore).abs();
    var confidence = 0.55 + 0.1 * min(margin, 3) + (described ? 0.1 : 0);
    // PRD 9.2: a task without a description is classified by its title only,
    // with low confidence -> always below the 0.6 threshold.
    if (!described) confidence = min(confidence, titleOnlyConfidence);
    confidence = (confidence.clamp(0.0, 0.95) * 100).round() / 100;

    // FR-10: below 0.6 -> "לבדיקה" and manual.
    final lowConfidence = confidence < reviewThreshold;
    final category = (preparable && !lowConfidence) ? _p : _m;
    final hits = (preparable ? prepHits : manualHits).take(2).map((s) => '"$s"').join(', ');
    final reason = lowConfidence
        ? 'מעט מידע ($hits) — הסיווג לא ודאי, כדאי לבדוק'
        : preparable
            ? 'זוהו $hits — אפשר להכין נקודת פתיחה מראש'
            : 'זוהו $hits — דורש נוכחות או עבודה אישית';

    return ClassificationResult(
      category: category,
      complexity: complexity,
      estimatedHours: hours,
      confidence: confidence,
      reason: limitWords(reason, 20),
      needsReview: lowConfidence || !described,
    );
  }

  /// Whether there is enough text besides the title to classify by.
  static bool hasDescription(String description) => description.trim().length >= 10;

  /// FR-8: the reason is at most [maxWords] words.
  static String limitWords(String text, int maxWords) {
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return words.length <= maxWords ? text : '${words.take(maxWords).join(' ')}…';
  }
}
