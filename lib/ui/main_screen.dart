import 'dart:async';

import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../logic/task_filter.dart';
import '../logic/task_state_machine.dart';
import '../logic/urgency.dart';
import '../models/task.dart';
import '../state/ai_controller.dart';
import '../state/source_store.dart';
import '../state/task_store.dart';
import 'add_task_screen.dart';
import 'format.dart';
import 'task_details_screen.dart';
import 'widgets/task_card.dart';

/// S3 — the main screen: every open task sorted by urgency (FR-16),
/// with counters, filters and search (FR-21), pull-to-refresh (FR-5)
/// and swipe to mark done.
class MainScreen extends StatefulWidget {
  const MainScreen({super.key, this.onOpenSources});

  /// Switches to the Sources tab (empty state "חברו מקור").
  final VoidCallback? onOpenSources;

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  TaskFilter _filter = TaskFilter.none;
  bool _searching = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final sources = SourceStoreScope.of(context);
    final store = TaskStoreScope.of(context);
    final ai = AiScope.maybeOf(context);
    await sources.syncAllLinks();
    await store.load();
    unawaited(ai?.classifyWaiting(again: true)); // in the background, not part of the refresh
  }

  Future<bool> _complete(Task task) async {
    final messenger = ScaffoldMessenger.of(context);
    final store = TaskStoreScope.of(context);
    if (!TaskStateMachine.canComplete(task.status)) {
      final why = task.status == TaskStatus.draftReady
          ? 'יש טיוטה שמחכה לבדיקה — אשרו או דחו אותה קודם'
          : 'המשימה עוד לא סווגה — פתחו אותה כדי לטפל בה';
      messenger.showSnackBar(SnackBar(content: Text(why)));
      return false;
    }
    await store.changeStatus(task.id, TaskStatus.completed);
    messenger.showSnackBar(SnackBar(content: Text('"${task.title}" סומנה כהושלמה')));
    return true;
  }

  // The three counters replace each other: tapping one shows only its own tasks.
  void _toggleStatus(TaskStatus status) => setState(() =>
      _filter = _filter.copyWith(status: _filter.status == status ? null : status, urgentOnly: false));

  void _toggleUrgent() =>
      setState(() => _filter = _filter.copyWith(urgentOnly: !_filter.urgentOnly, status: null));

  @override
  Widget build(BuildContext context) {
    final store = TaskStoreScope.of(context);
    final ai = AiScope.maybeOf(context);
    final now = DateTime.now();
    final all = store.tasks;
    final counters = TaskCounters.of(all, now);
    final visible = Urgency.sort(_filter.apply(all, now: now), now);

    final dated = visible.where((t) => t.deadline != null && !(t.isOpen && t.isOverdue(now))).toList();
    final overdue = visible.where((t) => t.isOpen && t.isOverdue(now)).toList();
    final undated = visible.where((t) => t.deadline == null).toList();

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'חיפוש בכותרת או בתיאור',
                  border: InputBorder.none,
                  filled: false,
                ),
                onChanged: (q) => setState(() => _filter = _filter.copyWith(query: q)),
              )
            : const Text('המשימות שלי'),
        actions: [
          IconButton(
            tooltip: _searching ? 'סגירת חיפוש' : 'חיפוש',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _search.clear();
                _filter = _filter.copyWith(query: '');
              }
            }),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'הוספת משימה',
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AddTaskScreen())),
        child: const Icon(Icons.add),
      ),
      body: store.isLoading && all.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  _Counters(
                    counters: counters,
                    selected: _filter.status,
                    urgentSelected: _filter.urgentOnly,
                    onUrgent: _toggleUrgent,
                    onStatus: _toggleStatus,
                  ),
                  const SizedBox(height: 10),
                  _FilterBar(
                    filter: _filter,
                    tasks: all,
                    onChanged: (f) => setState(() => _filter = f),
                  ),
                  const SizedBox(height: 10),
                  if (ai != null && ai.classifying > 0) _Classifying(count: ai.classifying),
                  if (all.isEmpty)
                    _EmptyState(
                      onOpenSources: widget.onOpenSources,
                      onLoadDemo: () => store.addTasks(buildDemoTasks(DateTime.now())),
                    )
                  else if (visible.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Text('אין משימות שמתאימות לסינון', textAlign: TextAlign.center),
                    ),
                  ..._section(context, null, dated, now, ai),
                  ..._section(context, 'עבר המועד', overdue, now, ai),
                  ..._section(context, 'ללא תאריך', undated, now, ai),
                ],
              ),
            ),
    );
  }

  List<Widget> _section(BuildContext context, String? title, List<Task> tasks, DateTime now, AiController? ai) {
    if (tasks.isEmpty) return const [];
    return [
      if (title != null)
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text('$title (${tasks.length})', style: Theme.of(context).textTheme.titleSmall),
        ),
      for (final t in tasks)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Dismissible(
            key: ValueKey(t.id),
            direction: t.isOpen ? DismissDirection.horizontal : DismissDirection.none,
            confirmDismiss: (_) => _complete(t),
            background: const _SwipeBackground(),
            child: TaskCard(
              task: t,
              now: now,
              temporary: ai?.isTemporary(t) ?? false,
              onTap: () => TaskDetailsScreen.open(context, t.id),
            ),
          ),
        ),
    ];
  }
}

