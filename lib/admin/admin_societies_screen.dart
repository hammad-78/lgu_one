import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/portal/portal_shell.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:lgu_one/utils/storage_cleanup.dart';
import '../utils/web_layout.dart';
import 'add_edit_society_screen.dart';

class AdminSocietiesScreen extends StatefulWidget {
  const AdminSocietiesScreen({super.key});

  @override
  State<AdminSocietiesScreen> createState() => _AdminSocietiesScreenState();
}

class _AdminSocietiesScreenState extends State<AdminSocietiesScreen> {
  final Query<Map<String, dynamic>> _query = FirebaseFirestore.instance
      .collection('societies')
      .orderBy('name');
  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream = _query.snapshots();

  Future<void> _deleteSociety(BuildContext context, String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete society?'),
        content: const Text(
          'This society will be removed from the student app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final ref = FirebaseFirestore.instance.collection('societies').doc(id);
      final image = (await ref.get()).data()?['imageUrl'];
      await ref.delete();
      // Only removes images stored in this project; external links stay.
      await deleteStorageFile(image as String?);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete society: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: portalMenuButton(context),
        title: const Text('Manage Societies'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AddEditSocietyScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Add Society'),
      ),
      body: adminCentered(
        context,
        PullToRefresh(
          fetch: () => fetchFresh(_query),
          onRefreshed: () => setState(() => _stream = _query.snapshots()),
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _stream,
            builder: (context, snapshot) {
              if (snapshot.hasError)
                return RefreshableCenter(
                  child: Text('Error: ${snapshot.error}'),
                );
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = snapshot.data?.docs ?? [];
              if (docs.isEmpty)
                return const RefreshableCenter(
                  child: Text('No societies found'),
                );

              return ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final doc = docs[index];
                  final data = doc.data();
                  return Card(
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.groups)),
                      title: Text(
                        (data['name'] ?? 'Untitled Society').toString(),
                      ),
                      subtitle: Text(
                        (data['description'] ?? '').toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          if (value == 'edit') {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => AddEditSocietyScreen(
                                  societyId: doc.id,
                                  societyData: data,
                                ),
                              ),
                            );
                          } else {
                            _deleteSociety(context, doc.id);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
