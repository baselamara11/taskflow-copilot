/// Field validation for the manual "new task" form (FR-4, US-11).
/// Each function returns a Hebrew error message, or null when the value is valid.
class TaskValidators {
  const TaskValidators._();

  static const int maxTitleLength = 120;
  static const int maxDescriptionLength = 2000;

  static String? title(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'יש להזין כותרת';
    if (v.length > maxTitleLength) return 'הכותרת ארוכה מדי (עד $maxTitleLength תווים)';
    return null;
  }

  static String? description(String? value) {
    if ((value ?? '').length > maxDescriptionLength) {
      return 'התיאור ארוך מדי (עד $maxDescriptionLength תווים)';
    }
    return null;
  }

  static String? deadline(DateTime? value, DateTime now) {
    if (value == null) return 'יש לבחור דד-ליין כדי לשמור';
    if (!value.isAfter(now)) return 'הדד-ליין כבר עבר — בחרו מועד עתידי';
    return null;
  }
}
