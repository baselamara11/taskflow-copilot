import 'package:flutter/material.dart';

import '../logic/week_plan.dart';
import '../models/task.dart';
import '../state/task_store.dart';
import 'format.dart';
import 'task_details_screen.dart';
import 'widgets/status_chip.dart';

/// S7 — the deadlines of the next seven days, day by day (FR-22).
class WeekScreen extends StatefulWidget {
  const WeekScreen({super.key});

  @override
  State<WeekScreen> createState() => _WeekScreenState();
}

class _WeekScreenState extends State<WeekScreen> {
  /// 0 = the seven days that start today.
  int _page = 0;

  final _dayKeys = List.generate(7, (_) => GlobalKey());

  void _showDay(int i) => Scrollable.ensureVisible(
        _dayKeys[i].currentContext!,
        duration: const Duration(milliseconds: 250),
      );

  @override
  Widget build(BuildContext context) {
    final store = TaskStoreScope.of(context);
    final now = DateTime.now();
    final plan = WeekPlan.of(store.tasks, now, page: _page);

    return Scaffold(
      appBar: AppBar(
        title: const Text('תצוגת שבוע'),
        actions: [
          if (_page != 0)
            TextButton(
              key: const Key('weekToday'),
              onPressed: () => setState(() => _page = 0),
              child: const Text('היום'),
            ),
        ],
      ),
      body: store.isLoading && store.tasks.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _PageBar(plan: plan, onMove: (by) => setState(() => _page += by)),
                _DayStrip(plan: plan, now: now, onTap: _showDay),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    key: PageStorageKey('week$_page'),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_page == 0) _NotShown(overdue: plan.overdue, undated: plan.undated),
                        for (final (i, day) in plan.days.indexed) _Day(key: _dayKeys[i], day: day, now: now),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// The dates on screen, a summary, and the arrows to the previous and next seven days.
class _PageBar extends StatelessWidget {
  const _PageBar({required this.plan, required this.onMove});

  final WeekPlan plan;
  final void Function(int by) onMove;

  @override
  Widget build(BuildContext context) {
    final count = plan.openCount;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'השבוע הקודם',
            onPressed: () => onMove(-1),
            icon: const Icon(Icons.navigate_before),
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  '${shortDate(plan.days.first.date)} – ${shortDate(plan.days.last.date)}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  count == 0
                      ? 'אין הגשות פתוחות בימים האלה'
                      : '${tasksLabel(count)} להגשה · ${workLabel(plan.hours)}',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'השבוע הבא',
            onPressed: () => onMove(1),
            icon: const Icon(Icons.navigate_next),
          ),
        ],
      ),
    );
  }
}

/// Seven small day buttons with the number of open tasks; a tap scrolls to the day.
class _DayStrip extends StatelessWidget {
  const _DayStrip({required this.plan, required this.now, required this.onTap});

  final WeekPlan plan;
  final DateTime now;
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: [
          for (final (i, day) in plan.days.indexed)
            Expanded(
              child: Semantics(
                button: true,
                label: '${dayName(day.date)} ${shortDate(day.date)}, ${tasksLabel(day.open.length)}',
                excludeSemantics: true,
                onTap: () => onTap(i),
                child: InkWell(
                  key: Key('weekDay$i'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onTap(i),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: DateUtils.isSameDay(day.date, now) ? scheme.primaryContainer : null,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    // Large text sizes shrink to the width of the cell instead of being cut off.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        children: [
                          Text(dayLetter(day.date)),
                          Text('${day.date.day}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          Text(
                            day.open.isEmpty ? '–' : '(${day.open.length})',
                            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Open tasks that have no place in the coming days, so nobody thinks they are gone.
class _NotShown extends StatelessWidget {
  const _NotShown({required this.overdue, required this.undated});

  final int overdue;
  final int undated;

  @override
  Widget build(BuildContext context) {
    if (overdue + undated == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'במסך "משימות" יש עוד: ${[
                if (overdue > 0) '${tasksLabel(overdue)} שהמועד ${overdue == 1 ? 'שלה' : 'שלהן'} עבר',
                if (undated > 0) '${tasksLabel(undated)} ללא תאריך',
              ].join(' · ')}',
            ),
          ),
        ],
      ),
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({super.key, required this.day, required this.now});

  final DayPlan day;
  final DateTime now;

  String get _title {
    final name = 'יום ${dayName(day.date)} ${shortDate(day.date)}';
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    if (DateUtils.isSameDay(day.date, now)) return 'היום · $name';
    if (DateUtils.isSameDay(day.date, tomorrow)) return 'מחר · $name';
    return name;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              if (day.hours > 0) Text(workLabel(day.hours), style: muted),
              if (day.isHeavy) const _HeavyTag(),
            ],
          ),
          const SizedBox(height: 6),
          if (day.tasks.isEmpty) Text('אין הגשות', style: muted),
          for (final t in day.tasks)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _DueTask(task: t, now: now),
            ),
        ],
      ),
    );
  }
}

/// Colour, icon and text together, so it never depends on colour alone (NFR-9).
class _HeavyTag extends StatelessWidget {
  const _HeavyTag();

  static const _color = Color(0xFFB45309);

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.warning_amber_rounded, size: 16, color: _color),
        SizedBox(width: 3),
        Text('יום עמוס', style: TextStyle(color: _color, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _DueTask extends StatelessWidget {
  const _DueTask({required this.task, required this.now});

  final Task task;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final late = task.isOpen && task.isOverdue(now);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => TaskDetailsScreen.open(context, task.id),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(timeOfDay(task.deadline!), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      late ? '${task.sourceName} · עבר המועד' : task.sourceName,
                      style: theme.textTheme.bodySmall?.copyWith(color: late ? theme.colorScheme.error : null),
                    ),
                    const SizedBox(height: 6),
                    StatusChip(task.status),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
