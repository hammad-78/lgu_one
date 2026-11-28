import 'package:flutter/material.dart';
import 'package:lgu_one/collaboration/collab_owner.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Gate for student-only features (Lost & Found, Ventures): the student must
/// be signed in with their LGU Google account.
class LguEmailGate {
  /// Where older versions remembered a typed-in email. Only cleared now.
  static const String prefsKey = 'lgu_student_email';

  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+\-]+@([A-Za-z0-9\-]+\.)*lgu\.edu\.pk$',
    caseSensitive: false,
  );

  static bool isValid(String email) => _emailRegex.hasMatch(email.trim());

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsKey);
  }

  /// Returns true if a student is signed in, asking them to sign in with
  /// Google first if needed.
  static Future<bool> ensureVerified(BuildContext context) async {
    final student = await CollabOwner.requireStudent(
      context,
      title: 'Sign in',
      message:
          'with your LGU Google '
          'account to use it.',
    );
    return student != null;
  }
}
