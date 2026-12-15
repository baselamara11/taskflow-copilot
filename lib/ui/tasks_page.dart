import 'package:flutter/material.dart';

import '../state/task_store.dart';
import 'add_task_screen.dart';
import 'format.dart';
import 'widgets/status_chip.dart';

/// Basic list of all stored tasks with their status.
class TasksPage extends StatelessWidget {
  const TasksPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = TaskStoreScope.of(context);
    final tasks = store.tasks;

    return Scaffold(
      appBar: AppBar(title: const Text('המשימות שלי')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'הוספת משימה',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AddTaskScreen()),
        ),
        child: const Icon(Icons.add),
      ),
      body: store.isLoading
          ? const Center(child: CircularProgressIndicator())
          : tasks.isEmpty
              ? const Center(child: Text('אין עדיין משימות'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: tasks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final t = tasks[i];
                    return Card(
                      child: ListTile(
                        title: Text(t.title),
                        subtitle: Text('${t.sourceName} · ${formatDeadline(t.deadline)}'),
                        trailing: StatusChip(t.status),
                      ),
                    );
                  },
                ),
    );
  }
}
