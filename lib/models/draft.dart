/// Prep output kinds of FR-11 (table 11.1 "DraftKind").
enum DraftKind {
  draft('טיוטה'),
  summary('סיכום'),
  outline('שלד פתרון'),
  checklist('רשימת בדיקה');

  const DraftKind(this.label);
  final String label;
}

/// A prep output waiting for the user's review (PRD 11.1 "Draft").
class Draft {
  Draft({
    required this.kind,
    required this.content,
    required this.verifyPoints,
    List<bool>? verified,
    this.approved = false,
    this.byAi = false,
    DateTime? generatedAt,
  })  : verified = verified ?? List.filled(verifyPoints.length, false),
        generatedAt = generatedAt ?? DateTime.now();

  final DraftKind kind;
  final String content;

  /// FR-12: points the user must check by hand before using the output.
  final List<String> verifyPoints;

  /// Which verify points the user ticked.
  final List<bool> verified;

  /// True once the user approved it; until then it shows "טיוטה — טרם אושרה".
  final bool approved;

  /// Written by the language model; otherwise built from a template on the device.
  final bool byAi;
  final DateTime generatedAt;

  Draft copyWith({String? content, List<bool>? verified, bool? approved}) => Draft(
        kind: kind,
        content: content ?? this.content,
        verifyPoints: verifyPoints,
        verified: verified ?? this.verified,
        approved: approved ?? this.approved,
        byAi: byAi,
        generatedAt: generatedAt,
      );

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'content': content,
        'verifyPoints': verifyPoints,
        'verified': verified,
        'approved': approved,
        'byAi': byAi,
        'generatedAt': generatedAt.toUtc().toIso8601String(),
      };

  factory Draft.fromJson(Map<String, dynamic> j) {
    final points = (j['verifyPoints'] as List? ?? const []).cast<String>();
    final verified = (j['verified'] as List? ?? const []).cast<bool>();
    return Draft(
      kind: DraftKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => DraftKind.outline),
      content: j['content'] as String? ?? '',
      verifyPoints: points,
      verified: verified.length == points.length ? verified : null,
      approved: j['approved'] as bool? ?? false,
      byAi: j['byAi'] as bool? ?? false,
      generatedAt: DateTime.tryParse(j['generatedAt'] as String? ?? ''),
    );
  }
}
