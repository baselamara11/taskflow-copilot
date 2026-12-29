import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/demo_data.dart';
import '../logic/ics_parser.dart';
import '../logic/task_merger.dart';
import '../models/source.dart';
import '../state/ai_controller.dart';
import '../state/source_store.dart';
import 'format.dart';

/// S2 — connect and manage sources (FR-3, FR-5 manual sync, FR-6, FR-24).
class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});

  static const String sampleAsset = 'assets/samples/moodle-calendar-sample.ics';

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  bool _busy = false;

  Future<void> _run(Future<MergeResult> Function() action) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final ai = AiScope.maybeOf(context);
    try {
      final result = await action();
      unawaited(ai?.classifyWaiting(again: true));
      messenger.showSnackBar(SnackBar(content: Text('הייבוא הושלם: ${result.summary}')));
    } on IcsFormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on SourceSyncException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFile() async {
    final store = SourceStoreScope.of(context);
    final file = await FilePicker.pickFile(
      dialogTitle: 'בחרו קובץ לוח שנה (.ics)',
      type: FileType.custom,
      allowedExtensions: const ['ics'],
    );
    if (file == null) return;
    if (file.extension?.toLowerCase() != 'ics') {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('הקובץ לא תקין — נדרש קובץ לוח שנה ‎.ics')),
      );
      return;
    }
    final bytes = await file.readAsBytes();
    await _run(() => store.importFile(file.name, bytes));
  }

  Future<void> _importSample() async {
    final store = SourceStoreScope.of(context);
    final ics = shiftSampleCalendar(await rootBundle.loadString(SourcesScreen.sampleAsset), DateTime.now());
    await _run(() => store.importFile('לוח מערכת הלמידה (דוגמה).ics', utf8.encode(ics)));
  }

  Future<void> _addLink() async {
    final store = SourceStoreScope.of(context);
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('קישור מנוי ללוח שנה'),
        content: TextField(
          controller: controller,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://… או webcal://…',
            helperText: 'במערכת הלמידה: לוח שנה ← ייצוא ← העתקת הקישור',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ביטול')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('חיבור')),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.trim().isEmpty) return;
    await _run(() => store.addLink(url));
  }

  Future<void> _remove(Source source) async {
    final store = SourceStoreScope.of(context);
    var deleteTasks = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('לנתק את "${source.name}"?'),
          content: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: deleteTasks,
            onChanged: (v) => setLocal(() => deleteTasks = v ?? false),
            title: const Text('למחוק גם את המשימות של המקור'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ביטול')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ניתוק')),
          ],
        ),
      ),
    );
    if (ok == true) await store.remove(source, deleteTasks: deleteTasks);
  }

  @override
  Widget build(BuildContext context) {
    final store = SourceStoreScope.of(context);
    final sources = store.sources;

    return Scaffold(
      appBar: AppBar(title: const Text('מקורות')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (sources.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'עדיין לא חוברו מקורות. ייבאו את קובץ לוח השנה של מערכת הלמידה, או הדביקו קישור מנוי.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final s in sources) ...[
              _SourceCard(
                source: s,
                onSync: s.kind == SourceKind.icsLink ? () => _run(() => store.sync(s)) : null,
                onRemove: () => _remove(s),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 12),
            Text('הוספת מקור', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _importFile,
              icon: const Icon(Icons.upload_file),
              label: const Text('ייבוא קובץ לוח שנה (.ics)'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _addLink,
              icon: const Icon(Icons.link),
              label: const Text('קישור מנוי ללוח שנה'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: _importSample,
              child: const Text('אין לכם קובץ? ייבאו קובץ לדוגמה'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.source, required this.onRemove, this.onSync});

  final Source source;
  final VoidCallback? onSync;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final synced = source.lastSyncAt == null ? 'טרם סונכרן' : 'סנכרון אחרון: ${formatDeadline(source.lastSyncAt)}';
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: source.hasError ? error : Colors.grey.shade300, width: source.hasError ? 1.5 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(source.kind == SourceKind.icsLink ? Icons.link : Icons.event_note),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(source.name,
                      style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                ),
                IconButton(tooltip: 'ניתוק מקור', icon: const Icon(Icons.link_off), onPressed: onRemove),
              ],
            ),
            Text('${source.kind.label} · ${source.itemCount} פריטים'),
            Text(synced, style: Theme.of(context).textTheme.bodySmall),
            if (source.hasError) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: error, size: 18),
                  const SizedBox(width: 4),
                  Expanded(child: Text(source.lastError!, style: TextStyle(color: error))),
                ],
              ),
            ],
            if (onSync != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: onSync,
                  icon: const Icon(Icons.refresh),
                  label: Text(source.hasError ? 'נסה שוב' : 'רענון'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
