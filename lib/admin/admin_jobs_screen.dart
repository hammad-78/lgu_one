import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/portal/portal_shell.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:lgu_one/utils/storage_cleanup.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lgu_one/jobs/model.dart';
import 'package:lgu_one/admin/share_import/ai_draft_banner.dart';
import 'package:lgu_one/admin/share_import/ai_fill_panel.dart';
import 'package:lgu_one/admin/share_import/post_draft.dart';
import 'package:lgu_one/admin/admin_news_screen.dart';
import '../utils/app_cached_image.dart';
import '../utils/expiry_tag.dart';
import '../utils/web_layout.dart';

class AdminJobsScreen extends StatefulWidget {
  /// Set when opened from a WhatsApp share: fills the form for review.
  final PostDraft? draft;

  const AdminJobsScreen({super.key, this.draft});

  @override
  State<AdminJobsScreen> createState() => _AdminJobsScreenState();
}

class _AdminJobsScreenState extends State<AdminJobsScreen> {
  final _formKey = GlobalKey<FormState>();
  final CollectionReference _jobsRef = FirebaseFirestore.instance.collection(
    'jobs',
  );

  Query get _listQuery => _jobsRef.orderBy('createdAt', descending: true);

  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _linkController = TextEditingController();
  final _imageUrlController = TextEditingController();
  DateTime? _selectedExpiryDate;

