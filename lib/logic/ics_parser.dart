/// Minimal iCalendar (RFC 5545) reader for FR-3. It reads the parts a task
/// needs — UID, SUMMARY, DESCRIPTION and the due moment — from VEVENT and
/// VTODO components, including folded lines and escaped text.
library;

class IcsFormatException implements Exception {
  IcsFormatException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// One calendar entry, before it becomes a [Task].
class IcsItem {
  const IcsItem({
    required this.uid,
    required this.summary,
    this.description = '',
    this.due,
  });

  final String uid;
  final String summary;
  final String description;

  /// Deadline: DUE for VTODO, DTSTART for VEVENT (an assignment "due" event
  /// exported by a learning system starts at the deadline). Null if missing.
  final DateTime? due;
}

class IcsParser {
  const IcsParser._();

  /// Parses an .ics document. Throws [IcsFormatException] when the text is not
  /// an iCalendar file (PRD 9.2: "הקובץ לא תקין — נדרש קובץ .ics").
  static List<IcsItem> parse(String text) {
    final lines = _unfold(text);
    if (!lines.any((l) => l.toUpperCase() == 'BEGIN:VCALENDAR')) {
      throw IcsFormatException('הקובץ לא תקין — נדרש קובץ לוח שנה ‎.ics');
    }

    final items = <IcsItem>[];
    Map<String, _Prop>? current;
    var depth = 0; // nesting inside the component (e.g. VALARM)

    for (final line in lines) {
      final upper = line.toUpperCase();
      if (upper == 'BEGIN:VEVENT' || upper == 'BEGIN:VTODO') {
        current = {};
        depth = 0;
        continue;
      }
      if (current == null) continue;
      if (upper.startsWith('BEGIN:')) {
        depth++;
        continue;
      }
      if (upper.startsWith('END:')) {
        if (depth > 0) {
          depth--;
          continue;
        }
        final item = _toItem(current, upper == 'END:VTODO');
        if (item != null) items.add(item);
        current = null;
        continue;
      }
      if (depth > 0) continue;
      final prop = _Prop.parse(line);
      if (prop != null) current.putIfAbsent(prop.name, () => prop);
    }
    return items;
  }

  static IcsItem? _toItem(Map<String, _Prop> p, bool isTodo) {
    final summary = _unescape(p['SUMMARY']?.value ?? '').trim();
    if (summary.isEmpty) return null;
    final dueProp = isTodo ? (p['DUE'] ?? p['DTSTART']) : (p['DTSTART'] ?? p['DUE']);
    final uid = p['UID']?.value.trim();
    final due = dueProp == null ? null : parseDate(dueProp.value, dueProp.params);
    return IcsItem(
      // Without a UID, title + time is the most stable identity we have.
      uid: (uid == null || uid.isEmpty) ? '$summary|${due?.toIso8601String()}' : uid,
      summary: summary,
      description: _unescape(p['DESCRIPTION']?.value ?? '').trim(),
      due: due,
    );
  }

  /// RFC 5545 3.1: a line starting with a space or tab continues the previous one.
  static List<String> _unfold(String text) {
    final raw = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final out = <String>[];
    for (final line in raw) {
      if ((line.startsWith(' ') || line.startsWith('\t')) && out.isNotEmpty) {
        out[out.length - 1] += line.substring(1);
      } else if (line.trim().isNotEmpty) {
        out.add(line.trimRight());
      }
    }
    return out;
  }

  /// RFC 5545 3.3.11 text escaping.
  static String _unescape(String v) {
    final b = StringBuffer();
    for (var i = 0; i < v.length; i++) {
      final c = v[i];
      if (c == r'\' && i + 1 < v.length) {
        final n = v[++i];
        b.write(switch (n) { 'n' || 'N' => '\n', _ => n });
      } else {
        b.write(c);
      }
    }
    return b.toString();
  }

  /// Reads DATE and DATE-TIME values:
  /// `20261215T235900Z` (UTC), `20261215T235900` (local / TZID), `20261215` (all day -> 23:59 local).
  static DateTime? parseDate(String value, Map<String, String> params) {
    final v = value.trim();
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$').firstMatch(v);
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i) ?? '0');
    final (y, mo, d) = (g(1), g(2), g(3));
    if (m.group(4) == null || params['VALUE']?.toUpperCase() == 'DATE') {
      return DateTime(y, mo, d, 23, 59); // all-day item: end of that day
    }
    if (m.group(7) == 'Z') return DateTime.utc(y, mo, d, g(4), g(5), g(6));
    // Floating time or TZID: read as the device's local time.
    return DateTime(y, mo, d, g(4), g(5), g(6));
  }
}

class _Prop {
  _Prop(this.name, this.params, this.value);

  final String name;
  final Map<String, String> params;
  final String value;

  /// `NAME;PARAM=x;PARAM2=y:value` — the value may itself contain ':'.
  static _Prop? parse(String line) {
    var inQuotes = false;
    var colon = -1;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') inQuotes = !inQuotes;
      if (c == ':' && !inQuotes) {
        colon = i;
        break;
      }
    }
    if (colon <= 0) return null;
    final head = line.substring(0, colon).split(';');
    final params = <String, String>{};
    for (final p in head.skip(1)) {
      final eq = p.indexOf('=');
      if (eq > 0) params[p.substring(0, eq).toUpperCase()] = p.substring(eq + 1).replaceAll('"', '');
    }
    return _Prop(head.first.toUpperCase(), params, line.substring(colon + 1));
  }
}
