import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lgu_one/dashboard_grid.dart';
import 'package:lgu_one/theme.dart';
import 'package:lgu_one/timetable/alarm_screen.dart';
import 'package:lgu_one/timetable/class_alarms.dart';
import 'package:lgu_one/timetable/edit_class_sheet.dart';
import 'package:lgu_one/timetable/subject_history.dart';
import 'package:lgu_one/timetable/timetable_class.dart';
import 'package:lgu_one/timetable/timetable_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('computeRemindAt', () {
    List<int> at(int weekday, int start, List<int> offsets, {bool on = true}) =>
        computeRemindAt(
          weekday: weekday,
          startMinutes: start,
          offsets: offsets,
          enabled: on,
        );

    test('one minute of the week per reminder', () {
      expect(at(1, 510, [5]), [505]);
      expect(at(3, 510, [0, 15, 60]), [3390, 3375, 3330]);
      expect(at(7, 1439, [0]), [10079]);
    });
    test('wraps from Monday into Sunday', () {
      expect(at(1, 3, [5, 0]), [10078, 3]);
      expect(at(1, 0, [1440]), [8640]);
    });
    test('is empty while reminders are off', () {
      expect(at(1, 510, [5, 15], on: false), isEmpty);
    });
  });

  test('turning reminders off keeps the chosen times', () {
    const c = TimetableClass(
      subject: 'DSA',
      weekday: 1,
      startMinutes: 510,
      offsets: [5, 30],
    );
    final off = c.withEnabled(false);
    expect(off.toMap()['remindAt'], isEmpty);
    expect(off.toMap()['offsets'], [5, 30]);
    expect(off.withEnabled(true).remindAt, c.remindAt);
  });

  test('today follows Pakistan time', () {
    // Sunday 20:00 UTC is Monday 01:00 in Pakistan.
    expect(weekdayInPakistan(DateTime.utc(2026, 12, 27, 20)), DateTime.monday);
    expect(weekdayInPakistan(DateTime.utc(2026, 12, 27, 18)), DateTime.sunday);
  });

  test('overlaps', () {
    TimetableClass c(int start, int? end, {int day = 1}) => TimetableClass(
      subject: 'x',
      weekday: day,
      startMinutes: start,
      endMinutes: end,
    );
    expect(c(510, 590).overlaps(c(580, 660)), isTrue);
    expect(c(510, 590).overlaps(c(590, 660)), isFalse);
    expect(c(510, 590).overlaps(c(510, 590, day: 2)), isFalse);
    expect(c(520, null).overlaps(c(510, 590)), isTrue);
    expect(c(510, null).overlaps(c(510, null)), isTrue);
    expect(c(510, null).overlaps(c(520, 590)), isFalse);
  });

  test('labels', () {
    expect(formatTimeOfDay(0), '12:00 am');
    expect(formatTimeOfDay(510), '8:30 am');
    expect(formatTimeOfDay(725), '12:05 pm');
    expect([0, 5, 60, 90, 1440].map(formatOffset), [
      'At start',
      '5 min',
      '1 hour',
      '1 hr 30 min',
      '24 hours',
    ]);
    const c = TimetableClass(
      subject: 'x',
      weekday: 1,
      startMinutes: 510,
      offsets: [0, 5, 15],
    );
    expect(c.reminderLabel, 'Reminds 15 min, 5 min before and at start');
  });

  group('alarms', () {
    const lesson = TimetableClass(
      id: 'abc',
      subject: 'DSA',
      room: 'Room 204',
      weekday: 1,
      startMinutes: 510,
      offsets: [0, 5],
      alarm: true,
    );

    test('ring on the phone, so nothing is sent', () {
      expect(lesson.remindAt, isEmpty);
      expect(lesson.toMap()['alarm'], isTrue);
      expect(lesson.reminderLabel, 'Rings 5 min before and at start');
      expect(ClassAlarm.of(lesson), hasLength(2));
      expect(ClassAlarm.of(lesson.withEnabled(false)), isEmpty);
      expect(lesson.withEnabled(false).withEnabled(true).alarm, isTrue);
      const push = TimetableClass(id: 'x', weekday: 1, startMinutes: 510);
      expect(ClassAlarm.of(push), isEmpty);
    });

    test('ids are stable, distinct and fit Android', () {
      final all = [
        for (var i = 0; i < 200; i++)
          for (final offset in [0, 5, 10, 60, 1440])
            ClassAlarm(
              classId: 'class$i',
              subject: '',
              room: '',
              startMinutes: 0,
              offset: offset,
              minutesLeft: offset,
            ),
      ];
      final ids = {for (final a in all) a.id, for (final a in all) a.snooze.id};
      expect(ids, hasLength(all.length * 2));
      expect(ids.every((id) => id > 100000 && id <= 0x7fffffff), isTrue);
      expect(all.first.snooze.snooze.id, all.first.snooze.id);
    });

    test('text, snooze and payload', () {
      final [atStart, early] = ClassAlarm.of(lesson);
      expect(early.title, 'DSA in 5 min');
      expect(early.body, '8:30 am, Room 204');
      expect(atStart.title, 'DSA is starting now');
      expect(early.snooze.title, 'DSA is starting now');
      expect(atStart.snooze.title, 'DSA has started');
      final back = ClassAlarm.fromPayload(early.snooze.payload)!;
      expect(back.payload, early.snooze.payload);
      expect(back.id, early.snooze.id);
      expect(ClassAlarm.fromPayload('{"type":"timetable"}'), isNull);
      expect(ClassAlarm.fromPayload('jobs'), isNull);
      expect(ClassAlarm.fromPayload(null), isNull);
    });

    test('next time in Pakistan', () {
      // Monday 28 December 2026, 08:25 in Pakistan.
      final monday = DateTime.utc(2026, 12, 28, 3, 25);
      expect(nextWeekMinute(505, monday), DateTime.utc(2027, 1, 4, 3, 25));
      expect(nextWeekMinute(506, monday), DateTime.utc(2026, 12, 28, 3, 26));
      expect(nextWeekMinute(504, monday), DateTime.utc(2027, 1, 4, 3, 24));
      // Sunday 23:58.
      expect(nextWeekMinute(10078, monday), DateTime.utc(2027, 1, 3, 18, 58));
    });

    for (final size in const [Size(320, 480), Size(640, 320)]) {
      testWidgets('alarm screen fits $size and is answered once', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final calls = <MethodCall>[];
        const channel = MethodChannel('lgu_one/alarm');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        var done = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: AlarmScreen(
              alarm: ClassAlarm.of(lesson).last,
              onDone: () => done++,
            ),
          ),
        );
        expect(find.text('DSA in 5 min'), findsOneWidget);
        await tester.ensureVisible(find.text('Dismiss'));
        await tester.tap(find.text('Dismiss'));
        await tester.pump();
        await tester.pump(kAlarmRingTime);
        expect(done, 1);
        expect(calls.single.method, 'stop');
        expect(calls.single.arguments, ClassAlarm.of(lesson).last.id);
      });
    }
  });

  test('entered subjects are remembered, per account', () async {
    SharedPreferences.setMockInitialValues({});
    await SubjectHistory.add('a', 'Calculus');
    await SubjectHistory.add('a', 'Physics');
    await SubjectHistory.add('a', '');
    await SubjectHistory.add('a', 'calculus');
    const fromClass = TimetableClass(
      subject: 'English',
      weekday: 1,
      startMinutes: 510,
    );
    expect(await SubjectHistory.load('a', [fromClass]), [
      'calculus',
      'Physics',
      'English',
    ]);
    expect(await SubjectHistory.load('b', []), isEmpty);

    // Gone even though a class still has it, until it is entered again.
    await SubjectHistory.remove('a', 'English');
    await SubjectHistory.remove('a', 'Physics');
    expect(await SubjectHistory.load('a', [fromClass]), ['calculus']);
    await SubjectHistory.add('a', 'Physics');
    expect(await SubjectHistory.load('a', [fromClass]), [
      'Physics',
      'calculus',
    ]);

    await SubjectHistory.clear('a');
    expect(await SubjectHistory.load('a', []), isEmpty);
  });

  group('class form', () {
    TimetableClass? saved;
    final removed = <String>[];

    Future<void> open(
      WidgetTester tester, {
      TimetableClass? existing,
      List<TimetableClass> classes = const [],
      List<String> subjects = const [],
      Size size = const Size(400, 1300),
      bool fails = false,
    }) async {
      saved = null;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => EditClassSheet(
                  existing: existing,
                  weekday: 2,
                  classes: classes,
                  subjects: subjects,
                  onRemoveSubject: removed.add,
                  onSave: (c) async =>
                      fails ? throw Exception('no') : saved = c,
                ).show(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    const existing = TimetableClass(
      id: 'a',
      subject: 'DSA',
      weekday: 2,
      startMinutes: 510,
      offsets: [5],
    );

    testWidgets('needs only a start time', (tester) async {
      await open(tester);
      await tester.tap(find.text('Save class'));
      await tester.pump();
      expect(find.text('Choose a start time.'), findsOneWidget);
      expect(saved, isNull);

      await tester.tap(find.text('Starts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save class'));
      await tester.pumpAndSettle();
      expect(saved!.subject, isEmpty);
      expect(saved!.title, 'Class');
    });

    testWidgets('suggests earlier subjects', (tester) async {
      await open(tester, subjects: ['Data Structures', 'Calculus']);
      expect(find.text('Calculus'), findsNothing);
      await tester.tap(find.byType(TextFormField).first);
      await tester.pumpAndSettle();
      expect(find.text('Calculus'), findsOneWidget);
      expect(find.text('Data Structures'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'struc');
      await tester.pumpAndSettle();
      expect(find.text('Calculus'), findsNothing);
      await tester.tap(find.text('Data Structures'));
      await tester.pumpAndSettle();
      // Only in the field now; the list is closed.
      expect(find.text('Data Structures'), findsOneWidget);
      expect(find.text('struc'), findsNothing);
    });

    testWidgets('the cross removes a suggestion', (tester) async {
      await open(tester, subjects: ['Data Structures', 'Calculus']);
      final field = find.byType(TextFormField).first;
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove suggestion').last);
      await tester.pumpAndSettle();
      expect(removed, ['Calculus']);
      // The list stays open and nothing was picked.
      expect(find.text('Calculus'), findsNothing);
      expect(find.text('Data Structures'), findsOneWidget);

      await tester.enterText(field, 'calc');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove suggestion'), findsNothing);
    });

    testWidgets('a class can ring as an alarm', (tester) async {
      await open(tester, existing: existing);
      await tester.tap(find.text('Alarm'));
      await tester.pumpAndSettle();
      expect(find.textContaining('even on silent'), findsOneWidget);
      await tester.tap(find.text('Save class'));
      await tester.pumpAndSettle();
      expect(saved!.alarm, isTrue);
      expect(saved!.offsets, [5]);
    });

    testWidgets('new class reminds 5 minutes before by default', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(find.byType(TextFormField).first, ' OOP ');
      await tester.tap(find.text('Starts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save class'));
      await tester.pumpAndSettle();
      expect(saved!.subject, 'OOP');
      expect(saved!.weekday, 2);
      expect(saved!.offsets, [5]);
      expect(saved!.remindAt, [1440 + saved!.startMinutes - 5]);
    });

    testWidgets('custom reminders: hours, no duplicates, 24 hour limit', (
      tester,
    ) async {
      await open(tester, existing: existing);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '5');
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.text('You already have this reminder.'), findsOneWidget);

      await tester.tap(find.text('Hours'));
      await tester.enterText(field, '25');
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.text('At most 24 hours before.'), findsOneWidget);

      await tester.enterText(field, '24');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save class'));
      await tester.pumpAndSettle();
      expect(saved!.offsets, [5, 1440]);
    });

    testWidgets('allows at most 5 reminders', (tester) async {
      await open(tester, existing: existing);
      for (final label in ['At start', '10 min', '15 min', '30 min']) {
        await tester.tap(find.text(label));
        await tester.pump();
      }
      await tester.tap(find.text('1 hour'));
      await tester.pump();
      expect(find.textContaining('Remove one first.'), findsOneWidget);
      await tester.tap(find.text('Save class'));
      await tester.pumpAndSettle();
      expect(saved!.offsets, [0, 5, 10, 15, 30]);
    });

    testWidgets('small phone: scrolls back to the field that needs fixing', (
      tester,
    ) async {
      await open(tester, size: const Size(320, 568));
      await tester.ensureVisible(find.text('Save class'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save class'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a start time.').hitTestable(), findsOneWidget);
    });

    testWidgets('stays above the keyboard', (tester) async {
      await open(tester, size: const Size(360, 640));
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.showKeyboard(find.byType(TextFormField).last);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(TextFormField).last).bottom,
        lessThanOrEqualTo(360),
      );
    });

    testWidgets('a failed save keeps the sheet open', (tester) async {
      await open(tester, existing: existing, fails: true);
      await tester.tap(find.text('Save class'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not save'), findsOneWidget);
      expect(find.text('Save class'), findsOneWidget);
    });

    testWidgets('warns about an overlap but can still save', (tester) async {
      const other = TimetableClass(
        id: 'b',
        subject: 'Calculus',
        weekday: 2,
        startMinutes: 480,
        endMinutes: 560,
      );
      await open(tester, existing: existing, classes: [existing, other]);
      await tester.tap(find.text('Save class'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Calculus'), findsOneWidget);
      expect(saved, isNull);
      await tester.tap(find.text('Save anyway'));
      await tester.pumpAndSettle();
      expect(saved!.id, 'a');
      expect(find.text('Save class'), findsNothing);
    });
  });

  testWidgets('class card fits a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool? switched;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: TimetableClassCard(
            item: const TimetableClass(
              subject: 'Data Structures and Algorithms (Lab) Section B',
              room: 'Computer Lab 4, New Academic Block',
              teacher: 'Dr. Somebody With A Long Name',
              weekday: 1,
              startMinutes: 510,
              endMinutes: 590,
              offsets: [0, 5, 10, 90, 1440],
            ),
            clashes: true,
            onEdit: () {},
            onDelete: () {},
            onEnabled: (v) => switched = v,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(Switch));
    expect(switched, isFalse);
  });

  for (final wide in [true, false]) {
    testWidgets('dashboard tiles are in order and fit (wide: $wide)', (
      tester,
    ) async {
      // The narrowest wide layout: a 900 window less the sidebar and padding.
      tester.view.physicalSize = Size(wide ? 572 : 760, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: DashboardGrid(wide: wide),
            ),
          ),
        ),
      );
      final titles = tester
          .widgetList<GridItem>(find.byType(GridItem))
          .map((i) => i.title);
      expect(titles, [
        'Timetable Reminders',
        'Lost and Found',
        'LGU Student Portal',
        'GPA/CGPA Calculator',
      ]);
    });
  }
}