  File? _pickedImageFile;
  bool _isPublishing = false;
  String _listingFilter = 'Active';

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    if (draft != null) _applyDraft(draft);
  }

  void _applyDraft(PostDraft d) {
    _titleController.text = d.title;
    _descriptionController.text = d.description;
    _linkController.text = d.link;
    _selectedExpiryDate = d.expiryDate;
    _pickedImageFile = d.image;
  }

  /// Fills the form from the "Fill with AI" panel. Keeps the image the
  /// admin already picked; only fields AI found are overwritten.
  void _fillFromAi(PostDraft d) {
    setState(() {
      if (d.title.isNotEmpty) _titleController.text = d.title;
      if (d.description.isNotEmpty) {
        _descriptionController.text = d.description;
      }
      if (d.link.isNotEmpty) _linkController.text = d.link;
      if (d.expiryDate != null) _selectedExpiryDate = d.expiryDate;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Filled in by AI. Check it before publishing.'),
      ),
    );
  }

  void _switchSection() {
    final d = widget.draft!;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => AdminNewsScreen(
          draft: d.copyWith(
            kind: d.kind == PostKind.news ? PostKind.job : PostKind.news,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _linkController.dispose();
    _imageUrlController.dispose();
    super.dispose();
  }

  Future<void> _selectExpiryDate() async {
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedExpiryDate ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(2035),
    );
    if (pickedDate != null && mounted) {
      setState(() {
        _selectedExpiryDate = DateTime(
          pickedDate.year,
          pickedDate.month,
          pickedDate.day,
          23,
          59,
          59,
        );
      });
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source, imageQuality: 85);
      if (picked != null) {
        setState(() {
          _pickedImageFile = File(picked.path);
          _imageUrlController.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Failed to pick image: $e")));
      }
    }
  }

  Future<String?> _uploadImage(File imageFile) async {
    try {
      final fileName = 'job_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final storageRef = FirebaseStorage.instance
          .ref()
          .child('job_images')
          .child(fileName);

      final uploadTask = await storageRef.putFile(imageFile);
      return await uploadTask.ref.getDownloadURL();
    } catch (e) {
      debugPrint("Storage Upload Error: $e");
      return null;
    }
  }

  Future<void> _publishJob() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedExpiryDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please select an expiry date")),
      );
      return;
    }

    String imageUrl = _imageUrlController.text.trim();

    if (_pickedImageFile == null && imageUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Please select an image file or enter an image URL"),
        ),
      );
      return;
    }

    setState(() {
      _isPublishing = true;
    });

    try {
      if (_pickedImageFile != null) {
        final uploadedUrl = await _uploadImage(_pickedImageFile!);
        if (uploadedUrl == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  "Failed to upload job banner image. Please try again.",
                ),
                backgroundColor: Colors.red,
              ),
            );
          }
          setState(() => _isPublishing = false);
          return;
        }
        imageUrl = uploadedUrl;
      }

      await _jobsRef.add({
        'title': _titleController.text.trim(),
        'description': _descriptionController.text.trim(),
        'link': _linkController.text.trim(),
        'image': imageUrl,
        'expiryDate': Timestamp.fromDate(_selectedExpiryDate!),
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Job/Internship published successfully!"),
            backgroundColor: Colors.green,
          ),
        );

        _resetForm();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Failed to publish job: $e"),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isPublishing = false;
        });
      }
    }
  }

  void _resetForm() {
    _titleController.clear();
    _descriptionController.clear();
    _linkController.clear();
    _imageUrlController.clear();
    setState(() {
      _pickedImageFile = null;
      _selectedExpiryDate = null;
    });
    _formKey.currentState?.reset();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final formCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.draft != null)
                AiDraftBanner(
                  switchLabel: 'Move to News',
                  onSwitch: _switchSection,
                ),
              AiFillPanel(
                onFilled: _fillFromAi,
                currentImage: () => _pickedImageFile,
              ),
              Row(
                children: [
                  Icon(Icons.work_outline, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Publish Opportunity",
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontSize: 18,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              Divider(
                height: 24,
                color: theme.dividerColor.withValues(alpha: 0.5),
              ),

              // Title Field
              TextFormField(
                controller: _titleController,
                style: TextStyle(color: theme.colorScheme.onSurface),
                decoration: const InputDecoration(
                  labelText: "Job / Opportunity Title *",
                  prefixIcon: Icon(Icons.title),
                  border: OutlineInputBorder(),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return "Title is required";
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              InkWell(
                onTap: _selectExpiryDate,
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Expiry Date *',
                    prefixIcon: Icon(Icons.event_busy),
                    border: OutlineInputBorder(),
                  ),
                  child: Text(
                    _selectedExpiryDate == null
                        ? 'Select expiry date'
                        : MaterialLocalizations.of(
                            context,
                          ).formatMediumDate(_selectedExpiryDate!),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Description Field
              TextFormField(
                controller: _descriptionController,
                maxLines: 3,
                style: TextStyle(color: theme.colorScheme.onSurface),
                decoration: const InputDecoration(
                  labelText: "Job Description *",
                  prefixIcon: Icon(Icons.description),
                  border: OutlineInputBorder(),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return "Description is required";
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Apply Link Field
              TextFormField(
                controller: _linkController,
                style: TextStyle(color: theme.colorScheme.onSurface),
                decoration: const InputDecoration(
                  labelText: "Apply Link / URL *",
                  prefixIcon: Icon(Icons.link),
                  border: OutlineInputBorder(),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return "Apply link is required";
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Image Input Section
              Text(
                "Opportunity Banner Image *",
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),

              // Image Preview or Picker
              Container(
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 12,
                ),
                constraints: const BoxConstraints(minHeight: 120),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.5),
                  ),
                ),
                child: _pickedImageFile != null
                    ? Stack(
                        children: [
                          SizedBox(
                            height: 140,
                            width: double.infinity,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.file(
                                _pickedImageFile!,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: CircleAvatar(
                              backgroundColor: Colors.black54,
                              radius: 16,
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                icon: const Icon(
                                  Icons.close,
                                  size: 18,
                                  color: Colors.white,
                                ),
                                onPressed: () {
                                  setState(() => _pickedImageFile = null);
                                },
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              ElevatedButton.icon(
                                onPressed: () =>
                                    _pickImage(ImageSource.gallery),
                                icon: const Icon(Icons.photo_library, size: 18),
                                label: const Text("Gallery"),
                              ),
                              ElevatedButton.icon(
                                onPressed: () => _pickImage(ImageSource.camera),
                                icon: const Icon(Icons.camera_alt, size: 18),
                                label: const Text("Camera"),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            "OR enter Image URL below",
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 8),

              // Direct Image URL Field
              TextFormField(
                controller: _imageUrlController,
                style: TextStyle(color: theme.colorScheme.onSurface),
                onChanged: (val) {
                  if (val.isNotEmpty && _pickedImageFile != null) {
                    setState(() => _pickedImageFile = null);
                  }
                },
                decoration: const InputDecoration(
                  labelText: "Direct Image URL (Optional fallback)",
                  prefixIcon: Icon(Icons.image_search),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),

              // Submit Button
              ElevatedButton(
                onPressed: _isPublishing ? null : _publishJob,
                child: _isPublishing
                    ? SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: theme.colorScheme.onPrimary,
                        ),
                      )
                    : const Text(
                        "Publish Opportunity",
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );

    final listSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Published Opportunities",
          style: theme.textTheme.headlineMedium?.copyWith(fontSize: 18),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 8,
            children: ['Active', 'Expired'].map((filter) {
              return ChoiceChip(
                label: Text(filter),
                selected: _listingFilter == filter,
                onSelected: (_) => setState(() => _listingFilter = filter),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 10),

        // Real-time List of Firestore jobs docs
        StreamBuilder<QuerySnapshot>(
          stream: _listQuery.snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Text("Error loading jobs: ${snapshot.error}"),
              );
            }

            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(20.0),
                  child: CircularProgressIndicator(),
                ),
              );
            }

            final docs = snapshot.data?.docs ?? [];

            final filteredDocs = docs.where((doc) {
              final job = Job.fromDocument(doc);
              final isExpired =
                  job.expiryDate != null &&
                  job.expiryDate!.isBefore(DateTime.now());
              return _listingFilter == 'Expired' ? isExpired : !isExpired;
            }).toList();

            if (filteredDocs.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Text(
                    "No $_listingFilter jobs or internships yet",
                    style: TextStyle(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              );
            }

            return ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredDocs.length,
              itemBuilder: (context, index) {
                final doc = filteredDocs[index];
                final job = Job.fromDocument(doc);
                return _buildJobItemCard(context, job);
              },
            );
          },
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        leading: portalMenuButton(context),
        title: const Text("Jobs & Internships"),
      ),
      body: AdminSplitPage(
        form: formCard,
        list: listSection,
        fetch: () => fetchFresh(_listQuery),
        // Rebuilding opens a new stream.
        onRefreshed: () => setState(() {}),
      ),
    );
  }

  Widget _buildJobItemCard(BuildContext context, Job job) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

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
              blurRadius: 6,
              offset: const Offset(0, 3),
            ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image Thumbnail
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: job.image.isNotEmpty
                  ? AppCachedImage(
                      imageUrl: job.image,
                      width: 70,
                      height: 70,
                      fit: BoxFit.cover,
                      memCacheWidth: 200,
                      memCacheHeight: 200,
                      errorWidget: Container(
                        width: 70,
                        height: 70,
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                        child: const Icon(
                          Icons.broken_image,
                          color: Colors.grey,
                        ),
                      ),
                    )
                  : Container(
                      width: 70,
                      height: 70,
                      color: isDark ? Colors.white10 : Colors.grey.shade200,
                      child: const Icon(Icons.work, color: Colors.grey),
                    ),
            ),
            const SizedBox(width: 12),

            // Info Column
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    job.title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: theme.colorScheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    job.description,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  ExpiryTag(expiryDate: job.expiryDate),
                  const SizedBox(height: 4),
                  Text(
                    "Link: ${job.link}",
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),

                  // Actions: Edit / Delete
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: () => _showEditDialog(job),
                        icon: const Icon(Icons.edit, size: 16),
                        label: const Text("Edit"),
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.primary,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(50, 30),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _confirmDelete(job.id),
                        icon: const Icon(Icons.delete, size: 16),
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

  void _showEditDialog(Job job) {
    final titleEditController = TextEditingController(text: job.title);
    final descEditController = TextEditingController(text: job.description);
    final linkEditController = TextEditingController(text: job.link);
    final imageEditController = TextEditingController(text: job.image);
    DateTime? expiryDate = job.expiryDate;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text("Edit Opportunity"),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleEditController,
                    decoration: const InputDecoration(labelText: "Title"),
                  ),
                  TextField(
                    controller: descEditController,
                    decoration: const InputDecoration(labelText: "Description"),
                    maxLines: 3,
                  ),
                  TextField(
                    controller: linkEditController,
                    decoration: const InputDecoration(labelText: "Apply Link"),
                  ),
                  TextField(
                    controller: imageEditController,
                    decoration: const InputDecoration(labelText: "Image URL"),
                  ),
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: expiryDate ?? DateTime.now(),
                        firstDate: DateTime.now(),
                        lastDate: DateTime(2035),
                      );
                      if (picked != null) {
                        setDialogState(() {
                          expiryDate = DateTime(
                            picked.year,
                            picked.month,
                            picked.day,
                            23,
                            59,
                            59,
                          );
                        });
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Expiry Date',
                      ),
                      child: Text(
                        expiryDate == null
                            ? 'Select expiry date'
                            : MaterialLocalizations.of(
                                context,
                              ).formatMediumDate(expiryDate!),
                      ),
                    ),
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
                  if (job.id != null) {
                    final messenger = ScaffoldMessenger.of(context);
                    Navigator.pop(context);
                    final newImage = imageEditController.text.trim();
                    await _jobsRef.doc(job.id).update({
                      'title': titleEditController.text.trim(),
                      'description': descEditController.text.trim(),
                      'link': linkEditController.text.trim(),
                      'image': newImage,
                      if (expiryDate != null)
                        'expiryDate': Timestamp.fromDate(expiryDate!),
                    });
                    // The old image, if it was replaced or removed.
                    await deleteReplacedStorageFile(job.image, newImage);
                    messenger.showSnackBar(
                      const SnackBar(content: Text("Opportunity updated")),
                    );
                  }
                },
                child: const Text("Save"),
              ),
            ],
          ),
        );
      },
    );
  }

  void _confirmDelete(String? docId) {
    if (docId == null) return;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("Delete Opportunity"),
          content: const Text(
            "Are you sure you want to delete this opportunity? This cannot be undone.",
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
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(context);
                final doc = await _jobsRef.doc(docId).get();
                final image = (doc.data() as Map<String, dynamic>?)?['image'];
                await _jobsRef.doc(docId).delete();
                await deleteStorageFile(image as String?);
                messenger.showSnackBar(
                  const SnackBar(content: Text("Opportunity deleted")),
                );
              },
              child: const Text("Delete"),
            ),
          ],
        );
      },
    );
  }
}
