import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/portal/portal_shell.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:intl/intl.dart';
import '../utils/web_layout.dart';
import 'ai_verdict_note.dart';

class AdminCollaboration extends StatefulWidget {
  const AdminCollaboration({super.key});

  @override
  State<AdminCollaboration> createState() => _AdminCollaborationState();
}

class _AdminCollaborationState extends State<AdminCollaboration> {
  final CollectionReference _collabRef = FirebaseFirestore.instance.collection(
    'collaborations',
  );

  Query get _listQuery =>
      _collabRef.orderBy('info.createdAt', descending: true);

  String _reportedDate(dynamic value) {
    final date = value is Timestamp
        ? value.toDate()
        : value is DateTime
        ? value
        : null;
    return date == null
        ? 'Date unavailable'
        : DateFormat('dd MMM yyyy, hh:mm a').format(date);
  }

  Future<void> _approveCollaboration(String docId) async {
    try {
      await _collabRef.doc(docId).update({'info.status': 'open'});

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Collaboration approved and notification sent"),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Approval failed: $e")));
      }
    }
  }

  Future<void> _rejectCollaboration(String docId) async {
    try {
      await _collabRef.doc(docId).update({'info.status': 'rejected'});
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Collaboration rejected")));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Rejection failed: $e")));
      }
    }
  }

  Future<void> _setDeactivated(String docId, bool deactivated) async {
    try {
      await _collabRef.doc(docId).update({
        'info.adminDeactivated': deactivated,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              deactivated
                  ? 'Deactivated. Hidden from the student board.'
                  : 'Reactivated. Back on the student board if approved.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Update failed: $e")));
      }
    }
  }

  void _confirmDeactivate(String docId) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Deactivate this post?'),
        content: const Text(
          'It is hidden from the student board. The owner keeps it and sees '
          'that an admin deactivated it. Any Venture Hub meeting stays as it '
          'is. You can reactivate it later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blueGrey,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(dialogContext);
              _setDeactivated(docId, true);
            },
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
  }

  String _statusFilter = 'Pending';
  final List<String> _statusOptions = [
    'Pending',
    'Open',
    'Closed',
    'Rejected',
    'Deactivated',
    'All',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: portalMenuButton(context),
        title: const Text("Collaboration Listings"),
      ),
      body: adminCentered(
        context,
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _statusOptions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final option = _statusOptions[index];
                    final isSelected = _statusFilter == option;
                    return ChoiceChip(
                      label: Text(option),
                      selected: isSelected,
                      selectedColor: theme.colorScheme.primary,
                      labelStyle: TextStyle(
                        color: isSelected
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) {
                        setState(() => _statusFilter = option);
                      },
                    );
                  },
                ),
              ),
            ),
            Expanded(
              child: PullToRefresh(
                fetch: () => fetchFresh(_listQuery),
                // Rebuilding opens a new stream.
                onRefreshed: () => setState(() {}),
                child: StreamBuilder<QuerySnapshot>(
                  stream: _listQuery.snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return RefreshableCenter(
                        child: Text("Error: ${snapshot.error}"),
                      );
                    }
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        !snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final docs = snapshot.data?.docs ?? [];

                    final filtered = _statusFilter == 'All'
                        ? docs
                        : docs.where((d) {
                            final data = d.data() as Map<String, dynamic>;
                            final info = data['info'] is Map<String, dynamic>
                                ? data['info'] as Map<String, dynamic>
                                : data;
                            final off = info['adminDeactivated'] == true;
                            if (_statusFilter == 'Deactivated') return off;
                            if (off) return false;
                            final status = (info['status'] ?? '')
                                .toString()
                                .toLowerCase();
                            return status == _statusFilter.toLowerCase();
                          }).toList();

                    if (filtered.isEmpty) {
                      return RefreshableCenter(
                        child: Text(
                          "No collaborations found",
                          style: TextStyle(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                      );
                    }

                    return ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(12),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final doc = filtered[index];
                        final data = doc.data() as Map<String, dynamic>;
                        final info = data['info'] is Map<String, dynamic>
                            ? data['info'] as Map<String, dynamic>
                            : data;
                        return _buildListingCard(context, doc.id, info);
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListingCard(
    BuildContext context,
    String docId,
    Map<String, dynamic> info,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final String title = info['title'] ?? 'Untitled';
    final String description = info['description'] ?? '';
    final String category = info['category'] ?? '';
    final String status = info['status'] ?? 'open';
    final int requiredMembers = info['requiredMembers'] is int
        ? info['requiredMembers']
        : int.tryParse(info['requiredMembers']?.toString() ?? '0') ?? 0;
    final int existingMembers = info['existingMembers'] is int
        ? info['existingMembers']
        : int.tryParse(info['existingMembers']?.toString() ?? '0') ?? 0;
    final List<dynamic> requiredPosts = info['requiredPosts'] is List
        ? info['requiredPosts'] as List<dynamic>
        : [];
    final String whatsappNumber = info['whatsappNumber'] ?? '';
    final String reportedDate = _reportedDate(info['createdAt']);
    final String ownerName = (info['ownerName'] ?? '').toString();
    final bool deactivated = info['adminDeactivated'] == true;

    Color statusColor;
    switch (status.toLowerCase()) {
      case 'open':
        statusColor = Colors.green;
        break;
      case 'pending':
        statusColor = Colors.orange;
        break;
      case 'rejected':
        statusColor = Colors.redAccent;
        break;
      case 'closed':
        statusColor = Colors.grey;
        break;
      default:
        statusColor = Colors.blue;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: theme.colorScheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (deactivated) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.blueGrey,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'DEACTIVATED',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (ownerName.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Posted by $ownerName',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 6),
            if (description.isNotEmpty)
              Text(
                description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                _tag(
                  context,
                  Icons.calendar_today_outlined,
                  "Reported: $reportedDate",
                ),
                if (category.isNotEmpty)
                  _tag(context, Icons.category_outlined, "Category: $category"),
                _tag(
                  context,
                  Icons.people_outline,
                  "Members: $existingMembers/$requiredMembers",
                ),
                if (whatsappNumber.isNotEmpty)
                  _tag(context, Icons.phone_outlined, whatsappNumber),
              ],
            ),
            if (requiredPosts.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: requiredPosts.map((post) {
                  return Chip(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    labelPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 0,
                    ),
                    label: Text(
                      post.toString(),
                      style: const TextStyle(fontSize: 11),
                    ),
                    backgroundColor: isDark
                        ? Colors.white.withValues(alpha: 0.1)
                        : Colors.grey.shade100,
                  );
                }).toList(),
              ),
            ],
            AiVerdictNote(board: 'ventures', itemId: docId),
            const SizedBox(height: 10),
            Wrap(
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => _showEditDialog(docId, info),
                  icon: const Icon(Icons.edit, size: 18),
                  label: const Text("Edit"),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.primary,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(50, 30),
                  ),
                ),
                const SizedBox(width: 8),
                if (deactivated) ...[
                  ElevatedButton.icon(
                    onPressed: () => _setDeactivated(docId, false),
                    icon: const Icon(Icons.visibility, size: 18),
                    label: const Text("Reactivate"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (!deactivated && status.toLowerCase() == 'pending') ...[
                  ElevatedButton.icon(
                    onPressed: () => _approveCollaboration(docId),
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text("Approve"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => _rejectCollaboration(docId),
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text("Reject"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (!deactivated && status.toLowerCase() == 'rejected') ...[
                  ElevatedButton.icon(
                    onPressed: () => _approveCollaboration(docId),
                    icon: const Icon(Icons.restore, size: 18),
                    label: const Text("Restore"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (!deactivated) ...[
                  TextButton.icon(
                    onPressed: () => _confirmDeactivate(docId),
                    icon: const Icon(Icons.visibility_off, size: 18),
                    label: const Text("Deactivate"),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.blueGrey,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(50, 30),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                TextButton.icon(
                  onPressed: () => _confirmDelete(docId),
                  icon: const Icon(Icons.delete, size: 18),
                  label: const Text("Delete"),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(50, 30),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tag(BuildContext context, IconData icon, String label) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 14,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }

  void _showEditDialog(String docId, Map<String, dynamic> info) {
    final titleController = TextEditingController(text: info['title'] ?? '');
    final descController = TextEditingController(
      text: info['description'] ?? '',
    );
    final categoryController = TextEditingController(
      text: info['category'] ?? '',
    );
    final reqMembersController = TextEditingController(
      text: (info['requiredMembers'] ?? 0).toString(),
    );
    final existMembersController = TextEditingController(
      text: (info['existingMembers'] ?? 0).toString(),
    );
    final whatsappController = TextEditingController(
      text: info['whatsappNumber'] ?? '',
    );
    final postsController = TextEditingController(
      text: (info['requiredPosts'] is List)
          ? (info['requiredPosts'] as List).join(', ')
          : '',
    );
    String status = info['status'] ?? 'open';

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text("Edit Collaboration"),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(labelText: "Title"),
                    ),
                    TextField(
                      controller: descController,
                      decoration: const InputDecoration(
                        labelText: "Description",
                      ),
                      maxLines: 3,
                    ),
                    TextField(
                      controller: categoryController,
                      decoration: const InputDecoration(labelText: "Category"),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: existMembersController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: "Existing Members",
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: reqMembersController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: "Required Members",
                            ),
                          ),
                        ),
                      ],
                    ),
                    TextField(
                      controller: postsController,
                      decoration: const InputDecoration(
                        labelText: "Required Roles/Posts (comma separated)",
                      ),
                    ),
                    TextField(
                      controller: whatsappController,
                      decoration: const InputDecoration(
                        labelText: "WhatsApp Number",
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue:
                          [
                            'pending',
                            'open',
                            'closed',
                            'rejected',
                          ].contains(status.toLowerCase())
                          ? status.toLowerCase()
                          : 'open',
                      decoration: const InputDecoration(labelText: "Status"),
                      items: const [
                        DropdownMenuItem(
                          value: 'pending',
                          child: Text("Pending"),
                        ),
                        DropdownMenuItem(value: 'open', child: Text("Open")),
                        DropdownMenuItem(
                          value: 'closed',
                          child: Text("Closed"),
                        ),
                        DropdownMenuItem(
                          value: 'rejected',
                          child: Text("Rejected"),
                        ),
                      ],
                      onChanged: (value) {
                        setDialogState(() => status = value ?? status);
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Cancel"),
                ),
                ElevatedButton(
                  onPressed: () async {
                    List<String> updatedPosts = postsController.text
                        .split(',')
                        .map((e) => e.trim())
                        .where((e) => e.isNotEmpty)
                        .toList();

                    await _updateCollaboration(docId, {
                      'info.title': titleController.text.trim(),
                      'info.description': descController.text.trim(),
                      'info.category': categoryController.text.trim(),
                      'info.requiredMembers':
                          int.tryParse(reqMembersController.text.trim()) ?? 0,
                      'info.existingMembers':
                          int.tryParse(existMembersController.text.trim()) ?? 0,
                      'info.requiredPosts': updatedPosts,
                      'info.whatsappNumber': whatsappController.text.trim(),
                      'info.status': status,
                    });
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text("Save"),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _updateCollaboration(
    String docId,
    Map<String, dynamic> updates,
  ) async {
    try {
      await _collabRef.doc(docId).update(updates);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Collaboration updated")));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Update failed: $e")));
      }
    }
  }

  void _confirmDelete(String docId) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("Delete Collaboration"),
          content: const Text(
            "Are you sure you want to delete this collaboration? This cannot "
            "be undone. Any Venture Hub meeting for the idea stays as it is. "
            "To only hide it from students, use Deactivate instead.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(context);
                await _deleteCollaboration(docId);
              },
              child: const Text("Delete"),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteCollaboration(String docId) async {
    try {
      await _collabRef.doc(docId).delete();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Collaboration deleted")));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Delete failed: $e")));
      }
    }
  }
}