/// Shown while the AI works in the background; the list stays usable.
class _Classifying extends StatelessWidget {
  const _Classifying({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ה-AI מסווג ${tasksLabel(count)}…'),
          const SizedBox(height: 4),
          const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

class _Counters extends StatelessWidget {
  const _Counters({
    required this.counters,
    required this.selected,
    required this.urgentSelected,
    required this.onUrgent,
    required this.onStatus,
  });

  final TaskCounters counters;
  final TaskStatus? selected;
  final bool urgentSelected;
  final VoidCallback onUrgent;
  final void Function(TaskStatus) onStatus;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Counter(label: 'דחופות', value: counters.urgent, selected: urgentSelected, onTap: onUrgent),
        const SizedBox(width: 8),
        _Counter(
          label: 'ממתינות',
          value: counters.awaiting,
          selected: selected == TaskStatus.awaitingApproval,
          onTap: () => onStatus(TaskStatus.awaitingApproval),
        ),
        const SizedBox(width: 8),
        _Counter(
          label: 'ידניות',
          value: counters.manual,
          selected: selected == TaskStatus.manualRequired,
          onTap: () => onStatus(TaskStatus.manualRequired),
        ),
      ],
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({required this.label, required this.value, required this.onTap, this.selected = false});

  final String label;
  final int value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        color: selected ? scheme.primaryContainer : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(children: [
              Text('$value', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text(label),
            ]),
          ),
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.filter, required this.tasks, required this.onChanged});

  final TaskFilter filter;
  final List<Task> tasks;
  final ValueChanged<TaskFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final sources = <String, String>{for (final t in tasks) t.sourceId: t.sourceName};
    const categoryLabels = {
      CategoryFilter.preparable: 'ניתנת להכנה',
      CategoryFilter.manual: 'ידנית',
      CategoryFilter.unclassified: 'לא סווגה',
    };

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ChoiceChip(
            label: const Text('הכל'),
            selected: !filter.isActive,
            onSelected: (_) => onChanged(TaskFilter(query: filter.query)),
          ),
          const SizedBox(width: 6),
          _MenuChip<String>(
            label: 'מקור',
            current: filter.sourceId == null ? null : sources[filter.sourceId] ?? 'מקור',
            options: sources,
            onSelected: (id) => onChanged(filter.copyWith(sourceId: id)),
          ),
          const SizedBox(width: 6),
          _MenuChip<TaskStatus>(
            label: 'סטטוס',
            current: filter.status?.label,
            options: {for (final s in TaskStatus.values) s: s.label},
            onSelected: (s) => onChanged(filter.copyWith(status: s)),
          ),
          const SizedBox(width: 6),
          _MenuChip<CategoryFilter>(
            label: 'סיווג',
            current: filter.category == null ? null : categoryLabels[filter.category],
            options: categoryLabels,
            onSelected: (c) => onChanged(filter.copyWith(category: c)),
          ),
        ],
      ),
    );
  }
}

/// A filter chip that opens a menu; the first entry ("כל ה…") clears the filter.
class _MenuChip<T> extends StatelessWidget {
  const _MenuChip({required this.label, required this.current, required this.options, required this.onSelected});

  final String label;
  final String? current;
  final Map<T, String> options;
  final void Function(T?) onSelected;

  @override
  Widget build(BuildContext context) {
    // PopupMenuButton treats a null value as "menu dismissed" and never reports it,
    // so every value is wrapped in a one-field record.
    return PopupMenuButton<(T?,)>(
      tooltip: 'סינון לפי $label',
      onSelected: (choice) => onSelected(choice.$1),
      itemBuilder: (_) => [
        PopupMenuItem(value: (null,), child: Text('כל ה$label')),
        for (final e in options.entries) PopupMenuItem(value: (e.key,), child: Text(e.value)),
      ],
      child: Chip(
        avatar: const Icon(Icons.arrow_drop_down, size: 18),
        label: Text(current ?? label),
        backgroundColor: current != null ? Theme.of(context).colorScheme.primaryContainer : null,
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onLoadDemo, this.onOpenSources});

  final VoidCallback onLoadDemo;
  final VoidCallback? onOpenSources;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, size: 56, color: Colors.grey),
          const SizedBox(height: 12),
          const Text('עדיין אין משימות', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Text('חברו מקור, הוסיפו משימה בכפתור +, או נסו משימות לדוגמה.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          if (onOpenSources != null)
            FilledButton.icon(onPressed: onOpenSources, icon: const Icon(Icons.sync_alt), label: const Text('חברו מקור')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('loadDemo'),
            onPressed: onLoadDemo,
            icon: const Icon(Icons.science_outlined),
            label: const Text('טענו משימות לדוגמה'),
          ),
        ],
      ),
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF15803D).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: AlignmentDirectional.centerStart,
      child: const Row(children: [
        Icon(Icons.check, color: Color(0xFF15803D)),
        SizedBox(width: 6),
        Text('הושלם', style: TextStyle(color: Color(0xFF15803D), fontWeight: FontWeight.w700)),
      ]),
    );
  }
}
