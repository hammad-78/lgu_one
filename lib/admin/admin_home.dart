import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/esociety/esociety_portal_signin.dart';
import 'package:lgu_one/admin/admin_collaboration.dart';
import 'package:lgu_one/admin/admin_events_screen.dart';
import 'package:lgu_one/admin/admin_jobs_screen.dart';
import 'package:lgu_one/admin/admin_lost_found.dart';
import 'package:lgu_one/admin/admin_news_screen.dart';
import 'package:lgu_one/admin/admin_notification_screen.dart';
import 'package:lgu_one/admin/admin_societies_screen.dart';
import 'package:lgu_one/admin/admin_users_screen.dart';
import 'package:lgu_one/home_screen.dart';
import 'package:lgu_one/utils/web_layout.dart';

class AdminHome extends StatefulWidget {
  const AdminHome({super.key});

  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  String? _name;
  String? _role;
  bool _isLoading = true;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _fetchAdminData();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Leaves the dashboard without logging out: back to the previous screen,
  /// or to the home screen when the app opened straight onto the dashboard.
  void _goBack() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    }
  }

  Future<void> _fetchAdminData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection('admins')
          .doc(user.uid)
          .get();
      if (!mounted) return;

      if (doc.exists) {
        final data = doc.data();
        setState(() {
          _name = data?['name'];
          _role = data?['role'];
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      debugPrint("Admin Data Fetch Error: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildActionButton({
    required BuildContext context,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Stream<QuerySnapshot>? pendingStream,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: theme.cardTheme.color,
          borderRadius: BorderRadius.circular(14),
          border: isDark
              ? Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.2),
                )
              : null,
          boxShadow: [
            if (!isDark)
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
          ],
        ),
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: theme.colorScheme.primary.withValues(
                    alpha: 0.12,
                  ),
                  child: Icon(icon, color: theme.colorScheme.primary, size: 22),
                ),
                if (pendingStream != null)
                  Positioned(
                    right: -12,
                    top: -10,
                    child: StreamBuilder<QuerySnapshot>(
                      stream: pendingStream,
                      builder: (context, snapshot) {
                        final count = snapshot.data?.docs.length ?? 0;
                        if (count == 0) return const SizedBox.shrink();

                        return Container(
                          constraints: const BoxConstraints(minWidth: 20),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  theme.cardTheme.color ??
                                  theme.scaffoldBackgroundColor,
                              width: 2,
                            ),
                          ),
                          child: Text(
                            '$count',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _navigate(Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    String avatarChar = "A";
    if (_name != null && _name!.trim().isNotEmpty) {
      avatarChar = _name!.trim()[0].toUpperCase();
    }

    return PopScope(
      // Opened at launch there is nothing underneath, so back goes home.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            "Admin Dashboard",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          leading: BackButton(onPressed: _goBack),
          actions: [
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: () async {
                final navigator = Navigator.of(context);
                await FirebaseAuth.instance.signOut();
                if (!mounted) return;
                navigator.pushReplacement(
                  MaterialPageRoute(builder: (_) => const HomeScreen()),
                );
              },
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: _isLoading
            ? Center(
                child: CircularProgressIndicator(
                  color: theme.colorScheme.primary,
                ),
              )
            : _homeLayout(
                wide: isWideWeb(context),
                profile: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color,
                    borderRadius: BorderRadius.circular(16),
                    border: isDark
                        ? Border.all(
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.2,
                            ),
                          )
                        : null,
                    boxShadow: [
                      if (!isDark)
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                    ],
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: theme.colorScheme.primary,
                        child: Text(
                          avatarChar,
                          style: TextStyle(
                            color: theme.colorScheme.onPrimary,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _name ?? "Administrator",
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontSize: 20,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.1,
                                ),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _role ?? "Staff",
                                style: TextStyle(
                                  color: theme.colorScheme.primary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                console: [
                  Text(
                    "Management Console",
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 16),

                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isDesktop = constraints.maxWidth >= 700;
                      final grid = GridView.count(
                        crossAxisCount: isDesktop ? 3 : 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 16,
                        childAspectRatio: isDesktop ? 1.35 : 1.2,
                        children: [
                          _buildActionButton(
                            context: context,
                            icon: Icons.search,
                            label: "Lost & Found",
                            pendingStream: FirebaseFirestore.instance
                                .collection('lost_found_items')
                                .where('status', isEqualTo: 'pending')
                                .snapshots(),
                            onTap: () => _navigate(const AdminLostFound()),
                          ),
                          _buildActionButton(
                            context: context,
                            icon: Icons.groups_outlined,
                            label: "Collaborations",
                            pendingStream: FirebaseFirestore.instance
                                .collection('collaborations')
                                .where('info.status', isEqualTo: 'pending')
                                .snapshots(),
                            onTap: () => _navigate(const AdminCollaboration()),
                          ),
                          _buildActionButton(
                            context: context,
                            icon: Icons.rocket_launch_outlined,
                            label: "E-Society Portal",
                            pendingStream: FirebaseFirestore.instance
                                .collection('esociety_ideas')
                                .where('requestedAt', isNull: false)
                                .snapshots(),
                            onTap: () => _navigate(const EsocietyPortalEntry()),
                          ),
                          _buildActionButton(
                            context: context,
                            icon: Icons.event_note,
                            label: "Events",
                            onTap: () => _navigate(const AdminEventsScreen()),
                          ),
                          _buildActionButton(
                            context: context,
                            icon: Icons.work_outline,
                            label: "Jobs",
                            onTap: () => _navigate(const AdminJobsScreen()),
                          ),
                          _buildActionButton(
                            context: context,
                            icon: Icons.newspaper,
                            label: "News Feed",
                            onTap: () => _navigate(const AdminNewsScreen()),
                          ),
                          _buildActionButton(
                            context: context,
                            icon: Icons.groups_outlined,
                            label: "Societies",
                            onTap: () =>
                                _navigate(const AdminSocietiesScreen()),
                          ),
                          _buildActionButton(
                            context: context,
                            icon: Icons.people_outline,
                            label: "Users",
                            onTap: () => _navigate(const AdminUsersScreen()),
                          ),
                          _buildActionButton(
                            context: context,
                            icon: Icons.campaign_outlined,
                            label: "Send Notification",
                            onTap: () =>
                                _navigate(const AdminNotificationScreen()),
                          ),
                        ],
                      );

                      return isDesktop
                          ? Align(
                              alignment: Alignment.center,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 820,
                                ),
                                child: grid,
                              ),
                            )
                          : grid;
                    },
                  ),
                ],
              ),
      ),
    );
  }

  /// Narrow windows stack the profile above the tiles. Wide windows keep the
  /// profile in a left column and give the tiles the rest of the width.
  Widget _homeLayout({
    required bool wide,
    required Widget profile,
    required List<Widget> console,
  }) {
    if (!wide) {
      return Scrollbar(
        controller: _scrollController,
        child: ListView(
          controller: _scrollController,
          padding: const EdgeInsets.all(16),
          children: [profile, const SizedBox(height: 24), ...console],
        ),
      );
    }

    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: WebConstrained(
          maxWidth: 1100,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 300, child: profile),
              const SizedBox(width: 32),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: console,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
