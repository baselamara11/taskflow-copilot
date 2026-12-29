import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';

import '../logic/task_ai.dart';

/// Talks to Gemini through Firebase AI Logic. The model key stays on Google's
/// server and never reaches the app (NFR-6); the server accepts only requests
/// with a valid App Check token, so a copy of the public project settings is not
/// enough to use the team's quota.
class Gemini {
  const Gemini._();

  static const String model = 'gemini-3.5-flash-lite';

  /// The private App Check debug token from `ai.local.json` (see README).
  static const String _debugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');

  /// Null when this build has no token: the app then works with rules and templates only.
  static TaskAi? connect() => _debugToken.isEmpty ? null : const TaskAi(_ask);

  static Future<void>? _protection;

  /// Started with the first request, so an app without AI never loads App Check.
  static Future<void> _protect() async {
    try {
      await (_protection ??= _prepare());
    } catch (_) {
      _protection = null; // try again with the next request
      rethrow;
    }
  }

  static Future<void> _prepare() async {
    // Phones name the app in every AI request unless this is off, and Firebase can
    // then keep the texts in the project's log. The consent window promises less.
    await Firebase.app().setAutomaticDataCollectionEnabled(false);
    await FirebaseAppCheck.instance.activate(
      providerWeb: WebDebugProvider(debugToken: _debugToken),
      providerAndroid: const AndroidDebugProvider(debugToken: _debugToken),
      providerApple: const AppleDebugProvider(debugToken: _debugToken),
    );
  }

  static Future<String> _ask(AiAnswer answer, {required String rules, required String data}) async {
    await _protect();
    final response = await FirebaseAI.googleAI()
        .generativeModel(
          model: model,
          systemInstruction: Content.system(rules),
          generationConfig: GenerationConfig(
            responseMimeType: 'application/json',
            responseSchema: _schema(answer),
          ),
        )
        .generateContent([Content.text(data)]);
    return response.text ?? '';
  }

  static Schema _schema(AiAnswer answer) => switch (answer) {
        AiAnswer.classification => Schema.object(properties: {
            'tasks': Schema.array(
              items: Schema.object(
                properties: {
                  'id': Schema.integer(),
                  'reason': Schema.string(),
                  'category': Schema.enumString(enumValues: ['preparable', 'manual']),
                  'confidence': Schema.number(minimum: 0, maximum: 1),
                  'complexity': Schema.integer(minimum: 1, maximum: 5),
                  'hours': Schema.number(),
                },
                // The reason first: the model explains, and then decides.
                propertyOrdering: ['id', 'reason', 'category', 'confidence', 'complexity', 'hours'],
              ),
            ),
          }),
        AiAnswer.draft => Schema.object(
            properties: {
              'content': Schema.string(),
              'verify': Schema.array(items: Schema.string(), minItems: 1),
            },
            propertyOrdering: ['content', 'verify'],
          ),
      };
}
