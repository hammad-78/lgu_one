import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Hashing for the secret codes of Lost & Found posts made before student
/// sign-in. New posts are tied to the student's account instead; an old
/// post's code is used once to claim it.
class SecretKeyUtil {
  SecretKeyUtil._();

  /// One-way SHA-256 hash of the code. Trims and uppercases first so a
  /// stray space or lowercase letter at entry time doesn't fail a
  /// legitimate match.
  static String hash(String key) {
    final normalized = key.trim().toUpperCase();
    final bytes = utf8.encode(normalized);
    return sha256.convert(bytes).toString();
  }
}
