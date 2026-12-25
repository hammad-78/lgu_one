import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:lgu_one/timetable/timetable_class.dart';
import 'package:lgu_one/timetable/timetable_service.dart';
import 'package:timezone/timezone.dart' as tz;

const int kSnoozeMinutes = 5;

/// How long an alarm nobody answers keeps ringing.
const Duration kAlarmRingTime = Duration(minutes: 2);

/// One ring: a class and how long before it starts. Travels as the
/// notification's payload, so Snooze and the alarm screen work without the
/// rest of the app.
class ClassAlarm {
  static const type = 'class_alarm';

  final String classId;
  final String subject;
  final String room;
  final int startMinutes;

  /// The chosen reminder (minutes before the start), which identifies the
  /// alarm among the class's others.
  final int offset;

  /// Minutes until the class starts when this rings; below 0 once it has.
  final int minutesLeft;
  final bool snoozed;

  const ClassAlarm({
    required this.classId,
    required this.subject,
    required this.room,
    required this.startMinutes,
    required this.offset,
    required this.minutesLeft,
    this.snoozed = false,
  });

  /// One alarm per reminder of [c], or none when it doesn't ring.
  static List<ClassAlarm> of(TimetableClass c) => [
    if (c.enabled && c.alarm)
      for (final offset in c.offsets)
        ClassAlarm(
          classId: c.id,
          subject: c.title,
          room: c.room,
          startMinutes: c.startMinutes,
          offset: offset,
          minutesLeft: offset,
        ),
  ];

