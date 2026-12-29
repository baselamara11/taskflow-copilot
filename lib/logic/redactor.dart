/// Hides personal details in task text before it goes to the AI (NFR-7), and
/// puts them back into the answer on the device.
///
/// Links, emails, phone and ID numbers are recognised by their form. A name is
/// recognised only after a title or a role ("ד"ר כהן", "מרצה: יוסי לוי"), so the
/// user is also asked not to write personal details in tasks.
class Redactor {
  /// "[שם 1]" -> the original text.
  final Map<String, String> _originals = {};

  static final RegExp _links = RegExp(r'(?:https?://|webcal://|www\.)\S*[^\s.,;:!?)]', caseSensitive: false);
  static final RegExp _emails = RegExp(r'\w[\w.+-]*@[\w-]+(?:\.[\w-]+)+');
  static final RegExp _phones = RegExp(
    r'(?<![\d.])(?:(?:\+|00)972[- ]?0?|0)(?:[57]\d|[23489])[- ]?(?:\d{3}[- ]?\d{4}|\d{2}[- ]\d{2}[- ]\d{3})(?!\d)'
    r'|(?<![\d.])\+\d{1,3}(?:[- ]?\d{2,4}){2,4}(?!\d)',
  );
  static final RegExp _ids = RegExp(r'(?<![\d.-])\d{9}(?![\d-])');

  static const String _word = r"[א-ת][א-ת'׳-]+";

  /// Common words after a name that are not a family name.
  static const String _afterName = 'על|עם|את|של|אל|לגבי|בנושא|בעניין|בשעה|ביום|בזום|בכיתה|במייל|כדי|לפני|אחרי|'
      'עד|לא|או|גם|כי|אם|יש|הוא|היא|ביקש|ביקשה|בקשה|בקשת|לבקש|לשלוח|לקבל';

  static final RegExp _hebrewNames = RegExp(
    r'''(?:(?<![א-ת])(?:[ולמבשהכ]?(?:ד["״]ר|דר['׳]|פרופ['׳]|פרופסור|גב['׳]|גברת)|[ולמ]?מר)'''
    r'|(?:מרצה|מנחה|מתרגלת?|איש קשר|אשת קשר|שם) *:) +'
    '($_word(?: +(?!(?:$_afterName)(?![א-ת]))$_word)?)', // spaces only: a name does not go on in the next line
  );
  static final RegExp _latinNames = RegExp(
    r"(?<![A-Za-z])(?:Dr|Prof|Professor|Mr|Mrs|Ms)\.? +([A-Z][\w'-]+(?: +[A-Z][\w'-]+)?)",
  );

  /// [text] with a numbered mark in place of every personal detail.
  /// The same detail always gets the same mark.
  String hide(String text) {
    var t = text
        .replaceAllMapped(_links, (m) => _mark('קישור', m[0]!))
        .replaceAllMapped(_emails, (m) => _mark('מייל', m[0]!))
        .replaceAllMapped(_phones, (m) => _mark('טלפון', m[0]!))
        .replaceAllMapped(_ids, (m) => _mark('מספר מזהה', m[0]!));
    for (final names in [_hebrewNames, _latinNames]) {
      t = t.replaceAllMapped(names, (m) {
        final title = m[0]!.substring(0, m[0]!.length - m[1]!.length);
        return '$title${_mark('שם', m[1]!)}';
      });
    }
    // A name that is already known is hidden without its title too.
    for (final MapEntry(key: mark, value: name) in _originals.entries) {
      if (mark.startsWith('[שם')) {
        t = t.replaceAll(RegExp('(?<![א-תA-Za-z])${RegExp.escape(name)}(?![א-תA-Za-z])'), mark);
      }
    }
    return t;
  }

  /// Puts the original details back.
  String restore(String text) {
    for (final MapEntry(key: mark, value: original) in _originals.entries) {
      text = text.replaceAll(mark, original);
    }
    return text;
  }

  String _mark(String kind, String original) {
    for (final MapEntry(key: mark, value: known) in _originals.entries) {
      if (known == original) return mark;
    }
    final mark = '[$kind ${_originals.length + 1}]';
    _originals[mark] = original;
    return mark;
  }
}
