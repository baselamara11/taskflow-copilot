import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logic/draft_generator.dart';
import '../logic/task_ai.dart';
import '../models/task.dart';
import 'task_store.dart';

/// Decides when the AI is used (FR-8 – FR-13, PRD 11.4).
///
/// It is off until the user agrees. The rules on the device classify every new
/// task at once; when the AI is on, those tasks are also sent to it in the
/// background and its answer replaces the temporary classification. Without an
/// answer the rules' classification stays until the next sync.
class AiController extends ChangeNotifier {
  AiController({
    required this._prefs,
    required this._tasks,
    required String user,
    this._ai,
    this._clock = DateTime.now,
  })  : _agreedKey = 'ai_agreed_$user',
        _draftsKey = 'ai_drafts_$user' {
    _tasks.addListener(classifyWaiting);
  }

  /// PRD 11.4: prep outputs by the AI for one user in one day.
  static const int dailyDrafts = 30;

  final SharedPreferences _prefs;
  final TaskStore _tasks;
  final TaskAi? _ai;
  final DateTime Function() _clock;
  final String _agreedKey;
  final String _draftsKey;

  /// The texts that were sent, so the same text is not sent again until the next sync.
  final Set<(String, String, String)> _sent = {};

  static (String, String, String) _text(Task t) => (t.id, t.title, t.description);

  /// Tasks whose draft is open on the screen: an answer must not take it away.
  final Set<String> _held = {};

  int _classifying = 0;
  bool _disposed = false;

  /// False when this build has no AI set up (see README).
  bool get available => _ai != null;

  /// On only after the user agreed to what is sent and where.
  bool get enabled => available && (_prefs.getBool(_agreedKey) ?? false);

  /// How many tasks the AI is classifying right now.
  int get classifying => _classifying;

  /// Classified by the rules only for now; the AI has not answered yet (PRD 9.2 "סיווג זמני").
  bool isTemporary(Task task) =>
      enabled &&
      task.isOpen &&
      task.ruleBased &&
      !task.userOverride &&
      task.status != TaskStatus.awaitingApproval &&
      DraftGenerator.isUntouched(task);

  Future<void> setEnabled(bool on) async {
    await _prefs.setBool(_agreedKey, on);
    _changed();
    await classifyWaiting(again: true);
  }

  /// Sends the tasks that still wait for the AI. With [again], also those it gave
  /// no answer for: when a session opens and with every sync (PRD 9.2, NFR-17).
  Future<void> classifyWaiting({bool again = false}) async {
    if (again) {
      _sent.clear();
      _held.clear();
    }
    if (_classifying > 0) return; // the running loop below picks them up
    var batch = _nextBatch();
    if (batch.isEmpty) return;
    try {
      while (batch.isNotEmpty) {
        _sent.addAll(batch.map(_text));
        _classifying = batch.length;
        _changed();
        final results = await _ai!.classify(batch);
        if (_disposed || !enabled) break; // signed out or turned off in the meantime
        results.removeWhere((id, _) => _held.contains(id));
        await _tasks.applyClassification(batch, results);
        batch = _nextBatch();
      }
    } catch (e) {
      debugPrint('Classification with AI failed, the rules stay: $e');
    }
    _classifying = 0;
    _changed();
  }

  List<Task> _nextBatch() => _disposed
      ? const []
      : _tasks.tasks
          .where((t) => isTemporary(t) && !_held.contains(t.id) && !_sent.contains(_text(t)))
          .take(TaskAi.batchSize)
          .toList();

  /// Keeps the draft of a task that is open on the screen as it is.
  void hold(String taskId) => _held.add(taskId);

  /// Prep outputs the user can still ask the AI for today.
  int get draftsLeft => dailyDrafts - _draftsToday;

  int get _draftsToday => switch (_prefs.getStringList(_draftsKey)) {
        [final day, final count] when day == _today => int.parse(count),
        _ => 0,
      };

  String get _today => DateFormat('yyyy-MM-dd').format(_clock());

  /// Writes prep outputs with the AI when it is on, and from templates otherwise.
  DraftGenerator get generator => enabled ? _AiDraftGenerator(this) : const DraftGenerator();

  Future<Draft> _draft(Task task, DraftKind kind) async {
    if (draftsLeft <= 0) {
      throw DraftGenerationException('הגעתם ל-$dailyDrafts הטיוטות של היום עם AI — הכינו מתבנית, או נסו שוב מחר');
    }
    try {
      final draft = await _ai!.draft(task, kind);
      await _prefs.setStringList(_draftsKey, [_today, '${_draftsToday + 1}']);
      _changed();
      return draft;
    } on DraftGenerationException {
      rethrow; // already says what is not allowed
    } catch (e) {
      debugPrint('Draft with AI failed: $e');
      throw DraftGenerationException('לא הצלחנו להכין טיוטה כרגע — נסו שוב, או הכינו מתבנית');
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _tasks.removeListener(classifyWaiting);
    super.dispose();
  }
}

class _AiDraftGenerator extends DraftGenerator {
  const _AiDraftGenerator(this._controller);

  final AiController _controller;

  @override
  Future<Draft> generate(Task task, DraftKind kind) => _controller._draft(task, kind);
}

/// Makes the [AiController] available to every screen below it.
class AiScope extends InheritedNotifier<AiController> {
  const AiScope({super.key, required AiController controller, required super.child}) : super(notifier: controller);

  /// Null in a test that shows a single screen without a session.
  static AiController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AiScope>()?.notifier;
}
