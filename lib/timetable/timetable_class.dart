import 'package:cloud_firestore/cloud_firestore.dart';

const int kMinutesPerDay = 1440;
const int kMinutesPerWeek = 7 * kMinutesPerDay;

/// Reminders a class can have, and the earliest one (24 hours before).
const int kMaxReminders = 5;
const int kMaxReminderOffset = kMinutesPerDay;
const List<int> kDefaultReminders = [5];

const List<String> kWeekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// When a class's reminders fire, as minutes of the week in Pakistan time
/// (0 is Monday 00:00, 10079 is Sunday 23:59). One entry per offset, wrapping
/// into the week before; empty while reminders are off.
///
/// functions/timetable.js does the same sum when it sends them.
List<int> computeRemindAt({
  required int weekday,
  required int startMinutes,
  required List<int> offsets,
  required bool enabled,
}) => enabled
    ? [
        for (final offset in offsets)
          ((weekday - 1) * kMinutesPerDay + startMinutes - offset) %
              kMinutesPerWeek,
      ]
    : const [];

/// Today's weekday in Pakistan (1 is Monday), where the classes are.
int weekdayInPakistan([DateTime? now]) =>
    (now ?? DateTime.now()).toUtc().add(const Duration(hours: 5)).weekday;

/// "8:30 am" for 510.
String formatTimeOfDay(int minutes) {
  final hour = minutes ~/ 60;
  final minute = (minutes % 60).toString().padLeft(2, '0');
  return '${hour % 12 == 0 ? 12 : hour % 12}:$minute '
      '${hour < 12 ? 'am' : 'pm'}';
}

/// "At start", "15 min", "1 hour", "1 hr 30 min".
String formatOffset(int offset) {
  if (offset == 0) return 'At start';
  final hours = offset ~/ 60;
  final minutes = offset % 60;
  if (hours == 0) return '$minutes min';
  if (minutes == 0) return hours == 1 ? '1 hour' : '$hours hours';
  return '$hours hr $minutes min';
}

/// One weekly class (`timetable_reminders/{id}`).
class TimetableClass {
  /// Empty until it is saved.
  final String id;

  /// Optional; show [title] instead.
  final String subject;
  final String room;
  final String teacher;

  /// 1 is Monday, 7 is Sunday.
  final int weekday;

  /// Minutes after midnight.
  final int startMinutes;
  final int? endMinutes;

  /// Minutes before the start to send a reminder. Kept while [enabled] is
  /// false, so turning reminders back on restores them.
  final List<int> offsets;
  final bool enabled;

  /// Rings on the student's phone (class_alarms.dart) instead of being sent
  /// as a notification.
  final bool alarm;

  const TimetableClass({
    this.id = '',
    this.subject = '',
    this.room = '',
    this.teacher = '',
    required this.weekday,
    required this.startMinutes,
    this.endMinutes,
    this.offsets = kDefaultReminders,
    this.enabled = true,
    this.alarm = false,
  });

  factory TimetableClass.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    int toInt(dynamic v, int fallback) => v is num ? v.toInt() : fallback;
    final offsets = d['offsets'];
    return TimetableClass(
      id: doc.id,
      subject: (d['subject'] ?? '').toString(),
      room: (d['room'] ?? '').toString(),
      teacher: (d['teacher'] ?? '').toString(),
      weekday: toInt(d['weekday'], 1).clamp(1, 7),
      startMinutes: toInt(d['startMinutes'], 0).clamp(0, kMinutesPerDay - 1),
      endMinutes: d['endMinutes'] is num ? toInt(d['endMinutes'], 0) : null,
      offsets: offsets is List
          ? [for (final o in offsets.whereType<num>()) o.toInt()]
          : const [],
      enabled: d['enabled'] == true,
      alarm: d['alarm'] == true,
    );
  }

  /// Empty for alarms: the phone rings those, so nothing is sent.
  List<int> get remindAt => computeRemindAt(
    weekday: weekday,
    startMinutes: startMinutes,
    offsets: offsets,
    enabled: enabled && !alarm,
  );

  /// The fields the student edits, ready to store.
  Map<String, dynamic> toMap() => {
    'subject': subject,
    'room': room,
    'teacher': teacher,
    'weekday': weekday,
    'startMinutes': startMinutes,
    'endMinutes': endMinutes,
    'offsets': offsets,
    'enabled': enabled,
    'alarm': alarm,
    'remindAt': remindAt,
  };

  TimetableClass withEnabled(bool value) => TimetableClass(
    id: id,
    subject: subject,
    room: room,
    teacher: teacher,
    weekday: weekday,
    startMinutes: startMinutes,
    endMinutes: endMinutes,
    offsets: offsets,
    enabled: value,
    alarm: alarm,
  );

  /// True when both classes are on at the same time. A class with no end time
  /// only clashes with one that is on when it starts.
  bool overlaps(TimetableClass other) {
    final end = endMinutes ?? startMinutes + 1;
    final otherEnd = other.endMinutes ?? other.startMinutes + 1;
    return weekday == other.weekday &&
        startMinutes < otherEnd &&
        other.startMinutes < end;
  }

  /// The subject, or "Class" when there is none.
  String get title => subject.isEmpty ? 'Class' : subject;

  /// "8:30 am – 9:50 am".
  String get timeLabel => endMinutes == null
      ? formatTimeOfDay(startMinutes)
      : '${formatTimeOfDay(startMinutes)} – ${formatTimeOfDay(endMinutes!)}';

  /// "Reminds 15 min, 5 min before", "Reminds at start".
  String get reminderLabel {
    if (!enabled || offsets.isEmpty) return 'Reminders off';
    final before = offsets.where((o) => o > 0).toList()
      ..sort((a, b) => b.compareTo(a));
    return '${alarm ? 'Rings' : 'Reminds'} ${[if (before.isNotEmpty) '${before.map(formatOffset).join(', ')} before', if (offsets.contains(0)) 'at start'].join(' and ')}';
  }
}