  static ClassAlarm? fromPayload(String? payload) {
    try {
      final d = jsonDecode(payload ?? '');
      if (d is! Map || d['type'] != type) return null;
      return ClassAlarm(
        classId: d['classId'] as String,
        subject: d['subject'] as String,
        room: d['room'] as String,
        startMinutes: d['startMinutes'] as int,
        offset: d['offset'] as int,
        minutesLeft: d['minutesLeft'] as int,
        snoozed: d['snoozed'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  String get payload => jsonEncode({
    'type': type,
    'classId': classId,
    'subject': subject,
    'room': room,
    'startMinutes': startMinutes,
    'offset': offset,
    'minutesLeft': minutesLeft,
    'snoozed': snoozed,
  });

  /// The same on every run, so setting an alarm again replaces it. Above the
  /// ids NotificationService uses; a snoozed ring has its own, so it doesn't
  /// replace the weekly one.
  int get id {
    var hash = 0x811c9dc5;
    for (final unit in '$classId:$offset'.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return 0x40000000 | (hash & 0x1fffffff) | (snoozed ? 0x20000000 : 0);
  }

  ClassAlarm get snooze => ClassAlarm(
    classId: classId,
    subject: subject,
    room: room,
    startMinutes: startMinutes,
    offset: offset,
    minutesLeft: minutesLeft - kSnoozeMinutes,
    snoozed: true,
  );

  /// "Data Structures in 5 min", as the push notifications say it.
  String get title => minutesLeft > 0
      ? '$subject in ${formatOffset(minutesLeft)}'
      : minutesLeft == 0
      ? '$subject is starting now'
      : '$subject has started';

  String get body =>
      [formatTimeOfDay(startMinutes), if (room.isNotEmpty) room].join(', ');
}

/// The first time after [now] that is minute [weekMinute] of the week in
/// Pakistan (see [computeRemindAt]).
DateTime nextWeekMinute(int weekMinute, DateTime now) {
  // 1 January 1970 was a Thursday, three days after Monday.
  const shift = 5 * 60 + 3 * kMinutesPerDay;
  final minute = now.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;
  var wait = (weekMinute - minute - shift) % kMinutesPerWeek;
  if (wait == 0) wait = kMinutesPerWeek;
  return DateTime.fromMillisecondsSinceEpoch(
    (minute + wait) * Duration.millisecondsPerMinute,
    isUtc: true,
  );
}

/// Sets the ringing alarms of the student's classes on this phone (Android
/// only). They ring without internet, but a class changed on another device
/// only reaches this phone when the app is opened.
class ClassAlarms {
  ClassAlarms._();

  static const _dismissAction = 'class_alarm_dismiss';
  static const _snoozeAction = 'class_alarm_snooze';
  static const _native = MethodChannel('lgu_one/alarm');
  static final _plugin = FlutterLocalNotificationsPlugin();

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  static bool _started = false;
  static StreamSubscription<void>? _classes;
  static List<TimetableClass>? _latest;
  static Future<void> _working = Future.value();

  /// Keeps this phone's alarms the same as the signed-in student's classes,
  /// and removes them on sign-out. Call after the notifications plugin is
  /// initialized.
  static void start() {
    if (!isSupported || _started) return;
    _started = true;
    FirebaseAuth.instance.authStateChanges().listen((user) {
      _classes?.cancel();
      _classes = null;
      if (user == null) {
        _set(const []);
        return;
      }
      var first = true;
      _classes = TimetableService.alarmClasses(user.uid).listen((result) {
        // Nothing stored on the phone yet isn't the same as no alarms.
        final unknown = first && result.fromCache && result.classes.isEmpty;
        first = false;
        if (!unknown) _set(result.classes);
      }, onError: (Object e) => debugPrint('Class alarms: $e'));
    });
  }

  /// Sets the alarms again, for example once the permission is granted.
  static Future<void> refresh() async {
    final latest = _latest;
    if (latest != null) await _set(latest);
  }

  static Future<void> _set(List<TimetableClass> classes) {
    _latest = classes;
    // One at a time, so an older list can't undo a newer one.
    return _working = _working.then((_) => _apply(classes)).catchError((
      Object e,
    ) {
      debugPrint('Could not set class alarms: $e');
    });
  }

  static Future<void> _apply(List<TimetableClass> classes) async {
    final alarms = [for (final c in classes) ...ClassAlarm.of(c)];
    final weekly = {for (final a in alarms) a.id};
    final ringing = {for (final a in alarms) a.classId};
    for (final pending in await _plugin.pendingNotificationRequests()) {
      final alarm = ClassAlarm.fromPayload(pending.payload);
      if (alarm == null) continue;
      final keep = alarm.snoozed
          ? ringing.contains(alarm.classId)
          : weekly.contains(pending.id);
      if (!keep) await _plugin.cancel(id: pending.id);
    }
    final now = DateTime.now();
    for (final c in classes) {
      for (final alarm in ClassAlarm.of(c)) {
        final [weekMinute] = computeRemindAt(
          weekday: c.weekday,
          startMinutes: c.startMinutes,
          offsets: [alarm.offset],
          enabled: true,
        );
        await _schedule(alarm, nextWeekMinute(weekMinute, now), weekly: true);
      }
    }
  }

  static Future<void> _schedule(
    ClassAlarm alarm,
    DateTime at, {
    required bool weekly,
  }) async {
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    await _plugin.zonedSchedule(
      id: alarm.id,
      title: alarm.title,
      body: alarm.body,
      payload: alarm.payload,
      // Pakistan has no daylight saving, so a weekly time in UTC is one there.
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      matchDateTimeComponents: weekly
          ? DateTimeComponents.dayOfWeekAndTime
          : null,
      // Without the permission it may ring some minutes late.
      androidScheduleMode: exact
          ? AndroidScheduleMode.alarmClock
          : AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'class_alarms',
          'Class alarms',
          channelDescription: 'Rings before classes you set an alarm for.',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          sound: const UriAndroidNotificationSound(
            'content://settings/system/alarm_alert',
          ),
          vibrationPattern: Int64List.fromList([0, 800, 600, 800, 600]),
          // FLAG_INSISTENT: repeats the sound until it is answered.
          additionalFlags: Int32List.fromList([4]),
          timeoutAfter: kAlarmRingTime.inMilliseconds,
          fullScreenIntent: true,
          visibility: NotificationVisibility.public,
          autoCancel: false,
          ongoing: true,
          actions: const [
            AndroidNotificationAction(
              _snoozeAction,
              'Snooze $kSnoozeMinutes min',
            ),
            AndroidNotificationAction(_dismissAction, 'Dismiss'),
          ],
        ),
      ),
    );
  }

  /// Rings again in [kSnoozeMinutes].
  static Future<void> snooze(ClassAlarm alarm) => _schedule(
    alarm.snooze,
    DateTime.now().add(const Duration(minutes: kSnoozeMinutes)),
    weekly: false,
  );

  /// Handles the notification's buttons, which work without opening the app.
  static Future<void> onAction(NotificationResponse response) async {
    if (response.actionId != _snoozeAction) return;
    // Runs in its own isolate, where the plugins aren't set up yet.
    DartPluginRegistrant.ensureInitialized();
    final alarm = ClassAlarm.fromPayload(response.payload);
    if (alarm != null) await snooze(alarm);
  }

  /// The alarm that opened the app and is still ringing, if any.
  static Future<ClassAlarm?> launchAlarm() async {
    if (!isSupported) return null;
    try {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch == null || !launch.didNotificationLaunchApp) return null;
      final alarm = ClassAlarm.fromPayload(
        launch.notificationResponse?.payload,
      );
      if (alarm == null) return null;
      final ringing = await _native.invokeMethod<bool>('isRinging', alarm.id);
      return ringing == true ? alarm : null;
    } catch (e) {
      debugPrint('Could not read the launch alarm: $e');
      return null;
    }
  }

  /// Stops the sound and lets the lock screen cover the app again. Not
  /// plugin.cancel, which would also end the weekly alarm.
  static Future<void> stopRinging(ClassAlarm alarm) async {
    if (isSupported) await _native.invokeMethod<void>('stop', alarm.id);
  }

  /// What the student still has to allow for alarms to work fully.
  static Future<AlarmPermission?> missingPermission() async {
    if (!isSupported) return null;
    if (!(await _android?.canScheduleExactNotifications() ?? true)) {
      return AlarmPermission.exact;
    }
    if (await _native.invokeMethod<bool>('canShowFullScreen') == false) {
      return AlarmPermission.fullScreen;
    }
    return null;
  }

  /// Opens the system page to allow [permission].
  static Future<void> request(AlarmPermission permission) async {
    switch (permission) {
      case AlarmPermission.exact:
        await _android?.requestExactAlarmsPermission();
        await refresh();
      case AlarmPermission.fullScreen:
        await _android?.requestFullScreenIntentPermission();
    }
  }
}

enum AlarmPermission { exact, fullScreen }
