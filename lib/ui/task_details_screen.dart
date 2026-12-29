import 'package:flutter/material.dart';

import '../logic/task_state_machine.dart';
import '../models/task.dart';
import '../state/ai_controller.dart';
import '../state/task_store.dart';
import 'draft_screen.dart';
import 'format.dart';
import 'widgets/status_chip.dart';

/// S4 — everything about one task: classification with reason and confidence
/// (FR-8, FR-10), editable complexity and hours (FR-9), one-tap change of the
/// classification (FR-14) and marking as done / re-opening (FR-15).
class TaskDetailsScreen extends StatelessWidget {
  const TaskDetailsScreen({super.key, required this.taskId});

  final String taskId;

  static Future<void> open(BuildContext context, String taskId) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => TaskDetailsScreen(taskId: taskId)));

  @override
  Widget build(BuildContext context) {
    final store = TaskStoreScope.of(context);
    final task = store.byId(taskId);
    if (task == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('המשימה לא נמצאה')));
    }
    final now = DateTime.now();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('פרטי משימה'),
        actions: [
          if (task.sourceType != SourceType.ical)
            IconButton(
              tooltip: 'מחיקת משימה',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(context, task),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(task.title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('מקור: ${task.sourceName}'),
          Text('הגשה: ${formatDeadline(task.deadline)} · ${timeLeftLabel(task.deadline, now)}',
              style: TextStyle(color: task.isOpen && task.isOverdue(now) ? theme.colorScheme.error : null)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 4, children: [
            StatusChip(task.status),
            if (task.deadlineUpdated) const Chip(label: Text('הדד-ליין עודכן במקור'), avatar: Icon(Icons.update, size: 16)),
          ]),
          const SizedBox(height: 16),
          _ClassificationCard(task: task),
          const SizedBox(height: 16),
          _EstimatesCard(task: task),
          const SizedBox(height: 16),
          Text('תיאור', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(task.description.isEmpty ? 'אין תיאור' : task.description),
          const SizedBox(height: 24),
          if (task.isOpen && task.category == TaskCategory.preparable) ...[
            _PrepAction(task: task),
            const SizedBox(height: 10),
          ],
          _StatusActions(task: task),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context, Task task) async {
    final store = TaskStoreScope.of(context);
    final navigator = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('למחוק את המשימה?'),
        content: Text(task.title),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ביטול')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('מחיקה')),
        ],
      ),
    );
    if (ok != true) return;
    navigator.pop();
    await store.deleteTasks([task.id]);
  }
}

class _ClassificationCard extends StatelessWidget {
  const _ClassificationCard({required this.task});

  final Task task;

  /// Changing the classification is allowed while the task has not been approved or closed.
  bool get _canChange =>
      task.status == TaskStatus.detected ||
      task.status == TaskStatus.draftReady ||
      task.status == TaskStatus.manualRequired;

