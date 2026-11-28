import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/auth/student_auth_service.dart';
import 'package:lgu_one/auth/student_sign_in_dialog.dart';

/// Who owns a collaboration post.
///
/// Posts made since student sign-in carry `info.ownerUid` and can only be
/// changed by that student (or an admin). Older posts have no owner and are
/// still unlocked with the secret key they were created with.
class CollabOwner {
  CollabOwner._();

  static String? ownerUid(Map<String, dynamic> info) {
    final uid = info['ownerUid'];
    return uid is String && uid.isNotEmpty ? uid : null;
  }

  /// A post from before owners existed.
  static bool isLegacy(Map<String, dynamic> info) => ownerUid(info) == null;

  /// True when the signed-in student owns [info].
  static bool isMine(Map<String, dynamic> info) {
    final uid = ownerUid(info);
    return uid != null &&
        uid == StudentAuthService.instance.currentStudent?.uid;
  }

  /// The signed-in student, asking them to sign in with their LGU Google
  /// account first if needed. Returns null if they don't.
  static Future<User?> requireStudent(
    BuildContext context, {
    String title = 'Sign in to post',
    String message =
        'Posts are tied to your LGU Google account, so only you can edit '
        'or delete them. No secret key needed.',
  }) async {
    final auth = StudentAuthService.instance;
    final current = auth.currentStudent;
    if (current != null) return current;

    return showStudentSignInDialog(context, title: title, message: message);
  }

  /// Like [requireStudent], for creating something (a post, an idea, a
  /// report): also returns null, with an explanation, when an admin has
  /// blocked the student.
  static Future<User?> requireActiveStudent(
    BuildContext context, {
    String title = 'Sign in to post',
    String message =
        'Posts are tied to your LGU Google account, so only you can edit '
        'or delete them. No secret key needed.',
  }) async {
    final student = await requireStudent(
      context,
      title: title,
      message: message,
    );
    if (student == null || !context.mounted) return null;
    if (!await StudentAuthService.instance.isBlocked(student.uid)) {
      return student;
    }
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.block),
          title: const Text("You can't post right now"),
          content: const Text(
            'An admin has blocked your account from posting and reporting. '
            'If you think this is a mistake, contact LGU Connect support.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
    return null;
  }
}
