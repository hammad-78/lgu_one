import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/portal/portal_shell.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:lgu_one/utils/storage_cleanup.dart';
import 'package:intl/intl.dart';
import '../Lost_Found/lost_found_item.dart';
import '../Lost_Found/lost_found_service.dart';
import '../utils/app_cached_image.dart';
import '../utils/web_layout.dart';
import 'ai_verdict_note.dart';

class AdminLostFound extends StatefulWidget {
  const AdminLostFound({super.key});

  @override
  State<AdminLostFound> createState() => _AdminLostFoundState();
}

class _AdminLostFoundState extends State<AdminLostFound> {
  final CollectionReference _lostFoundRef = FirebaseFirestore.instance
      .collection('lost_found_items');
  final _service = LostFoundService();

  /// Report counts per post, read straight from the reports collection.
  late Stream<Map<String, int>> _reportCounts = _countReports();

  Query<Map<String, dynamic>> get _reportsQuery =>
      FirebaseFirestore.instance.collection('lost_found_reports');

  Query get _listQuery => _lostFoundRef.orderBy('createdAt', descending: true);

  Stream<Map<String, int>> _countReports() =>
      _reportsQuery.snapshots().map((snap) {
        final counts = <String, int>{};
        for (final doc in snap.docs) {
          final itemId = (doc.data()['itemId'] ?? '').toString();
          if (itemId.isNotEmpty) counts[itemId] = (counts[itemId] ?? 0) + 1;
        }
        return counts;
      });

  String _statusFilter = 'Pending';

