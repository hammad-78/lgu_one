import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import 'lost_found_item.dart';
import 'secret_key_util.dart';

class LostFoundService {
  final _firestore = FirebaseFirestore.instance;
  final _storage = FirebaseStorage.instance;
  static const _collection = 'lost_found_items';

  Query<Map<String, dynamic>> get itemsQuery =>
      _firestore.collection(_collection).orderBy('createdAt', descending: true);

  /// Streams all items ordered by newest first. Status/type/category/search
  /// filtering all happens client-side in the listings screen.
  Stream<List<LostFoundItem>> getItems() {
    return itemsQuery.snapshots().map(
      (snap) => snap.docs.map((d) => LostFoundItem.fromDoc(d)).toList(),
    );
  }

  Future<List<String>> _uploadImages(String itemId, List<File> images) async {
    final urls = <String>[];
    final stamp = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < images.length; i++) {
      final ref = _storage.ref('lost_found/$itemId/${stamp}_$i.jpg');
      await ref.putFile(images[i], SettableMetadata(contentType: 'image/jpeg'));
      urls.add(await ref.getDownloadURL());
    }
    return urls;
  }

  /// Reasons a student can pick when reporting a post.
  static const List<String> reportReasons = [
    'Spam or fake post',
    'Scam or fraud',
    'Inappropriate content',
    'Personal information shared',
    'Other',
  ];

  /// Name and photo shown on the post, from the student's profile (which
  /// they may have edited) with their Google account as the fallback.
  Future<Map<String, dynamic>> _ownerFields(User owner) async {
    var profile = <String, dynamic>{};
    try {
      final snap = await _firestore.collection('users').doc(owner.uid).get();
      profile = snap.data() ?? const {};
    } catch (_) {}
    final profileName = (profile['name'] ?? '').toString().trim();
    final name = profileName.isNotEmpty
        ? profileName
        : (owner.displayName ?? owner.email?.split('@').first ?? 'Student');
    final photo = profile.containsKey('photoUrl')
        ? profile['photoUrl'] as String?
        : owner.photoURL;
    return {
      'ownerUid': owner.uid,
      'ownerName': name.length > 80 ? name.substring(0, 80) : name,
      'ownerPhotoUrl': photo,
    };
  }

  /// Creates a listing owned by [owner], waiting for admin approval.
  Future<void> postItem({
    required User owner,
    required String type,
    required String category,
    required String title,
    required String description,
    required String location,
    required DateTime date,
    required String whatsappNumber,
    required List<File> images,
    String? authorToken,
  }) async {
    final docRef = _firestore.collection(_collection).doc();
    final imageUrls = images.isNotEmpty
        ? await _uploadImages(docRef.id, images)
        : <String>[];

    await docRef.set({
      ...await _ownerFields(owner),
      'type': type,
      'category': category,
      'title': title,
      'description': description,
      'imageUrls': imageUrls,
      'location': location,
      'date': Timestamp.fromDate(date),
      'whatsappNumber': whatsappNumber,
      'status': 'pending', // Initially pending admin approval
      'createdAt': FieldValue.serverTimestamp(),
      'authorToken': authorToken,
    });
  }

  /// True when [enteredKey] is the secret code of a legacy [item].
  static bool matchesSecretKey(LostFoundItem item, String enteredKey) =>
      item.secretKeyHash.isNotEmpty &&
      item.secretKeyHash == SecretKeyUtil.hash(enteredKey);

  /// Makes the signed-in student the owner of a legacy post, proving it with
  /// the post's secret code. The rules check the code against the stored
  /// hash; the code and hash are then removed, so the post is managed by
  /// account from now on.
  Future<void> claimLegacyItem(
    String itemId,
    User owner,
    String enteredKey,
  ) async {
    final ref = _firestore.collection(_collection).doc(itemId);
    await ref.update({
      ...await _ownerFields(owner),
      'secretKeyProof': enteredKey.trim().toUpperCase(),
      'secretKeyHash': FieldValue.delete(),
    });
    await ref.update({'secretKeyProof': FieldValue.delete()});
  }

  Future<void> updateItem({
    required String itemId,
    required String type,
    required String category,
    required String title,
    required String description,
    required String location,
    required DateTime date,
    required String whatsappNumber,
    required List<String> keptImageUrls,
    required List<String> removedImageUrls,
    required List<File> newImages,
  }) async {
    final uploaded = newImages.isNotEmpty
        ? await _uploadImages(itemId, newImages)
        : <String>[];

    await _firestore.collection(_collection).doc(itemId).update({
      'type': type,
      'category': category,
      'title': title,
      'description': description,
      'location': location,
      'date': Timestamp.fromDate(date),
      'whatsappNumber': whatsappNumber,
      'imageUrls': [...keptImageUrls, ...uploaded],
    });

    for (final url in removedImageUrls) {
      try {
        await _storage.refFromURL(url).delete();
      } catch (_) {}
    }
  }

  Future<void> deleteItem(String itemId) async {
    final docRef = _firestore.collection(_collection).doc(itemId);
    final snapshot = await docRef.get();
    final imageUrls = List<String>.from(
      snapshot.data()?['imageUrls'] as List? ?? const [],
    );
    final references = <String, Reference>{};

    for (final url in imageUrls) {
      final reference = _storage.refFromURL(url);
      references[reference.fullPath] = reference;
    }

    // Include any legacy or orphaned files that still live under this item.
    final listed = await _storage.ref('lost_found/$itemId').listAll();
    for (final reference in listed.items) {
      references[reference.fullPath] = reference;
    }

    await Future.wait(
      references.values.map((reference) async {
        try {
          await reference.delete();
        } on FirebaseException catch (error) {
          if (error.code != 'object-not-found' &&
              error.code != 'storage/object-not-found') {
            rethrow;
          }
        }
      }),
    );

    await docRef.delete();
  }

  /// The owner marks their live post as returned/found ([resolved] true),
  /// or puts a resolved post back on the board.
  Future<void> setResolved(String itemId, bool resolved) async {
    await _firestore.collection(_collection).doc(itemId).update({
      'status': resolved ? 'resolved' : 'active',
    });
  }

  /// Reports [itemId] for admins to review. One report per student per
  /// post: the report's id is fixed, and students may read only their own.
  /// Returns false if this student already reported the post.
  Future<bool> reportItem({
    required String itemId,
    required String reporterUid,
    required String reason,
    required String details,
  }) async {
    final ref = _firestore
        .collection('lost_found_reports')
        .doc('${itemId}_$reporterUid');
    if ((await ref.get()).exists) return false;
    await ref.set({
      'itemId': itemId,
      'reporterUid': reporterUid,
      'reason': reason,
      'details': details.trim(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return true;
  }

  /// Admin: the reports on [itemId], newest first.
  Future<List<Map<String, dynamic>>> reportsFor(String itemId) async {
    final snap = await _firestore
        .collection('lost_found_reports')
        .where('itemId', isEqualTo: itemId)
        .get();
    final reports = snap.docs.map((d) => d.data()).toList()
      ..sort((a, b) {
        final at = a['createdAt'], bt = b['createdAt'];
        if (at is! Timestamp || bt is! Timestamp) return 0;
        return bt.compareTo(at);
      });
    return reports;
  }

  /// Admin: removes every report on [itemId].
  Future<void> dismissReports(String itemId) async {
    final snap = await _firestore
        .collection('lost_found_reports')
        .where('itemId', isEqualTo: itemId)
        .get();
    final batch = _firestore.batch();
    for (final doc in snap.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  /// Admin methods to approve or reject listings
  Future<void> updateItemStatus(String itemId, String status) async {
    await _firestore.collection(_collection).doc(itemId).update({
      'status': status,
    });
  }
}
