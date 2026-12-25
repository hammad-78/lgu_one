import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:lgu_one/esociety/esociety_models.dart';

/// Firestore access for the Entrepreneurship Society.
///
/// - `esociety_ideas/{ideaId}`: an idea a student sent, with its meeting
///   time, the student's request for another time, and `deactivated`.
/// - `esociety_members/{uid}`: Venture Hub society accounts (managed in the
///   console; the portal's PortalRoleResolver reads them).
class EsocietyService {
  EsocietyService._();
  static final EsocietyService instance = EsocietyService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get ideas =>
      _db.collection('esociety_ideas');

  Query<Map<String, dynamic>> studentIdeasQuery(String uid) =>
      ideas.where('studentUid', isEqualTo: uid);

  /// The student's own ideas, newest first.
  Stream<List<Idea>> studentIdeas(String uid) => studentIdeasQuery(
    uid,
  ).snapshots().map((snap) => _newestFirst(snap.docs.map(Idea.fromDoc)));

  /// Every idea, newest first.
  Stream<List<Idea>> allIdeas() => ideas.snapshots().map(
    (snap) => _newestFirst(snap.docs.map(Idea.fromDoc)),
  );

  /// Student asks for another meeting time.
  Future<void> requestTime(Idea idea, DateTime at, String note) => ideas
      .doc(idea.id)
      .update({'requestedAt': Timestamp.fromDate(at), 'requestNote': note});

  /// Society sends a meeting time. Replaces any request from the student.
  Future<void> setMeeting(Idea idea, DateTime at, String place) =>
      ideas.doc(idea.id).update({
        'meetingAt': Timestamp.fromDate(at),
        'meetingPlace': place,
        'requestedAt': null,
        'requestNote': '',
        'deactivated': false,
      });

  /// Society accepts the time the student asked for.
  Future<void> approveRequest(Idea idea) =>
      setMeeting(idea, idea.requestedAt!, idea.meetingPlace);

  Future<void> setDeactivated(Idea idea, bool deactivated) =>
      ideas.doc(idea.id).update({'deactivated': deactivated});

  static List<Idea> _newestFirst(Iterable<Idea> list) {
    final epoch = DateTime.now();
    return list.toList()
      ..sort((a, b) => (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch));
  }
}
