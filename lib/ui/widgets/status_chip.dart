import 'package:flutter/material.dart';

import '../../models/task.dart';

/// PRD 10.2: a status tag always combines colour, icon and text,
/// so the meaning never depends on colour alone (NFR-9).
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});

  final TaskStatus status;

  static ({Color color, IconData icon}) styleOf(TaskStatus status) => switch (status) {
        TaskStatus.detected => (color: const Color(0xFF5F6B7A), icon: Icons.radar),
        TaskStatus.draftReady => (color: const Color(0xFF2F5BD3), icon: Icons.edit_note),
        TaskStatus.manualRequired => (color: const Color(0xFFB45309), icon: Icons.back_hand_outlined),
        TaskStatus.awaitingApproval => (color: const Color(0xFF7C3AED), icon: Icons.hourglass_top),
        TaskStatus.completed => (color: const Color(0xFF15803D), icon: Icons.check_circle_outline),
      };

  @override
  Widget build(BuildContext context) {
    final style = styleOf(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: style.color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: style.color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 14, color: style.color),
          const SizedBox(width: 4),
          // Wraps to a second line when large text does not fit (PRD 12.1).
          Flexible(
            child: Text(
              status.label,
              style: TextStyle(fontSize: 12, color: style.color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
