/// A connected task source (PRD 11.1 "Source").
enum SourceKind {
  icsFile('קובץ לוח שנה'),
  icsLink('קישור מנוי ללוח שנה');

  const SourceKind(this.label);
  final String label;
}

class Source {
  Source({
    required this.id,
    required this.kind,
    required this.name,
    this.url,
    this.lastSyncAt,
    this.lastError,
    this.itemCount = 0,
  });

  final String id;
  final SourceKind kind;
  final String name;

  /// Subscription link (only for [SourceKind.icsLink]).
  final String? url;

  /// Last successful sync / import.
  final DateTime? lastSyncAt;

  /// Message of the last failed sync; null when the source is healthy.
  final String? lastError;
  final int itemCount;

  bool get hasError => lastError != null;

  Source copyWith({String? name, DateTime? lastSyncAt, Object? lastError = _keep, int? itemCount}) => Source(
        id: id,
        kind: kind,
        name: name ?? this.name,
        url: url,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        lastError: identical(lastError, _keep) ? this.lastError : lastError as String?,
        itemCount: itemCount ?? this.itemCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'name': name,
        'url': url,
        'lastSyncAt': lastSyncAt?.toUtc().toIso8601String(),
        'lastError': lastError,
        'itemCount': itemCount,
      };

  factory Source.fromJson(Map<String, dynamic> j) => Source(
        id: j['id'] as String,
        kind: SourceKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => SourceKind.icsFile),
        name: j['name'] as String? ?? '',
        url: j['url'] as String?,
        lastSyncAt: j['lastSyncAt'] == null ? null : DateTime.parse(j['lastSyncAt'] as String),
        lastError: j['lastError'] as String?,
        itemCount: (j['itemCount'] as num?)?.toInt() ?? 0,
      );
}

const Object _keep = Object();
