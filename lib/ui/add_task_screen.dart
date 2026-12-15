import 'package:flutter/material.dart';

import '../logic/task_validators.dart';
import '../models/task.dart';
import '../state/task_store.dart';
import 'format.dart';

/// S6 — add a task by hand (FR-4). Title and deadline are required;
/// the task is not saved until both are valid (US-11).
class AddTaskScreen extends StatefulWidget {
  const AddTaskScreen({super.key});

  @override
  State<AddTaskScreen> createState() => _AddTaskScreenState();
}

class _AddTaskScreenState extends State<AddTaskScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  DateTime? _deadline;
  String? _deadlineError;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final initial = _deadline ?? now.add(const Duration(days: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365 * 2)),
      helpText: 'בחרו תאריך הגשה',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: _deadline == null
          ? const TimeOfDay(hour: 23, minute: 59)
          : TimeOfDay.fromDateTime(_deadline!),
      helpText: 'בחרו שעה',
    );
    if (time == null) return;
    setState(() {
      _deadline = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      _deadlineError = null;
    });
  }

  Future<void> _save() async {
    final formOk = _formKey.currentState!.validate();
    final deadlineError = TaskValidators.deadline(_deadline, DateTime.now());
    setState(() => _deadlineError = deadlineError);
    if (!formOk || deadlineError != null) return;

    setState(() => _saving = true);
    final task = Task(
      id: Task.newId(),
      sourceId: 'manual',
      sourceType: SourceType.manual,
      sourceName: SourceType.manual.label,
      title: _title.text.trim(),
      description: _description.text.trim(),
      deadline: _deadline,
    );
    await TaskStoreScope.of(context).addTask(task);
    if (!mounted) return;
    Navigator.of(context).pop(task);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('משימה חדשה')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'כותרת *'),
              textInputAction: TextInputAction.next,
              maxLength: TaskValidators.maxTitleLength,
              validator: TaskValidators.title,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _description,
              decoration: const InputDecoration(
                labelText: 'תיאור',
                alignLabelWithHint: true,
                helperText: 'תיאור מפורט עוזר לסווג את המשימה נכון',
              ),
              minLines: 4,
              maxLines: 8,
              validator: TaskValidators.description,
            ),
            const SizedBox(height: 16),
            Text('דד-ליין *', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              key: const Key('deadlineButton'),
              onPressed: _pickDeadline,
              icon: const Icon(Icons.event),
              label: Text(_deadline == null ? 'בחרו תאריך ושעה' : formatDeadline(_deadline)),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                alignment: AlignmentDirectional.centerStart,
                side: BorderSide(
                  color: _deadlineError != null ? theme.colorScheme.error : Colors.grey,
                ),
              ),
            ),
            if (_deadlineError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 4),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, size: 16, color: theme.colorScheme.error),
                    const SizedBox(width: 4),
                    Text(_deadlineError!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                ),
              ),
            const SizedBox(height: 28),
            FilledButton(
              key: const Key('saveTask'),
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              child: const Text('שמירה'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('ביטול'),
            ),
          ],
        ),
      ),
    );
  }
}
