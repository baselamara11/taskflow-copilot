/// Unified task model (PRD 11.1-11.2). Every item from every source is
/// converted into this one structure.
library;

import 'draft.dart';

export 'draft.dart';

/// The five task statuses of FR-15 (PRD 9.3, table 11.1 code values).
enum TaskStatus {
  detected('זוהה'),
  draftReady('טיוטה מוכנה'),
  manualRequired('דורש טיפול ידני'),
  awaitingApproval('ממתין לאישור'),
  completed('הושלם');

  const TaskStatus(this.label);

  /// Hebrew label shown in the UI.
  final String label;

  bool get isOpen => this != TaskStatus.completed;
}

/// Classification of FR-8: can it be prepared in advance, or must the user do it?
enum TaskCategory {
  preparable('ניתנת להכנה'),
  manual('דורשת טיפול ידני');

  const TaskCategory(this.label);
  final String label;
}

/// Where a task came from.
enum SourceType {
  manual('הוספה ידנית'),
  ical('לוח שנה (iCalendar)'),
  demo('נתוני הדגמה');

  const SourceType(this.label);
  final String label;
}

const Object _unset = Object();

class Task {
  Task({
    required this.id,
    required this.sourceId,
    required this.sourceType,
    required this.sourceName,
    required this.title,
    this.externalId,
    this.description = '',
    this.deadline,
    this.category,
    this.complexity = 3,
    this.estimatedHours = 2,
    this.status = TaskStatus.detected,
    this.confidence,
    this.reason,
    this.deadlineUpdated = false,
    this.needsReview = false,
    this.ruleBased = false,
    this.userOverride = false,
    this.draft,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : assert(complexity >= 1 && complexity <= 5),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? createdAt ?? DateTime.now();

  final String id;

  /// Id of the [Source] that supplied this task ('manual' for hand-made tasks).
  final String sourceId;
  final SourceType sourceType;

  /// Display name of the source, e.g. "לוח מערכת הלמידה".
  final String sourceName;

  /// Id of the item in the external system (iCalendar UID); used for de-duplication (FR-6).
  final String? externalId;

  final String title;
  final String description;

  /// Absolute moment of the deadline (PRD 9.2: stored as an absolute instant).
  /// Null when the source did not supply one ("ללא תאריך").
  final DateTime? deadline;

  /// Null until the task is classified.
  final TaskCategory? category;

  /// Complexity on a 1-5 scale (FR-9).
  final int complexity;

  /// Estimated working hours (FR-9).
  final double estimatedHours;

  final TaskStatus status;

  /// Classifier confidence, 0-1 (FR-10).
  final double? confidence;

  /// Short reason for the classification, up to 20 words (FR-8).
  final String? reason;

  /// True when the deadline changed in the source after the first import (FR-7, "עודכן").
  final bool deadlineUpdated;

  /// "לבדיקה": low confidence (< 0.6) or not enough text to classify (FR-10).
  final bool needsReview;

  /// Classified by the fixed keyword rules (PRD 11.4 fallback), not by the language model.
  final bool ruleBased;

  /// The user set the classification or estimates; sync never overrides them (FR-14).
  final bool userOverride;

  /// The prep output of this task, at most one (ERD 1:1).
  final Draft? draft;

  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isOpen => status.isOpen;

  bool isOverdue(DateTime now) => deadline != null && deadline!.isBefore(now);

  Task copyWith({
    String? title,
    String? description,
    Object? deadline = _unset,
    Object? externalId = _unset,
    Object? category = _unset,
    int? complexity,
    double? estimatedHours,
    TaskStatus? status,
    Object? confidence = _unset,
    Object? reason = _unset,
    bool? deadlineUpdated,
    bool? needsReview,
    bool? ruleBased,
    bool? userOverride,
    Object? draft = _unset,
    String? sourceName,
    DateTime? updatedAt,
  }) {
    return Task(
      id: id,
      sourceId: sourceId,
      sourceType: sourceType,
      sourceName: sourceName ?? this.sourceName,
      externalId: identical(externalId, _unset) ? this.externalId : externalId as String?,
      title: title ?? this.title,
      description: description ?? this.description,
      deadline: identical(deadline, _unset) ? this.deadline : deadline as DateTime?,
      category: identical(category, _unset) ? this.category : category as TaskCategory?,
      complexity: complexity ?? this.complexity,
      estimatedHours: estimatedHours ?? this.estimatedHours,
      status: status ?? this.status,
      confidence: identical(confidence, _unset) ? this.confidence : confidence as double?,
      reason: identical(reason, _unset) ? this.reason : reason as String?,
      deadlineUpdated: deadlineUpdated ?? this.deadlineUpdated,
      needsReview: needsReview ?? this.needsReview,
      ruleBased: ruleBased ?? this.ruleBased,
      userOverride: userOverride ?? this.userOverride,
      draft: identical(draft, _unset) ? this.draft : draft as Draft?,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourceId': sourceId,
        'sourceType': sourceType.name,
        'sourceName': sourceName,
        'externalId': externalId,
        'title': title,
        'description': description,
        'deadline': deadline?.toUtc().toIso8601String(),
        'category': category?.name,
        'complexity': complexity,
        'estimatedHours': estimatedHours,
        'status': status.name,
        'confidence': confidence,
        'reason': reason,
        'deadlineUpdated': deadlineUpdated,
        'needsReview': needsReview,
        'ruleBased': ruleBased,
        'userOverride': userOverride,
        'draft': draft?.toJson(),
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory Task.fromJson(Map<String, dynamic> json) {
    T byName<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);

    return Task(
      id: json['id'] as String,
      sourceId: json['sourceId'] as String? ?? 'manual',
      sourceType: byName(SourceType.values, json['sourceType'], SourceType.manual),
      sourceName: json['sourceName'] as String? ?? '',
      externalId: json['externalId'] as String?,
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      deadline: json['deadline'] == null ? null : DateTime.parse(json['deadline'] as String),
      category: json['category'] == null
          ? null
          : byName(TaskCategory.values, json['category'], TaskCategory.manual),
      complexity: ((json['complexity'] as num?)?.toInt() ?? 3).clamp(1, 5),
      estimatedHours: (json['estimatedHours'] as num?)?.toDouble() ?? 2,
      status: byName(TaskStatus.values, json['status'], TaskStatus.detected),
      confidence: (json['confidence'] as num?)?.toDouble(),
      reason: json['reason'] as String?,
      deadlineUpdated: json['deadlineUpdated'] as bool? ?? false,
      needsReview: json['needsReview'] as bool? ?? false,
      ruleBased: json['ruleBased'] as bool? ?? false,
      userOverride: json['userOverride'] as bool? ?? false,
      draft: json['draft'] == null ? null : Draft.fromJson((json['draft'] as Map).cast<String, dynamic>()),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    );
  }

  /// Creates a reasonably unique id without extra packages.
  static String newId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    _counter = (_counter + 1) % 100000;
    return 't${now.toRadixString(36)}${_counter.toRadixString(36)}';
  }

  static int _counter = 0;
}
