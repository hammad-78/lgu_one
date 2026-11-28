import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/auth/student_auth_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:lgu_one/collaboration/collab_owner.dart';
import 'package:lgu_one/notification/notification_service.dart';
import 'package:lgu_one/utils/flushbar.dart';

import 'lost_found_item.dart';
import 'lost_found_service.dart';
import '../utils/pakistani_phone_formatter.dart';

class PostItemScreen extends StatefulWidget {
  const PostItemScreen({super.key});

  @override
  State<PostItemScreen> createState() => _PostItemScreenState();
}

class _PostItemScreenState extends State<PostItemScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = LostFoundService();
  final _picker = ImagePicker();
  final _notificationService = NotificationService();

  String _type = 'lost';
  String _category = lostFoundCategories.first;
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();
  final _whatsappController = TextEditingController();
  DateTime _date = DateTime.now();
  File? _image;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _prefillWhatsapp();
  }

  /// Fills the WhatsApp number from the student's profile. They can still
  /// change it; nothing is filled over what they already typed.
  Future<void> _prefillWhatsapp() async {
    final student = StudentAuthService.instance.currentStudent;
    if (student == null) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(student.uid)
          .get();
      final saved = (snap.data()?['phone'] ?? '').toString();
      if (!mounted || saved.isEmpty || _whatsappController.text.isNotEmpty) {
        return;
      }
      _whatsappController.text = displayPakistaniPhone(saved);
    } catch (_) {
      // No profile number: the student types it in.
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    _whatsappController.dispose();
    super.dispose();
  }

  InputDecoration _decoration(
    BuildContext context, {
    required String label,
    String? hint,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.secondary;
    final highlight = isDark ? accent : const Color(0xFF4CAF50);
    final cardColor = isDark ? const Color(0xFF0B3D2E) : Colors.white;
    final borderColor = isDark
        ? accent.withValues(alpha: 0.25)
        : const Color(0xFF4CAF50).withValues(alpha: 0.45);

    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: cardColor,
      labelStyle: TextStyle(color: isDark ? Colors.white70 : Colors.black87),
      hintStyle: TextStyle(
        color: isDark ? Colors.white38 : Colors.grey.shade600,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: highlight, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
      ),
    );
  }

  Future<void> _pickImage() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.secondary;
    final highlight = isDark ? accent : const Color(0xFF4CAF50);
    final sheetBg = isDark ? const Color(0xFF0B3D2E) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? highlight.withValues(alpha: 0.25)
                  : highlight.withValues(alpha: 0.4),
            ),
          ),
          child: Wrap(
            children: [
              ListTile(
                leading: Icon(Icons.photo_camera_outlined, color: highlight),
                title: Text('Take a photo', style: TextStyle(color: textColor)),
                onTap: () => Navigator.of(context).pop(ImageSource.camera),
              ),
              ListTile(
                leading: Icon(Icons.photo_library_outlined, color: highlight),
                title: Text(
                  'Choose from gallery',
                  style: TextStyle(color: textColor),
                ),
                onTap: () => Navigator.of(context).pop(ImageSource.gallery),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (source == null) return;

    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 50, // Reduced quality for faster loading
        maxWidth: 800, // Resize to reasonable width
      );
      if (picked != null) {
        setState(() => _image = File(picked.path));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open camera/gallery: $e')),
      );
    }
  }

  Future<void> _pickDate() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.secondary;
    final highlight = isDark ? accent : const Color(0xFF4CAF50);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 60)),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: highlight,
              onPrimary: isDark ? Colors.black : Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) setState(() => _date = picked);
  }

  String? _validateWhatsapp(String? value) => pakistaniMobileError(value);

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    // The screen is only reachable signed in, but the session can end.
    final student = await CollabOwner.requireActiveStudent(
      context,
      title: 'Sign in to post',
      message:
          'Posts are tied to your LGU Google account, so only you can edit '
          'or delete them.',
    );
    if (student == null || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      final token = await _notificationService.getDeviceToken();
      await _service.postItem(
        owner: student,
        type: _type,
        category: _category,
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim(),
        location: _locationController.text.trim(),
        date: _date,
        whatsappNumber: canonicalPakistaniPhone(
          _whatsappController.text.trim(),
        ),
        images: _image == null ? const [] : [_image!],
        authorToken: token,
      );
      if (!mounted) return;

      Navigator.of(
        context,
      ).pop('Posted! It will be visible once an admin approves it.');
    } catch (e) {
      if (!mounted) return;
      await showFlushbar(
        context,
        'Could not post item: $e',
        color: Colors.red.shade900,
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.secondary;
    final highlight = isDark ? accent : const Color(0xFF4CAF50);
    final cardColor = isDark ? const Color(0xFF0B3D2E) : Colors.white;
    final borderColor = isDark
        ? accent.withValues(alpha: 0.25)
        : const Color(0xFF4CAF50).withValues(alpha: 0.45);
    final textColor = isDark ? Colors.white : Colors.black87;

    return Scaffold(
      appBar: AppBar(title: const Text('Report an item')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              style: SegmentedButton.styleFrom(
                backgroundColor: cardColor,
                foregroundColor: isDark ? Colors.white70 : Colors.black87,
                selectedBackgroundColor: highlight,
                selectedForegroundColor: isDark ? Colors.black : Colors.white,
                side: BorderSide(color: borderColor),
              ),
              segments: const [
                ButtonSegment(value: 'lost', label: Text('Lost')),
                ButtonSegment(value: 'found', label: Text('Found')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _category,
              dropdownColor: cardColor,
              style: TextStyle(color: textColor),
              decoration: _decoration(context, label: 'Category'),
              items: lostFoundCategories
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _titleController,
              style: TextStyle(color: textColor),
              decoration: _decoration(
                context,
                label: 'Title',
                hint: 'e.g. Black wallet, e.g. Blue water bottle',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Title is required' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descriptionController,
              style: TextStyle(color: textColor),
              decoration: _decoration(context, label: 'Description'),
              maxLines: 3,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Description is required'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _locationController,
              style: TextStyle(color: textColor),
              decoration: _decoration(
                context,
                label: 'Location',
                hint: 'e.g. LGU Library, 2nd floor',
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Location is required'
                  : null,
            ),
            const SizedBox(height: 16),

            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _pickDate,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    Icon(Icons.calendar_today, size: 18, color: highlight),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Date: ${DateFormat.yMMMd().format(_date)}',
                        style: TextStyle(color: textColor),
                      ),
                    ),
                    Icon(
                      Icons.arrow_drop_down,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _whatsappController,
              style: TextStyle(color: textColor),
              decoration: _decoration(
                context,
                label: 'WhatsApp number',
                hint: '0300 123 4567',
              ),
              keyboardType: TextInputType.phone,
              inputFormatters: [PakistaniPhoneFormatter()],
              validator: _validateWhatsapp,
            ),
            const SizedBox(height: 16),

            Center(
              child: GestureDetector(
                onTap: _pickImage,
                child: Container(
                  width: double.infinity,
                  height: 200,
                  decoration: BoxDecoration(
                    color: highlight.withValues(alpha: isDark ? 0.1 : 0.08),
                    border: Border.all(color: borderColor),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: _image == null
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.add_a_photo_outlined,
                              color: highlight,
                              size: 40,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Add photo (optional)',
                              style: TextStyle(color: highlight),
                            ),
                          ],
                        )
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.file(_image!, fit: BoxFit.cover),
                            ),
                            Positioned(
                              top: 8,
                              right: 8,
                              child: GestureDetector(
                                onTap: () => setState(() => _image = null),
                                child: const CircleAvatar(
                                  radius: 14,
                                  backgroundColor: Colors.black54,
                                  child: Icon(
                                    Icons.close,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            ElevatedButton(
              onPressed: _isSubmitting ? null : _submit,
              child: _isSubmitting
                  ? SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: isDark ? Colors.black : Colors.white,
                      ),
                    )
                  : const Text('Post item'),
            ),
          ],
        ),
      ),
    );
  }
}
