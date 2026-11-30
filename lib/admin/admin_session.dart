/// Admin role checks shared by the portal and kept in step with the
/// Firestore rules' isAdmin().
class AdminSession {
  AdminSession._();

  /// Handles bool, string, and role-style admin flags.
  static bool isAdminData(Map<String, dynamic>? data) =>
      data?['isAdmin'] == true ||
      data?['isAdmin']?.toString().toLowerCase() == 'true' ||
      data?['role']?.toString().toLowerCase() == 'admin';
}
