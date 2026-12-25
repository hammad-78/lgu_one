import 'package:flutter/material.dart';
import 'package:lgu_one/portal/portal_shell.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:intl/intl.dart';

import '../utils/app_cached_image.dart';
import '../utils/web_layout.dart';
import 'admin_users_service.dart';

/// Admin list of student accounts: search, activity counts, and per-student
/// posts, block and delete.
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final _service = AdminUsersService();
  late Stream<List<AdminStudent>> _students = _service.students();
  String _query = '';
  String _filter = 'All';

  static const _filters = ['All', 'Reported', 'Blocked'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: portalMenuButton(context),
        title: const Text('Admin: Users'),
      ),
      body: adminCentered(
        context,
        PullToRefresh(
          fetch: () => fetchFresh(_service.studentsQuery),
          onRefreshed: () => setState(() => _students = _service.students()),
          child: StreamBuilder<List<AdminStudent>>(
            stream: _students,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return RefreshableCenter(
                  child: Text('Error: ${snapshot.error}'),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final all = snapshot.data!;
              final shown = all.where((s) {
                if (!s.matches(_query)) return false;
                return switch (_filter) {
                  'Reported' => s.reportsAgainst > 0,
                  'Blocked' => s.blocked,
                  _ => true,
                };
              }).toList();

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Search by name or email',
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _query = v.trim()),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        for (final f in _filters) ...[
                          ChoiceChip(
                            label: Text(f),
                            selected: _filter == f,
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                          const SizedBox(width: 8),
                        ],
                        const Spacer(),
                        Text(
                          '${all.length} students',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: shown.isEmpty
                        ? RefreshableCenter(
                            child: Text(
                              'No students found',
                              style: TextStyle(
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          )
                        : ListView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                            itemCount: shown.length,
                            itemBuilder: (context, i) => _StudentTile(
                              student: shown[i],
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      AdminUserDetailScreen(student: shown[i]),
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

String _when(DateTime? date) =>
    date == null ? 'unknown' : DateFormat('d MMM yyyy').format(date);

class _Avatar extends StatelessWidget {
  final AdminStudent student;
  final double radius;

  const _Avatar({required this.student, this.radius = 22});

  @override
  Widget build(BuildContext context) {
    final initial = student.name.isNotEmpty
        ? student.name[0].toUpperCase()
        : '?';
    final fallback = Text(
      initial,
      style: TextStyle(fontSize: radius * 0.8, fontWeight: FontWeight.bold),
    );
    final photo = student.photoUrl;
    return CircleAvatar(
      radius: radius,
      child: photo == null
          ? fallback
          : ClipOval(
              child: AppCachedImage(
                imageUrl: photo,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                memCacheWidth: (radius * 6).round(),
                memCacheHeight: (radius * 6).round(),
                errorWidget: Center(child: fallback),
              ),
            ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;

  const _Badge(this.label, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _StudentTile extends StatelessWidget {
  final AdminStudent student;
  final VoidCallback onTap;

  const _StudentTile({required this.student, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              _Avatar(student: student),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      student.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Joined ${_when(student.joinedAt)} · '
                      'Last seen ${_when(student.lastSignInAt)}',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _Badge(
                          'Lost & Found ${student.lostFoundPosts}',
                          theme.colorScheme.primary,
                        ),
                        _Badge(
                          'Ventures ${student.venturePosts}',
                          theme.colorScheme.primary,
                        ),
                        if (student.reportsAgainst > 0)
                          _Badge(
                            '${student.reportsAgainst} '
                            '${student.reportsAgainst == 1 ? 'report' : 'reports'}',
                            Colors.red.shade600,
                          ),
                        if (student.blocked)
                          _Badge('Blocked', Colors.red.shade800),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// One student: details, their posts, and block / delete.
class AdminUserDetailScreen extends StatefulWidget {
  final AdminStudent student;

  const AdminUserDetailScreen({super.key, required this.student});

  @override
  State<AdminUserDetailScreen> createState() => _AdminUserDetailScreenState();
}

class _AdminUserDetailScreenState extends State<AdminUserDetailScreen> {
  final _service = AdminUsersService();
  late Future<List<AdminStudentPost>> _posts = _service.postsOf(
    widget.student.uid,
  );
  late bool _blocked = widget.student.blocked;
  bool _busy = false;

  Future<void> _toggleBlock() async {
    final block = !_blocked;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(block ? 'Block this student?' : 'Unblock this student?'),
        content: Text(
          block
              ? '${widget.student.name} will still be able to sign in and '
                    'browse, but not post in Lost & Found or Ventures, send '
                    'Venture Hub ideas, or report posts. Their existing posts '
                    'stay up; remove them separately if needed.'
              : '${widget.student.name} will be able to post and report '
                    'again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(block ? 'Block' : 'Unblock'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.setBlocked(widget.student.uid, block);
      if (!mounted) return;
      setState(() => _blocked = block);
      _snack(block ? 'Student blocked.' : 'Student unblocked.');
    } catch (e) {
      _snack('Could not update: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: Colors.red.shade600),
        title: const Text('Delete this account?'),
        content: Text(
          'This permanently deletes ${widget.student.name}\'s account, '
          'profile, photo, Lost & Found posts, reports, Ventures posts and '
          'Venture Hub ideas. It can\'t be undone.\n\n'
          'Use this for deletion requests the student sent by email.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.deleteAccount(widget.student.uid);
      if (!mounted) return;
      _snack('Deleting the account. It disappears from the list shortly.');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('Could not delete: $e');
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = widget.student;
    var fresh = const <AdminStudentPost>[];
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return Scaffold(
      appBar: AppBar(title: const Text('Student')),
      body: adminCentered(
        context,
        PullToRefresh(
          fetch: () async => fresh = await _service.postsOf(s.uid, fresh: true),
          onRefreshed: () => setState(() => _posts = Future.value(fresh)),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  _Avatar(student: s, radius: 32),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.name, style: theme.textTheme.titleLarge),
                        SelectableText(s.email, style: TextStyle(color: muted)),
                        if (_blocked) ...[
                          const SizedBox(height: 6),
                          _Badge('Blocked', Colors.red.shade800),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      _row('Joined', _when(s.joinedAt)),
                      _row('Last sign-in', _when(s.lastSignInAt)),
                      _row('Lost & Found posts', '${s.lostFoundPosts}'),
                      _row('Ventures posts', '${s.venturePosts}'),
                      _row(
                        'Reports against their posts',
                        '${s.reportsAgainst}',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Posts', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              FutureBuilder<List<AdminStudentPost>>(
                future: _posts,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Text('Could not load posts: ${snap.error}');
                  }
                  if (!snap.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final posts = snap.data!;
                  if (posts.isEmpty) {
                    return Text('No posts.', style: TextStyle(color: muted));
                  }
                  return Card(
                    child: Column(
                      children: [
                        for (final p in posts)
                          ListTile(
                            dense: true,
                            leading: Icon(
                              p.kind == 'Lost & Found'
                                  ? Icons.search
                                  : Icons.lightbulb_outline,
                            ),
                            title: Text(
                              p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${p.kind} · ${p.status} · ${_when(p.createdAt)}',
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Approve, reject or remove individual posts from the Lost & '
                'Found and Collaborations screens.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _busy ? null : _toggleBlock,
                icon: Icon(_blocked ? Icons.lock_open : Icons.block),
                label: Text(_blocked ? 'Unblock student' : 'Block student'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy ? null : _deleteAccount,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade600,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.delete_forever_outlined),
                label: const Text('Delete account'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
