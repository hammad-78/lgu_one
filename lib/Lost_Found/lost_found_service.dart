import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import 'lost_found_item.dart';
import 'secret_key_util.dart';

class LostFoundService {
  final _firestore = FirebaseFirestore.instance;
  final _storage = FirebaseStorage.instance;
  static const _collection = 'lost_found_items';

  /// Streams all items ordered by newest first. Status/type/category/search
  /// filtering all happens client-side in the listings screen.
  Stream<List<LostFoundItem>> getItems() {
    return _firestore
        .collection(_collection)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs.map((d) => LostFoundItem.fromDoc(d)).toList());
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

  /// Creates a listing owned by [ownerUid], waiting for admin approval.
  Future<void> postItem({
    required String ownerUid,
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
      'ownerUid': ownerUid,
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
    String ownerUid,
    String enteredKey,
  ) async {
    final ref = _firestore.collection(_collection).doc(itemId);
    await ref.update({
      'ownerUid': ownerUid,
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

  /// Admin methods to approve or reject listings
  Future<void> updateItemStatus(String itemId, String status) async {
    await _firestore.collection(_collection).doc(itemId).update({
      'status': status,
    });
  }
}
