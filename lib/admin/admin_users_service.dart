import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// One student account as admins see it, with counts of their activity.
class AdminStudent {
  final String uid;
  final String name;
  final String email;
  final String? photoUrl;
  final DateTime? joinedAt;
  final DateTime? lastSignInAt;
  final bool blocked;
  final int lostFoundPosts;
  final int venturePosts;

  /// Reports other students filed against this student's posts.
  final int reportsAgainst;

  const AdminStudent({
    required this.uid,
    required this.name,
    required this.email,
    required this.photoUrl,
    required this.joinedAt,
    required this.lastSignInAt,
    required this.blocked,
    required this.lostFoundPosts,
    required this.venturePosts,
    required this.reportsAgainst,
  });

  bool matches(String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    return name.toLowerCase().contains(q) || email.toLowerCase().contains(q);
  }
}

/// A post of the student's, for the admin's user detail screen.
class AdminStudentPost {
  final String id;
  final String title;
  final String status;
  final String kind; // 'Lost & Found' or 'Ventures'
  final DateTime? createdAt;

  const AdminStudentPost({
    required this.id,
    required this.title,
    required this.status,
    required this.kind,
    required this.createdAt,
  });
}

/// Reads student accounts for admins, and blocks or deletes them.
class AdminUsersService {
  final _db = FirebaseFirestore.instance;

  static DateTime? _date(dynamic value) =>
      value is Timestamp ? value.toDate() : null;

  Query<Map<String, dynamic>> get studentsQuery =>
      _db.collection('users').where('role', isEqualTo: 'student');

  /// Live list of students with their post and report counts, most
  /// recently active first. Counts come from the posts and reports
  /// collections, so they stay right without extra bookkeeping.
  Stream<List<AdminStudent>> students() {
    return studentsQuery.snapshots().asyncMap((userSnap) async {
      final results = await Future.wait([
        _db.collection('lost_found_items').get(),
        _db.collection('collaborations').get(),
        _db.collection('lost_found_reports').get(),
      ]);
      final lostFound = results[0], collabs = results[1], reports = results[2];

      final lfCount = <String, int>{};
      final postOwner = <String, String>{};
      for (final doc in lostFound.docs) {
        final owner = (doc.data()['ownerUid'] ?? '').toString();
        if (owner.isEmpty) continue;
        lfCount[owner] = (lfCount[owner] ?? 0) + 1;
        postOwner[doc.id] = owner;
      }
      final ventureCount = <String, int>{};
      for (final doc in collabs.docs) {
        final info = doc.data()['info'];
        final owner = info is Map ? (info['ownerUid'] ?? '').toString() : '';
        if (owner.isEmpty) continue;
        ventureCount[owner] = (ventureCount[owner] ?? 0) + 1;
      }
      final reportCount = <String, int>{};
      for (final doc in reports.docs) {
        final owner = postOwner[(doc.data()['itemId'] ?? '').toString()];
        if (owner == null) continue;
        reportCount[owner] = (reportCount[owner] ?? 0) + 1;
      }

      final list = userSnap.docs.map((doc) {
        final d = doc.data();
        final photo = (d['photoUrl'] ?? '').toString();
        return AdminStudent(
          uid: doc.id,
          name: (d['name'] ?? '').toString().trim().isEmpty
              ? 'Unnamed student'
              : d['name'].toString().trim(),
          email: (d['email'] ?? '').toString(),
          photoUrl: photo.isEmpty ? null : photo,
          joinedAt: _date(d['createdAt']),
          lastSignInAt: _date(d['lastLoginAt']),
          blocked: d['blocked'] == true,
          lostFoundPosts: lfCount[doc.id] ?? 0,
          venturePosts: ventureCount[doc.id] ?? 0,
          reportsAgainst: reportCount[doc.id] ?? 0,
        );
      }).toList();
      list.sort((a, b) {
        final at = a.lastSignInAt, bt = b.lastSignInAt;
        if (at == null && bt == null) return a.name.compareTo(b.name);
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
      return list;
    });
  }

  /// The student's Lost & Found and Ventures posts, newest first. With
  /// [fresh], fails rather than fall back to the offline cache.
  Future<List<AdminStudentPost>> postsOf(
    String uid, {
    bool fresh = false,
  }) async {
    final options = GetOptions(
      source: fresh ? Source.server : Source.serverAndCache,
    );
    final results = await Future.wait([
      _db
          .collection('lost_found_items')
          .where('ownerUid', isEqualTo: uid)
          .get(options),
      _db
          .collection('collaborations')
          .where('info.ownerUid', isEqualTo: uid)
          .get(options),
    ]);
    final posts = <AdminStudentPost>[
      for (final doc in results[0].docs)
        AdminStudentPost(
          id: doc.id,
          title: (doc.data()['title'] ?? 'Untitled').toString(),
          status: (doc.data()['status'] ?? 'pending').toString(),
          kind: 'Lost & Found',
          createdAt: _date(doc.data()['createdAt']),
        ),
      for (final doc in results[1].docs)
        AdminStudentPost(
          id: doc.id,
          title: ((doc.data()['info'] as Map?)?['title'] ?? 'Untitled')
              .toString(),
          status: ((doc.data()['info'] as Map?)?['status'] ?? 'pending')
              .toString(),
          kind: 'Ventures',
          createdAt: _date((doc.data()['info'] as Map?)?['createdAt']),
        ),
    ];
    posts.sort((a, b) {
      final at = a.createdAt, bt = b.createdAt;
      if (at == null || bt == null) return 0;
      return bt.compareTo(at);
    });
    return posts;
  }

  /// Blocks (or unblocks) a student from posting and reporting. They can
  /// still sign in and browse.
  Future<void> setBlocked(String uid, bool blocked) {
    return _db.collection('users').doc(uid).update({
      'blocked': blocked,
      'blockedAt': blocked ? FieldValue.serverTimestamp() : null,
    });
  }

  /// Deletes the student's account and data, the same way the student's own
  /// "Delete account" does (the onAccountDeletionRequested function).
  Future<void> deleteAccount(String uid) {
    return _db.collection('account_deletion_requests').doc(uid).set({
      'requestedAt': FieldValue.serverTimestamp(),
      'requestedBy': FirebaseAuth.instance.currentUser?.uid,
    });
  }
}