  Future<void> _change(BuildContext context) async {
    final store = TaskStoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final to = task.category == TaskCategory.preparable ? TaskCategory.manual : TaskCategory.preparable;
    await store.setCategory(task.id, to);
    messenger.showSnackBar(SnackBar(content: Text('הסיווג שונה ל"${to.label}" ולא ישתנה בסנכרון הבא')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final category = task.category;
    final ai = AiScope.maybeOf(context);
    final temporary = ai?.isTemporary(task) ?? false;
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              category == null ? 'עדיין לא סווגה' : 'סיווג: ${category.label}',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (task.confidence != null) ...[
              const SizedBox(height: 4),
              Text('ודאות ${task.confidence!.toStringAsFixed(2)} · מורכבות ${task.complexity}/5'),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: task.confidence,
                  minHeight: 6,
                  semanticsLabel: 'רמת ודאות',
                ),
              ),
            ],
            if (task.reason != null) ...[
              const SizedBox(height: 8),
              Text('נימוק: ${task.reason}'),
            ],
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: [
              if (task.needsReview)
                const Chip(avatar: Icon(Icons.help_outline, size: 16), label: Text('לבדיקה')),
              if (task.userOverride)
                const Chip(avatar: Icon(Icons.person_outline, size: 16), label: Text('נקבע על ידך'))
              else if (temporary)
                const Chip(avatar: Icon(Icons.hourglass_top, size: 16), label: Text('סיווג זמני'))
              else if (task.ruleBased)
                const Chip(avatar: Icon(Icons.rule, size: 16), label: Text('סיווג לפי כללים'))
              else if (task.confidence != null)
                const Chip(avatar: Icon(Icons.auto_awesome, size: 16), label: Text('סווג עם AI')),
            ]),
            if (temporary)
              Text(
                ai!.classifying > 0
                    ? 'ה-AI בודק את הסיווג עכשיו…'
                    : 'הסיווג נעשה לפי כללים, כי ה-AI לא ענה. ננסה שוב בסנכרון הבא: משכו למטה במסך המשימות.',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              key: const Key('changeCategory'),
              onPressed: _canChange && category != null ? () => _change(context) : null,
              icon: const Icon(Icons.swap_horiz),
              label: Text(category == TaskCategory.preparable ? 'שנה ל"ידנית"' : 'שנה ל"ניתנת להכנה"'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EstimatesCard extends StatelessWidget {
  const _EstimatesCard({required this.task});

  final Task task;

  @override
  Widget build(BuildContext context) {
    final store = TaskStoreScope.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('מורכבות', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [for (var i = 1; i <= 5; i++) ButtonSegment(value: i, label: Text('$i'))],
              selected: {task.complexity},
              onSelectionChanged: task.isOpen ? (s) => store.setEstimates(task.id, complexity: s.first) : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text('שעות עבודה משוערות: ${_hours(task.estimatedHours)}')),
                IconButton(
                  tooltip: 'פחות שעות',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: task.isOpen && task.estimatedHours > 0.5
                      ? () => store.setEstimates(task.id, hours: task.estimatedHours - 0.5)
                      : null,
                ),
                IconButton(
                  tooltip: 'יותר שעות',
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: task.isOpen && task.estimatedHours < 200
                      ? () => store.setEstimates(task.id, hours: task.estimatedHours + 0.5)
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _hours(double h) => h == h.roundToDouble() ? h.toInt().toString() : h.toStringAsFixed(1);
}

/// "הכן טיוטה" / "פתח טיוטה" (FR-11). S5 prepares the output when there is none yet.
class _PrepAction extends StatefulWidget {
  const _PrepAction({required this.task});

  final Task task;

  @override
  State<_PrepAction> createState() => _PrepActionState();
}

class _PrepActionState extends State<_PrepAction> {
  bool _opened = false; // a double tap sends one request only (PRD 9.2)

  Future<void> _open() async {
    setState(() => _opened = true);
    await DraftScreen.open(context, widget.task.id);
    if (mounted) setState(() => _opened = false);
  }

  @override
  Widget build(BuildContext context) {
    final hasDraft = widget.task.draft != null;
    return FilledButton.tonalIcon(
      key: const Key('prepare'),
      onPressed: _opened ? null : _open,
      icon: Icon(hasDraft ? Icons.description_outlined : Icons.auto_awesome),
      label: Text(hasDraft ? 'פתח טיוטה (${widget.task.draft!.kind.label})' : 'הכן טיוטה'),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
    );
  }
}

class _StatusActions extends StatelessWidget {
  const _StatusActions({required this.task});

  final Task task;

  @override
  Widget build(BuildContext context) {
    final store = TaskStoreScope.of(context);
    if (task.status == TaskStatus.completed) {
      return OutlinedButton.icon(
        onPressed: () => store.changeStatus(task.id, TaskStatus.manualRequired),
        icon: const Icon(Icons.undo),
        label: const Text('פתח מחדש'),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
      );
    }
    final canComplete = TaskStateMachine.canComplete(task.status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const Key('markDone'),
          onPressed: canComplete ? () => store.changeStatus(task.id, TaskStatus.completed) : null,
          icon: const Icon(Icons.check),
          label: const Text('סמן כהושלם'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        ),
        if (!canComplete)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              task.status == TaskStatus.draftReady
                  ? 'כדי לסמן כהושלם — אשרו או דחו קודם את הטיוטה'
                  : 'כדי לסמן כהושלם — קבעו קודם סיווג למשימה',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}
