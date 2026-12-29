import 'package:flutter/material.dart';

import '../state/ai_controller.dart';
import 'auth_gate.dart';

/// S8 — account, privacy and the AI switch. Language, reminder levels and quiet hours
/// (FR-20, FR-26) arrive together with the reminder engine in a later sprint.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SessionScope.of(context);
    final session = scope.session;
    final ai = AiScope.maybeOf(context);

    return Scaffold(
      appBar: AppBar(title: const Text('הגדרות')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: Icon(session.isDemo ? Icons.science_outlined : Icons.account_circle_outlined),
              title: Text(session.isDemo ? 'מצב הדגמה' : 'מחובר/ת'),
              subtitle: Text(
                session.isDemo ? 'הנתונים נשמרים במכשיר הזה בלבד' : session.email ?? '',
                textDirection: session.isDemo ? null : TextDirection.ltr,
                textAlign: TextAlign.start,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Card(
            child: ListTile(
              leading: Icon(Icons.privacy_tip_outlined),
              title: Text('פרטיות'),
              subtitle: Text(
                'כל משתמש רואה רק את המשימות שלו. האפליקציה קוראת מהמקורות בלבד, '
                'ולא שומרת סיסמאות של מערכות אחרות.',
              ),
            ),
          ),
          if (ai != null) ...[const SizedBox(height: 12), _AiCard(ai: ai)],
          const SizedBox(height: 24),
          OutlinedButton.icon(
            key: const Key('signOut'),
            onPressed: scope.signOut,
            icon: const Icon(Icons.logout),
            label: Text(session.isDemo ? 'יציאה ממצב הדגמה' : 'התנתקות'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          ),
        ],
      ),
    );
  }
}

/// Turns the AI on and off. Nothing is sent before the user agreed (NFR-7).
class _AiCard extends StatelessWidget {
  const _AiCard({required this.ai});

  final AiController ai;

  Future<void> _turnOn(BuildContext context) async {
    final agreed = await showDialog<bool>(context: context, builder: (_) => const _AiConsent());
    if (agreed ?? false) await ai.setEnabled(true);
  }

  @override
  Widget build(BuildContext context) {
    final String state;
    if (!ai.available) {
      state = 'לא מוגדר בגרסה הזו. הסיווג והטיוטות נעשים במכשיר, לפי כללים ותבניות.';
    } else if (ai.enabled) {
      state = 'פעיל, דרך Gemini של Google. נשארו להיום ${ai.draftsLeft} מתוך ${AiController.dailyDrafts} טיוטות.';
    } else {
      state = 'כבוי. הסיווג והטיוטות נעשים במכשיר, ושום טקסט לא נשלח.';
    }
    return Card(
      child: SwitchListTile(
        key: const Key('aiSwitch'),
        secondary: const Icon(Icons.auto_awesome_outlined),
        title: const Text('סיווג וטיוטות עם AI'),
        subtitle: Text(state),
        value: ai.enabled,
        onChanged: !ai.available ? null : (on) => on ? _turnOn(context) : ai.setEnabled(false),
      ),
    );
  }
}

/// What is sent, to whom, and what can happen to it.
class _AiConsent extends StatelessWidget {
  const _AiConsent();

  static const _points = [
    'הכותרת, התיאור והמועד של המשימות הפתוחות יישלחו ל-Gemini, מודל השפה של Google.',
    'לפני השליחה מוסרים מיילים, מספרי טלפון ותעודת זהות, קישורים, ושמות שכתובים אחרי תואר או תפקיד. '
        'שמות אחרים לא תמיד מזוהים.',
    'Google עשויה להשתמש בטקסט כדי לשפר את המוצרים שלה, ואנשים מטעמה עשויים לקרוא אותו. '
        'אל תכתבו במשימות מידע אישי או סודי.',
    'ה-AI עלול לטעות. בדקו כל סיווג וכל טיוטה.',
    'השירות מיועד לבני 18 ומעלה. אפשר לכבות אותו כאן בכל רגע.',
  ];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('להפעיל סיווג וטיוטות עם AI?'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final point in _points)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [const Text('•  '), Expanded(child: Text(point))],
              ),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('ביטול')),
        FilledButton(
          key: const Key('aiAgree'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('הסכמה והפעלה'),
        ),
      ],
    );
  }
}
