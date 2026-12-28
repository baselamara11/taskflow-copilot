import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskflow_copilot/data/demo_data.dart';
import 'package:taskflow_copilot/data/local_task_repository.dart';
import 'package:taskflow_copilot/data/source_repository.dart';
import 'package:taskflow_copilot/logic/ics_parser.dart';
import 'package:taskflow_copilot/logic/task_merger.dart';
import 'package:taskflow_copilot/models/task.dart';
import 'package:taskflow_copilot/state/source_store.dart';
import 'package:taskflow_copilot/state/task_store.dart';
import 'package:taskflow_copilot/ui/sources_screen.dart';

String _cal(String body) => 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\n$body\r\nEND:VCALENDAR\r\n';

String _event(String uid, String summary, String dt, {String? description}) => [
      'BEGIN:VEVENT',
      'UID:$uid',
      'SUMMARY:$summary',
      if (description != null) 'DESCRIPTION:$description',
      'DTSTART:$dt',
      'END:VEVENT',
    ].join('\r\n');

void main() {
  group('IcsParser', () {
    test('reads summary, description, UID and UTC deadline', () {
      final items = IcsParser.parse(_cal(_event('a@x', 'מטלה 1', '20261222T215900Z', description: 'תיאור')));
      expect(items.single.uid, 'a@x');
      expect(items.single.summary, 'מטלה 1');
      expect(items.single.description, 'תיאור');
      expect(items.single.due, DateTime.utc(2026, 12, 22, 21, 59));
    });

    test('unfolds continuation lines and unescapes text', () {
      const ics = 'BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:1\nSUMMARY:דוח\nDESCRIPTION:שורה ראשונה\\, עם פסיק\\n\n'
          ' והמשך\nDTSTART:20261222T100000Z\nEND:VEVENT\nEND:VCALENDAR';
      expect(IcsParser.parse(ics).single.description, 'שורה ראשונה, עם פסיק\nוהמשך');
    });

    test('all-day date becomes 23:59 local on that day', () {
      final items = IcsParser.parse(
          _cal('BEGIN:VEVENT\r\nUID:d\r\nSUMMARY:בחינה\r\nDTSTART;VALUE=DATE:20270201\r\nEND:VEVENT'));
      expect(items.single.due, DateTime(2027, 2, 1, 23, 59));
    });

    test('nested VALARM does not end the event early or override fields', () {
      final items = IcsParser.parse(_cal('BEGIN:VEVENT\r\nUID:v\r\nSUMMARY:מטלה\r\nBEGIN:VALARM\r\n'
          'DESCRIPTION:Reminder\r\nEND:VALARM\r\nDTSTART:20261222T100000Z\r\nEND:VEVENT'));
      expect(items.single.description, '');
      expect(items.single.due, isNotNull);
    });

    test('event without a deadline is kept with a null deadline ("ללא תאריך")', () {
      final items = IcsParser.parse(_cal('BEGIN:VEVENT\r\nUID:n\r\nSUMMARY:בלי תאריך\r\nEND:VEVENT'));
      expect(items.single.due, isNull);
    });

    test('a file that is not iCalendar is rejected with a clear message', () {
      expect(() => IcsParser.parse('hello,world\n1,2'), throwsA(isA<IcsFormatException>()));
    });
  });

  group('TaskMerger (FR-6, FR-7)', () {
    final items = [
      const IcsItem(uid: '1', summary: 'מטלה 3', due: null),
      IcsItem(uid: '2', summary: 'דוח מעבדה', due: DateTime.utc(2026, 12, 24)),
    ];

    test('importing the same items twice creates no duplicates', () {
      final first = TaskMerger.merge(existing: [], items: items, sourceId: 's', sourceName: 'S');
      final second = TaskMerger.merge(existing: first.toSave, items: items, sourceId: 's', sourceName: 'S');
      expect(first.added, 2);
      expect(second.added, 0);
      expect(second.unchanged, 2);
      expect(second.toSave, isEmpty);
    });

    test('same title + same deadline from another source is merged, not duplicated', () {
      final manual = Task(
        id: 'm1',
        sourceId: 'manual',
        sourceType: SourceType.manual,
        sourceName: 'ידני',
        title: '  דוח   מעבדה ',
        deadline: DateTime.utc(2026, 12, 24),
      );
      final r = TaskMerger.merge(existing: [manual], items: items, sourceId: 's', sourceName: 'S');
      expect(r.added, 1); // only "מטלה 3"
      expect(r.unchanged, 1);
    });

    test('deadline changed in the source -> updated, marked, status kept', () {
      final first = TaskMerger.merge(existing: [], items: items, sourceId: 's', sourceName: 'S');
      final open = first.toSave.map((t) => t.copyWith(status: TaskStatus.manualRequired)).toList();
      final moved = [items[0], IcsItem(uid: '2', summary: 'דוח מעבדה', due: DateTime.utc(2026, 12, 27))];
      final r = TaskMerger.merge(existing: open, items: moved, sourceId: 's', sourceName: 'S');
      expect(r.updated, 1);
      final t = r.toSave.single;
      expect(t.deadline, DateTime.utc(2026, 12, 27));
      expect(t.deadlineUpdated, isTrue);
      expect(t.status, TaskStatus.manualRequired);
    });

    test('description changed on an open task -> back to "detected" for re-classification', () {
      final first = TaskMerger.merge(existing: [], items: items, sourceId: 's', sourceName: 'S');
      final open = first.toSave.map((t) => t.copyWith(status: TaskStatus.draftReady)).toList();
      final changed = [
        const IcsItem(uid: '1', summary: 'מטלה 3', description: 'דרישה חדשה'),
        items[1],
      ];
      final r = TaskMerger.merge(existing: open, items: changed, sourceId: 's', sourceName: 'S');
      expect(r.toSave.single.status, TaskStatus.detected);
    });
  });

  group('SourceStore', () {
    late TaskStore tasks;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      tasks = TaskStore(LocalTaskRepository(prefs));
    });

    test('US-2: the 14-event sample file imported twice gives exactly 14 tasks', () async {
      final bytes = File('assets/samples/moodle-calendar-sample.ics').readAsBytesSync();
      final store = SourceStore(LocalSourceRepository(prefs), tasks);
      final first = await store.importFile('lms.ics', bytes);
      final second = await store.importFile('lms.ics', bytes);
      expect(first.added, 14);
      expect(second.added, 0);
      expect(tasks.tasks.length, 14);
      expect(store.sources.length, 1);
    });

    test('subscription link: webcal is converted, synced, and failures are kept on the source', () async {
      var fail = false;
      final client = MockClient((req) async {
        expect(req.url.scheme, 'https');
        if (fail) return http.Response('', 503);
        return http.Response.bytes(utf8.encode(_cal(_event('x1', 'מטלה', '20261222T100000Z'))), 200);
      });
      final store = SourceStore(LocalSourceRepository(prefs), tasks, client: client);
      final r = await store.addLink('webcal://lms.example/calendar.ics');
      expect(r.added, 1);

      fail = true;
      await expectLater(store.sync(store.sources.single), throwsA(isA<SourceSyncException>()));
      expect(store.sources.single.hasError, isTrue);
      expect(tasks.tasks.length, 1, reason: 'existing tasks stay available when a sync fails');
    });

    test('FR-24: disconnecting a source can delete its tasks', () async {
      final store = SourceStore(LocalSourceRepository(prefs), tasks);
      await store.importFile('a.ics', Uint8List.fromList(utf8.encode(_cal(_event('1', 'א', '20261222T100000Z')))));
      await store.remove(store.sources.single, deleteTasks: true);
      expect(tasks.tasks, isEmpty);
      expect(store.sources, isEmpty);
    });

    test('invalid links are refused before any download', () {
      expect(SourceStore.normalizeUrl('not a link'), isNull);
      expect(SourceStore.normalizeUrl('ftp://x.y/z.ics'), isNull);
      expect(SourceStore.normalizeUrl('webcal://x.y/z.ics'), 'https://x.y/z.ics');
    });
  });

  group('Sample calendar (FR-25)', () {
    final sample = File('assets/samples/moodle-calendar-sample.ics').readAsStringSync();

    test('on any day, the first deadline is tomorrow and nothing is overdue', () {
      for (final now in [DateTime(2026, 12, 1), DateTime(2027, 2, 28, 23, 59), DateTime(2031, 7, 1, 12)]) {
        final dues = IcsParser.parse(shiftSampleCalendar(sample, now)).map((i) => i.due!).toList()..sort();
        final tomorrow = DateTime(now.year, now.month, now.day + 1);
        final first = dues.first.toUtc();
        expect(dues, hasLength(14));
        expect((first.year, first.month, first.day), (tomorrow.year, tomorrow.month, tomorrow.day));
        expect(dues.first.isAfter(now), isTrue, reason: '$now');
      }
    });

    test('all dates move by the same number of days and the texts stay the same', () {
      final before = IcsParser.parse(sample);
      final after = IcsParser.parse(shiftSampleCalendar(sample, DateTime(2027, 5, 10)));
      expect(after.map((i) => (i.uid, i.summary, i.description)), before.map((i) => (i.uid, i.summary, i.description)));
      final moved = {
        for (var i = 0; i < before.length; i++) (after[i].due!.difference(before[i].due!).inHours / 24).round(),
      };
      expect(moved, hasLength(1));
    });

    testWidgets('the sample button imports 14 tasks, none of them overdue', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final tasks = TaskStore(LocalTaskRepository(prefs));
      final sources = SourceStore(LocalSourceRepository(prefs), tasks);
      await tester.pumpWidget(MaterialApp(home: SourceStoreScope(store: sources, child: const SourcesScreen())));

      await tester.tap(find.text('אין לכם קובץ? ייבאו קובץ לדוגמה'));
      await tester.pumpAndSettle();
      expect(tasks.tasks, hasLength(14));
      expect(tasks.tasks.where((t) => t.isOverdue(DateTime.now())), isEmpty);
    });
  });
}
