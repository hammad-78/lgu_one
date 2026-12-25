import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:lgu_one/timetable/timetable_class.dart';

/// The student's classes (`timetable_reminders`). The sendTimetableReminders
/// Cloud Function reads `remindAt` to send the pushes.
class TimetableService {
  TimetableService._();

  static CollectionReference<Map<String, dynamic>> get _classes =>
      FirebaseFirestore.instance.collection('timetable_reminders');

  static Query<Map<String, dynamic>> query(String uid) =>
      _classes.where('userId', isEqualTo: uid);

  /// The student's classes, earliest in the day first.
  static Stream<List<TimetableClass>> classes(String uid) =>
      query(uid).snapshots().map(
        (snap) =>
            snap.docs.map(TimetableClass.fromDoc).toList()
              ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes)),
      );

  /// The classes that ring this phone, and whether they come from its own
  /// copy because the server hasn't answered yet.
  static Stream<({List<TimetableClass> classes, bool fromCache})> alarmClasses(
    String uid,
  ) => query(uid)
      .where('alarm', isEqualTo: true)
      .snapshots()
      .map(
        (snap) => (
          classes: snap.docs.map(TimetableClass.fromDoc).toList(),
          fromCache: snap.metadata.isFromCache,
        ),
      );

  /// Adds the class, or updates it when it already has an id.
  static Future<bool> save(String uid, TimetableClass c) {
    final now = FieldValue.serverTimestamp();
    return _synced(
      c.id.isEmpty
          ? _classes.doc().set({
              ...c.toMap(),
              'userId': uid,
              'createdAt': now,
              'updatedAt': now,
            })
          : _classes.doc(c.id).update({...c.toMap(), 'updatedAt': now}),
    );
  }

  static Future<bool> delete(String id) => _synced(_classes.doc(id).delete());

  /// Offline, Firestore keeps a write and its future waits for the
  /// connection. Returns false then, instead of leaving the screen waiting.
  static Future<bool> _synced(Future<void> write) async {
    try {
      await write.timeout(const Duration(seconds: 8));
      return true;
    } on TimeoutException {
      return false;
    }
  }
}
