import 'package:cloud_firestore/cloud_firestore.dart';

/// Categories shown in both the post form and the listings filter.
const List<String> lostFoundCategories = [
  'Electronics',
  'ID Card',
  'Bag',
  'Books',
  'Keys',
  'Documents',
  'Clothing',
  'Other',
];

class LostFoundItem {
  final String id;
  final String type; // 'lost' or 'found'
  final String category;
  final String title;
  final String description;
  final List<String> imageUrls;
  final String location;
  final DateTime date;
  final String
  whatsappNumber; // Pakistani international digits, e.g. 923001234567
  /// The student who posted it. Null on posts from before student sign-in;
  /// those are unlocked once with their secret code (see [secretKeyHash]).
  final String? ownerUid;

  /// Poster's name and photo, copied from their profile when they posted.
  final String ownerName;
  final String? ownerPhotoUrl;
  final String secretKeyHash; // Legacy posts only: SHA-256 of the code
  final String status; // 'pending', 'active', 'rejected', 'resolved'
  final DateTime createdAt;

  const LostFoundItem({
    required this.id,
    required this.type,
    required this.category,
    required this.title,
    required this.description,
    required this.imageUrls,
    required this.location,
    required this.date,
    required this.whatsappNumber,
    required this.ownerUid,
    this.ownerName = '',
    this.ownerPhotoUrl,
    required this.secretKeyHash,
    required this.status,
    required this.createdAt,
  });

  factory LostFoundItem.fromDoc(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return LostFoundItem(
      id: doc.id,
      type: data['type'] as String? ?? 'lost',
      category: data['category'] as String? ?? 'Other',
      title: data['title'] as String? ?? '',
      description: data['description'] as String? ?? '',
      imageUrls: List<String>.from(data['imageUrls'] as List? ?? const []),
      location: data['location'] as String? ?? '',
      date: (data['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
      whatsappNumber: data['whatsappNumber'] as String? ?? '',
      ownerUid: (data['ownerUid'] as String?)?.isNotEmpty == true
          ? data['ownerUid'] as String
          : null,
      ownerName: (data['ownerName'] ?? '').toString(),
      ownerPhotoUrl: (data['ownerPhotoUrl'] as String?)?.isNotEmpty == true
          ? data['ownerPhotoUrl'] as String
          : null,
      secretKeyHash: data['secretKeyHash'] as String? ?? '',
      status: data['status'] as String? ?? 'pending',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  /// A post from before owners existed that can still be claimed with its
  /// secret code.
  bool get isLegacy => ownerUid == null && secretKeyHash.isNotEmpty;

  bool isOwnedBy(String? uid) => uid != null && ownerUid == uid;
}
