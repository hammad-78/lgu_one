import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/admin/admin_collaboration.dart';
import 'package:lgu_one/admin/admin_events_screen.dart';
import 'package:lgu_one/admin/admin_jobs_screen.dart';
import 'package:lgu_one/admin/admin_lost_found.dart';
import 'package:lgu_one/admin/admin_news_screen.dart';
import 'package:lgu_one/admin/admin_notification_screen.dart';
import 'package:lgu_one/admin/admin_societies_screen.dart';
import 'package:lgu_one/admin/admin_users_screen.dart';
import 'package:lgu_one/esociety/esociety_portal_screen.dart';
import 'package:lgu_one/portal/portal_role.dart';
import 'package:lgu_one/portal/portal_shell.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:lgu_one/utils/web_layout.dart';

/// Items waiting for an admin, as a live count.
Stream<int> _count(Query<Map<String, dynamic>> query) =>
    query.snapshots().map((snap) => snap.docs.length);

Query<Map<String, dynamic>> get _pendingLostFoundQuery => FirebaseFirestore
    .instance
    .collection('lost_found_items')
    .where('status', isEqualTo: 'pending');

Query<Map<String, dynamic>> get _pendingCollaborationsQuery => FirebaseFirestore
    .instance
    .collection('collaborations')
    .where('info.status', isEqualTo: 'pending');

Query<Map<String, dynamic>> get _ventureTimeRequestsQuery => FirebaseFirestore
    .instance
    .collection('esociety_ideas')
    .where('requestedAt', isNull: false);

Stream<int> _pendingLostFound() => _count(_pendingLostFoundQuery);

Stream<int> _pendingCollaborations() => _count(_pendingCollaborationsQuery);

Stream<int> _ventureTimeRequests() => _count(_ventureTimeRequestsQuery);

/// Destination indexes in [AdminHome], used by the overview tiles.
abstract final class _Section {
  static const lostFound = 1;
  static const collaborations = 2;
  static const ventureHub = 3;
  static const events = 4;
  static const jobs = 5;
  static const news = 6;
  static const societies = 7;
  static const users = 8;
  static const notify = 9;
}

/// Which section a tapped push alert opens (see functions/index.js).
int? _sectionForAlert(String type) => switch (type) {
  'admin_lost_found_pending' || 'admin_lost_found_report' => _Section.lostFound,
  'admin_collaboration_pending' => _Section.collaborations,
  'esociety_portal' => _Section.ventureHub,
  'admin_event_pending' => _Section.events,
  'admin_account_deletion_failed' => _Section.users,
  _ => null,
};

/// The admin portal: every management screen in one sidebar (a drawer on
/// phone widths), opening on an overview.
class AdminHome extends StatelessWidget {
  final AdminRole admin;
  final Future<void> Function() onSignOut;

  const AdminHome({super.key, required this.admin, required this.onSignOut});

  @override
  Widget build(BuildContext context) {
    return PortalShell(
      title: 'Admin console',
      userName: admin.name,
      userEmail: admin.email,
      onSignOut: onSignOut,
      sectionForAlert: _sectionForAlert,
      destinations: [
        PortalDestination(
          icon: Icons.dashboard_outlined,
          label: 'Overview',
          builder: (_) => _AdminOverview(admin: admin),
        ),
        PortalDestination(
          icon: Icons.search,
          label: 'Lost & Found',
          badge: _pendingLostFound,
          builder: (_) => const AdminLostFound(),
        ),
        PortalDestination(
          icon: Icons.groups_outlined,
          label: 'Collaborations',
          badge: _pendingCollaborations,
          builder: (_) => const AdminCollaboration(),
        ),
        PortalDestination(
          icon: Icons.rocket_launch_outlined,
          label: 'Venture Hub',
          badge: _ventureTimeRequests,
          builder: (_) =>
              EsocietyPortalScreen(member: admin.asVentureHubMember),
        ),
        PortalDestination(
          icon: Icons.event_note,
          label: 'Events',
          builder: (_) => const AdminEventsScreen(),
        ),
        PortalDestination(
          icon: Icons.work_outline,
          label: 'Jobs',
          builder: (_) => const AdminJobsScreen(),
        ),
        PortalDestination(
          icon: Icons.newspaper,
          label: 'News Feed',
          builder: (_) => const AdminNewsScreen(),
        ),
        PortalDestination(
          icon: Icons.diversity_3_outlined,
          label: 'Societies',
          builder: (_) => const AdminSocietiesScreen(),
        ),
        PortalDestination(
          icon: Icons.people_outline,
          label: 'Users',
          builder: (_) => const AdminUsersScreen(),
        ),
        PortalDestination(
          icon: Icons.campaign_outlined,
          label: 'Send Notification',
          builder: (_) => const AdminNotificationScreen(),
        ),
      ],
    );
  }
}

