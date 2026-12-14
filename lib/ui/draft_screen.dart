import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/draft_generator.dart';
import '../models/task.dart';
import '../state/task_store.dart';

/// S5 — prep output vs. human review (FR-11, FR-12, FR-13).
/// The output is always labelled "טיוטה — טרם אושרה" until the user approves it.
class DraftScreen extends StatefulWidget {
  const DraftScreen({super.key, required this.taskId, this.generator = const DraftGenerator()});

  final String taskId;
  final DraftGenerator generator;

  static Future<void> open(BuildContext context, String taskId) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => DraftScreen(taskId: taskId)));

  @override
  State<DraftScreen> createState() => _DraftScreenState();
}

class _DraftScreenState extends State<DraftScreen> {
  final _content = TextEditingController();
  bool _editing = false;
  bool _busy = false; // locks every button while generating (PRD 9.2: no double requests)
  String? _error;
  String? _loadedFor;

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  Future<void> _generate(Task task, DraftKind kind) async {
    final store = TaskStoreScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await store.generateDraft(task.id, kind, generator: widget.generator);
      _content.text = next.draft!.content;
      _loadedFor = '${next.id}:${next.draft!.generatedAt.microsecondsSinceEpoch}';
      _editing = false;
    } on DraftGenerationException catch (e) {
      _error = e.message;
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
            const Text('מכינים את התוצר…', textAlign: TextAlign.center),
          ] else if (_error != null)
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            )
          else if (draft == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: FilledButton.icon(
                onPressed: () => _generate(task, DraftGenerator.defaultKind(task)),
                icon: const Icon(Icons.auto_awesome),
                label: const Text('הכן טיוטה'),
              ),
            )
          else ...[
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
              onPressed: _busy ? null : () => _generate(task, draft.kind),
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