  final List<String> _statusOptions = [
    'Pending',
    'Reported',
    'Active',
    'Resolved',
    'Rejected',
    'All',
  ];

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: portalMenuButton(context),
        title: const Text("Admin: Lost & Found"),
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
                fetch: () => Future.wait([
                  fetchFresh(_listQuery),
                  fetchFresh(_reportsQuery),
                ]),
                // The rebuild also opens a new stream of posts.
                onRefreshed: () =>
                    setState(() => _reportCounts = _countReports()),
                child: StreamBuilder<Map<String, int>>(
                  stream: _reportCounts,
                  builder: (context, reportSnap) {
                    final reportCounts = reportSnap.data ?? const {};
                    return StreamBuilder<QuerySnapshot>(
                      stream: _listQuery.snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return RefreshableCenter(
                            child: Text("Error: ${snapshot.error}"),
                          );
                        }
                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            !snapshot.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }

                        final docs = snapshot.data?.docs ?? [];

                        final filtered = _statusFilter == 'All'
                            ? docs
                            : docs.where((d) {
                                final data = d.data() as Map<String, dynamic>;
                                if (_statusFilter == 'Reported') {
                                  return (reportCounts[d.id] ?? 0) > 0;
                                }
                                final status = (data['status'] ?? 'pending')
                                    .toString()
                                    .toLowerCase();
                                return status == _statusFilter.toLowerCase();
                              }).toList();

                        if (filtered.isEmpty) {
                          return RefreshableCenter(
                            child: Text(
                              "No $_statusFilter listings found",
                              style: TextStyle(
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.6,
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
                            return _buildListingCard(
                              context,
                              doc.id,
                              data,
                              reportCounts[doc.id] ?? 0,
                            );
                          },
                        );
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
    Map<String, dynamic> data,
    int reports,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final String title = data['title'] ?? 'Untitled';
    final String description = data['description'] ?? '';
    final String type = data['type'] ?? 'lost';
    final String status = data['status'] ?? 'pending';
    final String category = data['category'] ?? '';
    final String location = data['location'] ?? '';
    final String reportedDate = _reportedDate(data['createdAt']);
    final String ownerName = (data['ownerName'] ?? '').toString();
    final List<dynamic> imageUrls = data['imageUrls'] ?? [];
    final String imageUrl = imageUrls.isNotEmpty ? imageUrls.first : '';

    Color typeColor = type.toLowerCase() == 'found' ? Colors.blue : Colors.red;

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
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: imageUrl.isNotEmpty
                      ? AppCachedImage(
                          imageUrl: imageUrl,
                          width: 72,
                          height: 72,
                          fit: BoxFit.cover,
                          memCacheWidth: 200,
                          memCacheHeight: 200,
                          errorWidget: Container(
                            width: 72,
                            height: 72,
                            color: isDark
                                ? Colors.white10
                                : Colors.grey.shade200,
                            child: const Icon(
                              Icons.image_not_supported,
                              color: Colors.grey,
                            ),
                          ),
                        )
                      : Container(
                          width: 72,
                          height: 72,
                          color: isDark ? Colors.white10 : Colors.grey.shade200,
                          child: const Icon(Icons.image, color: Colors.grey),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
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
                                fontSize: 15,
                                color: theme.colorScheme.onSurface,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: typeColor,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              type.toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      if (description.isNotEmpty)
                        Text(
                          description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.8,
                            ),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          _tag(
                            context,
                            Icons.calendar_today_outlined,
                            'Reported: $reportedDate',
                          ),
                          if (category.isNotEmpty)
                            _tag(context, Icons.category_outlined, category),
                          if (location.isNotEmpty)
                            _tag(context, Icons.location_on_outlined, location),
                          if (ownerName.isNotEmpty)
                            _tag(context, Icons.person_outline, ownerName),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            AiVerdictNote(board: 'lost_found', itemId: docId),
            Divider(
              height: 20,
              color: theme.dividerColor.withValues(alpha: 0.5),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                if (reports > 0)
                  TextButton.icon(
                    onPressed: () => _showReports(docId, title),
                    icon: const Icon(Icons.flag, size: 18),
                    label: Text('Reports ($reports)'),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.red.shade600,
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => _showEditDialog(docId, data),
                  icon: const Icon(Icons.edit, size: 18),
                  label: const Text("Edit"),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.primary,
                  ),
                ),
                if (status == 'pending') ...[
                  ElevatedButton.icon(
                    onPressed: () async {
                      await _service.updateItemStatus(docId, 'active');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              "Listing approved and notification sent",
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text("Approve"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () async {
                      await _service.updateItemStatus(docId, 'rejected');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text("Listing rejected")),
                        );
                      }
                    },
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text("Reject"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
                if (status == 'rejected')
                  ElevatedButton.icon(
                    onPressed: () async {
                      await _service.updateItemStatus(docId, 'active');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              "Listing restored and notification sent",
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.restore, size: 18),
                    label: const Text("Restore"),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                    ),
                  ),
                IconButton(
                  onPressed: () => _confirmDelete(docId),
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Lists why students reported a post, with a way to clear the reports
  /// once the post has been checked.
  Future<void> _showReports(String docId, String title) async {
    final dismiss = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Reports: $title'),
        content: SizedBox(
          width: 400,
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _service.reportsFor(docId),
            builder: (context, snap) {
              if (snap.hasError) {
                return Text('Could not load reports: ${snap.error}');
              }
              if (!snap.hasData) {
                return const SizedBox(
                  height: 80,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final reports = snap.data!;
              if (reports.isEmpty) return const Text('No reports left.');
              return ListView.separated(
                shrinkWrap: true,
                itemCount: reports.length,
                separatorBuilder: (_, _) => const Divider(height: 16),
                itemBuilder: (context, i) {
                  final r = reports[i];
                  final details = (r['details'] ?? '').toString();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (r['reason'] ?? 'No reason').toString(),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(details),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        _reportedDate(r['createdAt']),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Dismiss reports'),
          ),
        ],
      ),
    );
    if (dismiss != true || !mounted) return;
    try {
      await _service.dismissReports(docId);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Reports dismissed.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not dismiss reports: $e')));
    }
  }

  Widget _tag(BuildContext context, IconData icon, String label) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 13,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
        ),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }

  void _showEditDialog(String docId, Map<String, dynamic> data) {
    final titleController = TextEditingController(text: data['title'] ?? '');
    final descController = TextEditingController(
      text: data['description'] ?? '',
    );
    final categoryController = TextEditingController(
      text: data['category'] ?? '',
    );
    final locationController = TextEditingController(
      text: data['location'] ?? '',
    );
    final whatsappController = TextEditingController(
      text: data['whatsappNumber'] ?? '',
    );
    String type = data['type'] ?? 'lost';
    String status = data['status'] ?? 'pending';

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text("Edit Listing (Admin)"),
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
                    DropdownButtonFormField<String>(
                      initialValue:
                          lostFoundCategories.contains(categoryController.text)
                          ? categoryController.text
                          : lostFoundCategories.first,
                      decoration: const InputDecoration(labelText: "Category"),
                      items: lostFoundCategories
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (v) => categoryController.text =
                          v ?? categoryController.text,
                    ),
                    TextField(
                      controller: locationController,
                      decoration: const InputDecoration(labelText: "Location"),
                    ),
                    TextField(
                      controller: whatsappController,
                      decoration: const InputDecoration(
                        labelText: "WhatsApp Number",
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: type.toLowerCase(),
                      decoration: const InputDecoration(labelText: "Type"),
                      items: const [
                        DropdownMenuItem(value: 'lost', child: Text("Lost")),
                        DropdownMenuItem(value: 'found', child: Text("Found")),
                      ],
                      onChanged: (value) =>
                          setDialogState(() => type = value ?? type),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: status.toLowerCase(),
                      decoration: const InputDecoration(labelText: "Status"),
                      items: const [
                        DropdownMenuItem(
                          value: 'pending',
                          child: Text("Pending"),
                        ),
                        DropdownMenuItem(
                          value: 'active',
                          child: Text("Active"),
                        ),
                        DropdownMenuItem(
                          value: 'resolved',
                          child: Text("Resolved"),
                        ),
                        DropdownMenuItem(
                          value: 'rejected',
                          child: Text("Rejected"),
                        ),
                      ],
                      onChanged: (value) =>
                          setDialogState(() => status = value ?? status),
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
                    await _lostFoundRef.doc(docId).update({
                      'title': titleController.text.trim(),
                      'description': descController.text.trim(),
                      'category': categoryController.text.trim(),
                      'location': locationController.text.trim(),
                      'whatsappNumber': whatsappController.text.trim(),
                      'type': type,
                      'status': status,
                    });
                    if (context.mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Listing updated successfully"),
                        ),
                      );
                    }
                  },
                  child: const Text("Save Changes"),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _confirmDelete(String docId) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("Delete Listing"),
          content: const Text(
            "Are you sure you want to delete this listing from the database? This cannot be undone.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(context);
                await _deleteListing(docId);
              },
              child: const Text("Delete"),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteListing(String docId) async {
    try {
      final doc = await _lostFoundRef.doc(docId).get();
      final images = List<String>.from(
        (doc.data() as Map<String, dynamic>?)?['imageUrls'] as List? ??
            const [],
      );
      await _lostFoundRef.doc(docId).delete();
      // Its photos, and any reports about it.
      for (final url in images) {
        await deleteStorageFile(url);
      }
      try {
        await _service.dismissReports(docId);
      } catch (_) {}
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Listing permanently deleted")),
        );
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
