import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/draft_generator.dart';
import '../models/task.dart';
import '../state/ai_controller.dart';
import '../state/task_store.dart';

/// S5 — prep output vs. human review (FR-11, FR-12, FR-13).
/// The output is always labelled "טיוטה — טרם אושרה" until the user approves it.
class DraftScreen extends StatefulWidget {
  const DraftScreen({super.key, required this.taskId, this.generator});

  final String taskId;

  /// Who writes the output. By default the AI when it is on, otherwise the templates.
  final DraftGenerator? generator;

  static Future<void> open(BuildContext context, String taskId) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => DraftScreen(taskId: taskId)));

  @override
  State<DraftScreen> createState() => _DraftScreenState();
}

class _DraftScreenState extends State<DraftScreen> {
  final _content = TextEditingController();
  bool _editing = false;
  bool _busy = false; // locks every button while generating (PRD 9.2: no double requests)
  bool _started = false;
  String? _error;
  DraftKind? _failedKind;
  String? _loadedFor;

  /// Opened with "הכן טיוטה", so without a draft it starts to prepare one at once.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    AiScope.maybeOf(context)?.hold(widget.taskId);
    final task = TaskStoreScope.of(context).byId(widget.taskId);
    if (task == null || task.draft != null) return;
    _busy = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _generate(task, DraftGenerator.defaultKind(task)));
  }

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  Future<void> _generate(Task task, DraftKind kind, {bool fromTemplate = false}) async {
    if (!mounted) return;
    final store = TaskStoreScope.of(context);
    final generator = widget.generator ?? (fromTemplate ? null : AiScope.maybeOf(context)?.generator);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await store.generateDraft(task.id, kind, generator: generator ?? const DraftGenerator());
      if (!mounted || next.draft == null) return; // closed in the meantime; the draft is saved with the task
      _content.text = next.draft!.content;
      _loadedFor = '${next.id}:${next.draft!.generatedAt.microsecondsSinceEpoch}';
      _editing = false;
    } on DraftGenerationException catch (e) {
      _error = e.message;
      _failedKind = kind;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approve(Task task) async {
    final store = TaskStoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await store.approveDraft(task.id, content: _content.text);
    setState(() => _editing = false);
    messenger.showSnackBar(const SnackBar(content: Text('הטיוטה אושרה. נשאר להגיש אותה במקור ולסמן "הושלם".')));
  }

  Future<void> _reject(Task task) async {
    final store = TaskStoreScope.of(context);
    final navigator = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('לדחות את הטיוטה?'),
        content: const Text('הטיוטה תימחק והמשימה תעבור לטיפול ידני.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ביטול')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('דחייה')),
        ],
      ),
    );
    if (ok != true) return;
    await store.rejectDraft(task.id);
    navigator.pop();
  }

  Future<void> _copy() async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: _content.text));
    messenger.showSnackBar(const SnackBar(content: Text('הועתק — אפשר להדביק מחוץ לאפליקציה')));
  }

  @override
  Widget build(BuildContext context) {
    final store = TaskStoreScope.of(context);
    final task = store.byId(widget.taskId);
    if (task == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('המשימה לא נמצאה')));
    }
    final draft = task.draft;
    final key = draft == null ? null : '${task.id}:${draft.generatedAt.microsecondsSinceEpoch}';
    if (draft != null && key != _loadedFor && !_editing) {
      _content.text = draft.content;
      _loadedFor = key;
    }
    final approved = draft?.approved ?? false;
    final theme = Theme.of(context);
    final aiOn = AiScope.maybeOf(context)?.enabled ?? false;
    final allowed = DraftGenerator.allowedKinds(task);

    return Scaffold(
      appBar: AppBar(
        title: const Text('טיוטה לבדיקה'),
        actions: [
          if (draft != null)
            IconButton(tooltip: 'העתקה', icon: const Icon(Icons.copy), onPressed: _busy ? null : _copy),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(task.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          _Banner(approved: approved),
          if (draft != null) _Author(byAi: draft.byAi),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final k in allowed)
                ChoiceChip(
                  label: Text(k.label),
                  selected: draft?.kind == k,
                  onSelected: _busy || draft?.kind == k ? null : (_) => _generate(task, k),
                ),
            ],
          ),
          if (allowed.length < DraftKind.values.length)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('למטלות אקדמיות מכינים שלד, סיכום או רשימת בדיקה — לא פתרון מלא.',
                  style: theme.textTheme.bodySmall),
            ),
          const SizedBox(height: 12),
          if (_busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(
              aiOn ? 'ה-AI מכין את התוצר. זה יכול לקחת כמה שניות…' : 'מכינים את התוצר…',
              textAlign: TextAlign.center,
            ),
          ] else if (_error != null)
            _Failure(
              message: _error!,
              onRetry: () => _generate(task, _failedKind!),
              onTemplate: aiOn ? () => _generate(task, _failedKind!, fromTemplate: true) : null,
            ),
          if (!_busy && draft != null) ...[
            if (aiOn && !draft.byAi && !approved && _error == null) ...[
              FilledButton.tonalIcon(
                key: const Key('draftWithAi'),
                onPressed: () => _generate(task, draft.kind),
                icon: const Icon(Icons.auto_awesome),
                label: Text('הכן ${draft.kind.label} עם AI'),
              ),
              const SizedBox(height: 12),
            ],
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: _editing
                    ? TextField(
                        key: const Key('draftEditor'),
                        controller: _content,
                        maxLines: null,
                        minLines: 8,
                        decoration: const InputDecoration(border: InputBorder.none, filled: false),
                      )
                    : SelectableText(_content.text, key: const Key('draftContent')),
              ),
            ),
            const SizedBox(height: 12),
            _VerifyPoints(
              draft: draft,
              onChanged: (v) => store.saveDraftEdits(task.id, verified: v),
            ),
            const SizedBox(height: 16),
            if (!approved)
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: const Key('approveDraft'),
                      onPressed: _busy ? null : () => _approve(task),
                      child: const Text('אשר'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              if (_editing) await store.saveDraftEdits(task.id, content: _content.text);
                              setState(() => _editing = !_editing);
                            },
                      child: Text(_editing ? 'סיום עריכה' : 'ערוך'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('rejectDraft'),
                      onPressed: _busy ? null : () => _reject(task),
                      child: const Text('דחה'),
                    ),
                  ),
                ],
              ),
            TextButton.icon(
              key: const Key('regenerateDraft'),
              onPressed: () => _generate(task, draft.kind, fromTemplate: !draft.byAi),
              icon: const Icon(Icons.refresh),
              label: const Text('הפק מחדש'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.approved});

  final bool approved;

  @override
  Widget build(BuildContext context) {
    final color = approved ? const Color(0xFF15803D) : const Color(0xFFB45309);
    return Container(
      key: Key(approved ? 'approvedBanner' : 'notApprovedBanner'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(children: [
        Icon(approved ? Icons.verified_outlined : Icons.edit_note, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            approved ? 'אושרה — ממתינה להגשה במקור' : 'טיוטה — טרם אושרה',
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
        ),
      ]),
    );
  }
}

