import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:lgu_one/admin/admin_session.dart';
import 'package:lgu_one/esociety/esociety_models.dart';

/// What a signed-in account may do in the web portal.
sealed class PortalRole {
  const PortalRole();
}

/// An LGU Connect administrator (`admins/{uid}` with an admin flag).
class AdminRole extends PortalRole {
  final String name;
  final String title;
  final String email;
  final String uid;
  const AdminRole({
    required this.uid,
    required this.name,
    required this.title,
    required this.email,
  });

  /// Admins can open Venture Hub from the admin console.
  EsocietyMember get asVentureHubMember =>
      EsocietyMember(uid: uid, name: name, role: 'Admin', email: email);
}

/// A Venture Hub society account (`esociety_members/{uid}`, not inactive).
class SocietyRole extends PortalRole {
  final EsocietyMember member;
  const SocietyRole(this.member);
}

/// Signed in, but neither an admin nor a society account.
class NoPortalAccess extends PortalRole {
  const NoPortalAccess();
}

/// Decides which portal an account gets. The same checks back the
/// Firestore rules (isAdmin / isEsociety), so the UI never grants more than
/// the database allows.
class PortalRoleResolver {
  PortalRoleResolver._();

  static Future<PortalRole> resolve(User user) async {
    if (user.isAnonymous) return const NoPortalAccess();
    final db = FirebaseFirestore.instance;

    final admin = await db.collection('admins').doc(user.uid).get();
    if (admin.exists && AdminSession.isAdminData(admin.data())) {
      final d = admin.data()!;
      return AdminRole(
        uid: user.uid,
        name: _text(d['name']) ?? user.displayName ?? 'Administrator',
        title: _text(d['role']) ?? 'Staff',
        email: user.email ?? '',
      );
    }

    final member = await db.collection('esociety_members').doc(user.uid).get();
    if (member.exists && member.data()?['active'] != false) {
      final d = member.data()!;
      return SocietyRole(
        EsocietyMember(
          uid: user.uid,
          name: _text(d['name']) ?? user.displayName ?? 'Venture Hub',
          role: _text(d['role']) ?? 'Member',
          email: user.email ?? '',
        ),
      );
    }

    return const NoPortalAccess();
  }

  static String? _text(Object? value) {
    final s = value?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }
}