class _AdminOverview extends StatefulWidget {
  final AdminRole admin;
  const _AdminOverview({required this.admin});

  @override
  State<_AdminOverview> createState() => _AdminOverviewState();
}

class _AdminOverviewState extends State<_AdminOverview> {
  final ScrollController _scrollController = ScrollController();
  int _refreshCount = 0;

  /// Swipe down to reload the counts on the tiles.
  Widget _pullToRefresh({required Widget child}) => PullToRefresh(
    fetch: () => Future.wait([
      fetchFresh(_pendingLostFoundQuery),
      fetchFresh(_pendingCollaborationsQuery),
      fetchFresh(_ventureTimeRequestsQuery),
    ]),
    onRefreshed: () => setState(() => _refreshCount++),
    child: child,
  );

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Widget _tile({
    required IconData icon,
    required String label,
    required int section,
    Stream<int> Function()? pending,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return InkWell(
      onTap: () => PortalScope.maybeOf(context)?.select(section),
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
                if (pending != null)
                  Positioned(
                    right: -12,
                    top: -10,
                    child: _PendingDot(
                      stream: pending,
                      refreshCount: _refreshCount,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final name = widget.admin.name.trim();
    final avatarChar = name.isEmpty ? 'A' : name[0].toUpperCase();

    return Scaffold(
      appBar: AppBar(
        leading: portalMenuButton(context),
        title: const Text(
          'Admin Dashboard',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: _homeLayout(
        wide: isWideWeb(context),
        profile: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.cardTheme.color,
            borderRadius: BorderRadius.circular(16),
            border: isDark
                ? Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.2),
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
                      widget.admin.name,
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
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        widget.admin.title,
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
            'Management Console',
            style: theme.textTheme.headlineMedium?.copyWith(fontSize: 18),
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
                  _tile(
                    icon: Icons.search,
                    label: 'Lost & Found',
                    section: _Section.lostFound,
                    pending: _pendingLostFound,
                  ),
                  _tile(
                    icon: Icons.groups_outlined,
                    label: 'Collaborations',
                    section: _Section.collaborations,
                    pending: _pendingCollaborations,
                  ),
                  _tile(
                    icon: Icons.rocket_launch_outlined,
                    label: 'Venture Hub',
                    section: _Section.ventureHub,
                    pending: _ventureTimeRequests,
                  ),
                  _tile(
                    icon: Icons.event_note,
                    label: 'Events',
                    section: _Section.events,
                  ),
                  _tile(
                    icon: Icons.work_outline,
                    label: 'Jobs',
                    section: _Section.jobs,
                  ),
                  _tile(
                    icon: Icons.newspaper,
                    label: 'News Feed',
                    section: _Section.news,
                  ),
                  _tile(
                    icon: Icons.diversity_3_outlined,
                    label: 'Societies',
                    section: _Section.societies,
                  ),
                  _tile(
                    icon: Icons.people_outline,
                    label: 'Users',
                    section: _Section.users,
                  ),
                  _tile(
                    icon: Icons.campaign_outlined,
                    label: 'Send Notification',
                    section: _Section.notify,
                  ),
                ],
              );

              return isDesktop
                  ? Align(
                      alignment: Alignment.center,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: grid,
                      ),
                    )
                  : grid;
            },
          ),
        ],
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
        child: _pullToRefresh(
          child: ListView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [profile, const SizedBox(height: 24), ...console],
          ),
        ),
      );
    }

    return Scrollbar(
      controller: _scrollController,
      child: _pullToRefresh(
        child: SingleChildScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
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
      ),
    );
  }
}

/// Red count bubble on an overview tile.
class _PendingDot extends StatefulWidget {
  final Stream<int> Function() stream;

  /// Raise this to restart the live count after a pull-to-refresh.
  final int refreshCount;
  const _PendingDot({required this.stream, required this.refreshCount});

  @override
  State<_PendingDot> createState() => _PendingDotState();
}

class _PendingDotState extends State<_PendingDot> {
  late Stream<int> _stream = widget.stream();

  @override
  void didUpdateWidget(_PendingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount) {
      _stream = widget.stream();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<int>(
      stream: _stream,
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        if (count == 0) return const SizedBox.shrink();
        return Container(
          constraints: const BoxConstraints(minWidth: 20),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.red,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.cardTheme.color ?? theme.scaffoldBackgroundColor,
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
    );
  }
}