/// Who wrote the output, so the user knows how far to trust it.
class _Author extends StatelessWidget {
  const _Author({required this.byAi});

  final bool byAi;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(byAi ? Icons.auto_awesome : Icons.article_outlined, size: 16),
          const SizedBox(width: 6),
          Expanded(child: Text(byAi ? 'נכתב על ידי AI וייתכנו בו טעויות' : 'הוכן מתבנית במכשיר')),
        ],
      ),
    );
  }
}

/// What went wrong and what to do about it (NFR-14).
class _Failure extends StatelessWidget {
  const _Failure({required this.message, required this.onRetry, this.onTemplate});

  final String message;
  final VoidCallback onRetry;

  /// Only when the AI failed: the templates always work.
  final VoidCallback? onTemplate;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(onPressed: onRetry, child: const Text('נסו שוב')),
                if (onTemplate != null)
                  OutlinedButton(
                    key: const Key('fromTemplate'),
                    onPressed: onTemplate,
                    child: const Text('הכינו מתבנית'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VerifyPoints extends StatelessWidget {
  const _VerifyPoints({required this.draft, required this.onChanged});

  final Draft draft;
  final ValueChanged<List<bool>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFFFFF8E6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('לאימות ידני:', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (var i = 0; i < draft.verifyPoints.length; i++)
              CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: draft.verified[i],
                onChanged: (v) => onChanged([...draft.verified]..[i] = v ?? false),
                title: Text(draft.verifyPoints[i]),
              ),
          ],
        ),
      ),
    );
  }
}
