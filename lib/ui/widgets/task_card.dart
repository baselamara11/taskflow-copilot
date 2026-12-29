import 'package:flutter/material.dart';

import '../../logic/urgency.dart';
import '../../models/task.dart';
import '../format.dart';
import 'status_chip.dart';

/// One task in the S3 list: title, source, time left, status and urgency.
class TaskCard extends StatelessWidget {
  const TaskCard({super.key, required this.task, required this.now, this.temporary = false, this.onTap});

  final Task task;
  final DateTime now;

  /// Classified by the rules until the AI answers (PRD 9.2).
  final bool temporary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final score = Urgency.score(task, now);
    final overdue = task.isOpen && task.isOverdue(now);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(task.title,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      '${task.sourceName} · ${timeLeftLabel(task.deadline, now)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: overdue ? theme.colorScheme.error : null,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        StatusChip(task.status),
                        if (task.category != null && task.isOpen)
                          _Tag(
                            text: task.category == TaskCategory.preparable ? 'ניתנת להכנה' : 'ידנית',
                            icon: task.category == TaskCategory.preparable
                                ? Icons.auto_awesome_outlined
                                : Icons.person_outline,
                          ),
                        if (task.needsReview && task.isOpen) const _Tag(text: 'לבדיקה', icon: Icons.help_outline),
                        if (temporary) const _Tag(text: 'סיווג זמני', icon: Icons.hourglass_top),
                        if (task.deadlineUpdated) const _Tag(text: 'עודכן', icon: Icons.update),
                      ],
                    ),
                  ],
                ),
              ),
              if (task.isOpen && task.deadline != null) _UrgencyBadge(score: score),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade400),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14),
        const SizedBox(width: 4),
        Flexible(child: Text(text, style: const TextStyle(fontSize: 12))), // wraps when the text is enlarged (NFR-9)
      ]),
    );
  }
}

class _UrgencyBadge extends StatelessWidget {
  const _UrgencyBadge({required this.score});

  final int score;

  @override
  Widget build(BuildContext context) {
    final color = score >= 70
        ? const Color(0xFFB91C1C)
        : score >= 40
            ? const Color(0xFFB45309)
            : const Color(0xFF5F6B7A);
    return Semantics(
      label: 'ציון דחיפות $score',
      child: Container(
        constraints: const BoxConstraints(minWidth: 48), // grows when the text is enlarged (NFR-9)
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(children: [
          Text('$score', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color)),
          Text('דחיפות', style: TextStyle(fontSize: 10, color: color)),
        ]),
      ),
    );
  }
}
