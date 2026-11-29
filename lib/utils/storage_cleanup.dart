import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

/// Deletes the Firebase Storage file behind [url], if it is one of this
/// project's files. External links (an image hosted elsewhere), empty values
/// and files that are already gone are skipped quietly.
///
/// Never throws: callers delete the Firestore document first, and a leftover
/// image shouldn't turn a successful delete into an error. Failures are
/// logged.
Future<void> deleteStorageFile(String? url) async {
  final value = url?.trim() ?? '';
  if (value.isEmpty) return;

  final storage = FirebaseStorage.instance;
  final Reference ref;
  try {
    ref = storage.refFromURL(value);
  } catch (_) {
    return; // Not a Firebase Storage link.
  }
  if (ref.bucket != storage.bucket) return; // Another project's file.

  try {
    await ref.delete();
  } on FirebaseException catch (e) {
    if (e.code != 'object-not-found') {
      debugPrint('Could not delete ${ref.fullPath}: ${e.code} ${e.message}');
    }
  } catch (e) {
    debugPrint('Could not delete ${ref.fullPath}: $e');
  }
}

/// Deletes the old image after an edit, when [newUrl] replaced or removed it.
Future<void> deleteReplacedStorageFile(String? oldUrl, String? newUrl) async {
  final before = oldUrl?.trim() ?? '';
  if (before.isEmpty || before == (newUrl?.trim() ?? '')) return;
  await deleteStorageFile(before);
}
