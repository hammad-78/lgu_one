import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/portal/portal_shell.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:lgu_one/utils/storage_cleanup.dart';
import 'package:intl/intl.dart';
import 'package:lgu_one/admin/add_edit_event_screen.dart';
import '../utils/app_cached_image.dart';
import '../utils/flushbar.dart';
import '../utils/expiry_tag.dart';
import '../utils/web_layout.dart';

class AdminEventsScreen extends StatefulWidget {
  const AdminEventsScreen({super.key});

  @override
  State<AdminEventsScreen> createState() => _AdminEventsScreenState();
}

class _AdminEventsScreenState extends State<AdminEventsScreen> {
  final CollectionReference _eventsRef = FirebaseFirestore.instance.collection(
    'events',
  );

  Query get _listQuery => _eventsRef.orderBy('eventDate', descending: false);

  String _categoryFilter = 'All'; // 'All', 'Within University', 'Within Lahore'
  String _statusFilter = 'All';
  String _dateFilter = 'Active';
  final List<String> _filterOptions = [
    'All',
    'Within University',
    'Within Lahore',
  ];
  final List<String> _statusOptions = [
    'All',
    'Pending',
    'Approved',
    'Rejected',
  ];

  Future<void> _setEventStatus(String docId, String status) async {
    try {
      await _eventsRef.doc(docId).update({'status': status});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Event ${status.toLowerCase()}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update event status: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: portalMenuButton(context),
        title: const Text("Manage Events"),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final message = await Navigator.push<String>(
            context,
            MaterialPageRoute(builder: (_) => const AddEditEventScreen()),
          );
          if (mounted && message != null) {
            await showFlushbar(context, message, color: Colors.green.shade900);
          }
        },
        icon: const Icon(Icons.add),
        label: const Text(
          "Add Event",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: adminCentered(
        context,
        Column(
          children: [
            // Filter Chips
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _filterOptions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final option = _filterOptions[index];
                    final isSelected = _categoryFilter == option;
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
                        setState(() => _categoryFilter = option);
                      },
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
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
                      onSelected: (_) => setState(() => _statusFilter = option),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: 2,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final option = index == 0 ? 'Active' : 'Expired';
                    final isSelected = _dateFilter == option;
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
                      onSelected: (_) => setState(() => _dateFilter = option),
                    );
                  },
                ),
              ),
            ),

            // Events Stream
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

                    final filtered = docs.where((d) {
                      final data = d.data() as Map<String, dynamic>;
                      final cat = (data['category'] ?? '').toString();
                      final status = (data['status'] ?? 'Approved').toString();
                      final expiryDate = data['expiryDate'] is Timestamp
                          ? (data['expiryDate'] as Timestamp).toDate()
                          : null;
                      final isExpired =
                          expiryDate != null &&
                          expiryDate.isBefore(DateTime.now());
                      if (_statusFilter != 'All' &&
                          status.toLowerCase() != _statusFilter.toLowerCase()) {
                        return false;
                      }
                      if (_dateFilter == 'Expired' ? !isExpired : isExpired) {
                        return false;
                      }
                      if (_categoryFilter == 'Within University') {
                        return cat == 'University';
                      }
                      if (_categoryFilter == 'Within Lahore') {
                        return cat == 'Lahore';
                      }
                      return true;
                    }).toList();

                    if (filtered.isEmpty) {
                      return RefreshableCenter(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.event_busy,
                              size: 48,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.38,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              "No events found",
                              style: TextStyle(
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.54,
                                ),
                                fontSize: 16,
                              ),
                            ),
                          ],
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
                        return _buildEventCard(context, doc.id, data);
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

  Widget _buildEventCard(
    BuildContext context,
    String docId,
    Map<String, dynamic> data,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final String title = data['title'] ?? 'Untitled Event';
    final String description = data['description'] ?? '';
    final String categoryRaw = data['category'] ?? 'University';
    final String categoryDisplay = categoryRaw == 'Lahore'
        ? 'Within Lahore'
        : 'Within University';
    final String location = data['location'] ?? '';
    final String phoneNumber = data['phoneNumber'] ?? '';
    final String status = (data['status'] ?? 'approved')
        .toString()
        .toLowerCase();
    final String? imageUrl = data['imageUrl'] as String?;
    DateTime? expiryDate;

    DateTime? eventDate;
    if (data['eventDate'] != null && data['eventDate'] is Timestamp) {
      eventDate = (data['eventDate'] as Timestamp).toDate();
    }
    if (data['expiryDate'] != null && data['expiryDate'] is Timestamp) {
      expiryDate = (data['expiryDate'] as Timestamp).toDate();
    }

    final bool isPast = eventDate != null && eventDate.isBefore(DateTime.now());

    final formattedDate = eventDate != null
        ? DateFormat('EEE, dd MMM yyyy - hh:mm a').format(eventDate)
        : 'No date set';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isPast
            ? (isDark
                  ? Colors.white.withValues(alpha: 0.02)
                  : Colors.grey.shade50)
            : theme.cardTheme.color,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isPast
              ? (isDark ? Colors.white10 : Colors.grey.shade300)
              : (isDark
                    ? theme.colorScheme.primary.withValues(alpha: 0.2)
                    : theme.colorScheme.primary.withValues(alpha: 0.2)),
        ),
        boxShadow: [
          if (!isDark)
            BoxShadow(
              color: Colors.black.withValues(alpha: isPast ? 0.04 : 0.08),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Thumbnail Image
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: imageUrl != null && imageUrl.isNotEmpty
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
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                        child: const Icon(
                          Icons.image_not_supported,
                          color: Colors.grey,
                        ),
                      ),
                    )
                  : Container(
                      width: 72,
                      height: 72,
                      color: isPast
                          ? (isDark ? Colors.white10 : Colors.grey.shade200)
                          : theme.colorScheme.primary.withValues(alpha: 0.1),
                      child: Icon(
                        Icons.event,
                        color: isPast ? Colors.grey : theme.colorScheme.primary,
                        size: 32,
                      ),
                    ),
            ),
            const SizedBox(width: 12),

            // Details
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
                            color: isPast
                                ? theme.colorScheme.onSurface.withValues(
                                    alpha: 0.54,
                                  )
                                : theme.colorScheme.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),

                      // Status Badge (Upcoming vs Past)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isPast
                              ? (isDark ? Colors.white24 : Colors.grey.shade400)
                              : theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          isPast ? 'PAST' : 'UPCOMING',
                          style: TextStyle(
                            color: isPast
                                ? theme.colorScheme.onSurface
                                : theme.colorScheme.onPrimary,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ExpiryTag(expiryDate: expiryDate),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: status == 'pending'
                              ? Colors.orange.withValues(alpha: 0.18)
                              : status == 'rejected'
                              ? Colors.red.withValues(alpha: 0.18)
                              : Colors.green.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          status.toUpperCase(),
                          style: TextStyle(
                            color: status == 'pending'
                                ? Colors.orange.shade800
                                : status == 'rejected'
                                ? Colors.red.shade700
                                : Colors.green.shade700,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),

                  // Category tag
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: categoryRaw == 'Lahore'
                          ? Colors.orange.withValues(alpha: 0.15)
                          : Colors.blue.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      categoryDisplay,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: categoryRaw == 'Lahore'
                            ? (isDark
                                  ? Colors.orangeAccent
                                  : Colors.orange.shade800)
                            : (isDark
                                  ? Colors.blueAccent
                                  : Colors.blue.shade800),
                      ),
                    ),
                  ),

                  const SizedBox(height: 6),

                  // Date & Time
                  Row(
                    children: [
                      Icon(
                        Icons.access_time,
                        size: 13,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.54,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          formattedDate,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),

                  if (location.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.location_on_outlined,
                          size: 13,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.54,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            location,
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.54,
                              ),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],

                  if (phoneNumber.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.phone_outlined,
                          size: 13,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.54,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          phoneNumber,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.54,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],

                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: isPast
                            ? theme.colorScheme.onSurface.withValues(
                                alpha: 0.38,
                              )
                            : theme.colorScheme.onSurface.withValues(
                                alpha: 0.54,
                              ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 8),

                  // Action Buttons
                  Row(
                    children: [
                      if (status == 'pending') ...[
                        TextButton.icon(
                          onPressed: () => _setEventStatus(docId, 'approved'),
                          icon: const Icon(Icons.check, size: 18),
                          label: const Text('Approve'),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.green.shade700,
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(70, 30),
                          ),
                        ),
                        const SizedBox(width: 12),
                        TextButton.icon(
                          onPressed: () => _setEventStatus(docId, 'rejected'),
                          icon: const Icon(Icons.close, size: 18),
                          label: const Text('Reject'),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(60, 30),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      TextButton.icon(
                        onPressed: () async {
                          final message = await Navigator.push<String>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AddEditEventScreen(
                                eventId: docId,
                                eventData: data,
                              ),
                            ),
                          );
                          if (mounted && message != null) {
                            await showFlushbar(
                              context,
                              message,
                              color: Colors.green.shade900,
                            );
                          }
                        },
                        icon: const Icon(Icons.edit, size: 18),
                        label: const Text("Edit"),
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.primary,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(50, 30),
                        ),
                      ),
                      const SizedBox(width: 12),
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
          ],
        ),
      ),
    );
  }

  void _confirmDelete(String docId) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("Delete Event"),
          content: const Text(
            "Are you sure you want to delete this event? This action cannot be undone.",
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
                await _deleteEvent(docId);
              },
              child: const Text("Delete"),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteEvent(String docId) async {
    try {
      final doc = await _eventsRef.doc(docId).get();
      final image = (doc.data() as Map<String, dynamic>?)?['imageUrl'];
      await _eventsRef.doc(docId).delete();
      await deleteStorageFile(image as String?);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Event deleted successfully")),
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
