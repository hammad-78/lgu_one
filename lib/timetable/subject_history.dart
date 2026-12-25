import 'package:lgu_one/timetable/timetable_class.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The subjects a student has entered, kept on this phone to suggest them
/// when adding a class. Separate for each account.
class SubjectHistory {
  SubjectHistory._();

  static const _max = 30;

  static String _key(String uid) => 'timetable_subjects_$uid';

  /// Removed suggestions, so a subject still in the timetable stays away too.
  static String _removedKey(String uid) => 'timetable_subjects_removed_$uid';

  /// Entered subjects, latest first, then any others in [classes] (added on
  /// another device, say).
  static Future<List<String>> load(
    String uid,
    List<TimetableClass> classes,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final removed = prefs.getStringList(_removedKey(uid)) ?? const [];
    return _unique([
      ...prefs.getStringList(_key(uid)) ?? const [],
      ...classes.map((c) => c.subject),
    ]).where((s) => !removed.contains(s.toLowerCase())).toList();
  }

  /// Remembers [subject], also when it was removed before.
  static Future<void> add(String uid, String subject) async {
    if (subject.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final subjects = _unique([
      subject,
      ...prefs.getStringList(_key(uid)) ?? const [],
    ]);
    await prefs.setStringList(_key(uid), subjects.take(_max).toList());
    final removed = prefs.getStringList(_removedKey(uid)) ?? [];
    if (removed.remove(subject.toLowerCase())) {
      await prefs.setStringList(_removedKey(uid), removed);
    }
  }

  /// Stops suggesting [subject] until it is entered again.
  static Future<void> remove(String uid, String subject) async {
    final prefs = await SharedPreferences.getInstance();
    final name = subject.toLowerCase();
    await prefs.setStringList(_key(uid), [
      for (final s in prefs.getStringList(_key(uid)) ?? const <String>[])
        if (s.toLowerCase() != name) s,
    ]);
    await prefs.setStringList(_removedKey(uid), [
      ...{...prefs.getStringList(_removedKey(uid)) ?? const [], name},
    ]);
  }

  static Future<void> clear(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(uid));
    await prefs.remove(_removedKey(uid));
  }

  /// Drops blanks and repeats, ignoring upper and lower case.
  static List<String> _unique(List<String> subjects) {
    final seen = <String>{};
    return [
      for (final s in subjects)
        if (s.isNotEmpty && seen.add(s.toLowerCase())) s,
    ];
  }
}
