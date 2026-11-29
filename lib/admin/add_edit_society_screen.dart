import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/utils/storage_cleanup.dart';
import '../utils/web_layout.dart';

class AddEditSocietyScreen extends StatefulWidget {
  final String? societyId;
  final Map<String, dynamic>? societyData;

  const AddEditSocietyScreen({super.key, this.societyId, this.societyData});

  @override
  State<AddEditSocietyScreen> createState() => _AddEditSocietyScreenState();
}

class _AddEditSocietyScreenState extends State<AddEditSocietyScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _imageUrlController = TextEditingController();
  final _memberCountController = TextEditingController();
  final _presidentPhoneController = TextEditingController();
  final _emailController = TextEditingController();
  bool _isSaving = false;

  bool get _isEditing => widget.societyId != null;

  @override
  void initState() {
    super.initState();
    final data = widget.societyData;
    if (_isEditing && data != null) {
      _nameController.text = (data['name'] ?? '').toString();
      _descriptionController.text = (data['description'] ?? '').toString();
      _imageUrlController.text = (data['imageUrl'] ?? '').toString();
      _memberCountController.text = (data['memberCount'] ?? 0).toString();
      _presidentPhoneController.text = (data['presidentPhone'] ?? '')
          .toString();
      _emailController.text = (data['email'] ?? '').toString();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _imageUrlController.dispose();
    _memberCountController.dispose();
    _presidentPhoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _saveSociety() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      final data = {
        'name': _nameController.text.trim(),
        'description': _descriptionController.text.trim(),
        'imageUrl': _imageUrlController.text.trim(),
        'memberCount': int.parse(_memberCountController.text.trim()),
        'presidentPhone': _presidentPhoneController.text.trim(),
        'email': _emailController.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      final societies = FirebaseFirestore.instance.collection('societies');
      if (_isEditing) {
        await societies.doc(widget.societyId).update(data);
        await deleteReplacedStorageFile(
          widget.societyData?['imageUrl'] as String?,
          data['imageUrl'] as String?,
        );
      } else {
        data['createdAt'] = FieldValue.serverTimestamp();
        await societies.add(data);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isEditing ? 'Society updated' : 'Society added'),
        ),
      );
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save society: $error')));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Edit Society' : 'Add Society')),
      body: _isSaving
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: EdgeInsets.all(isWideWeb(context) ? 32 : 16),
              child: _wideCard(
                context,
                Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Society name',
                        ),
                        validator: _required,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _descriptionController,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                        ),
                        validator: _required,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _imageUrlController,
                        decoration: const InputDecoration(
                          labelText: 'Image URL (optional)',
                        ),
                        keyboardType: TextInputType.url,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _memberCountController,
                        decoration: const InputDecoration(
                          labelText: 'Member count',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (value) {
                          if (value == null ||
                              int.tryParse(value.trim()) == null) {
                            return 'Enter a whole number';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _presidentPhoneController,
                        decoration: const InputDecoration(
                          labelText: 'WhatsApp number (optional)',
                        ),
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _emailController,
                        decoration: const InputDecoration(
                          labelText: 'Email (optional)',
                        ),
                        keyboardType: TextInputType.emailAddress,
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          if (email.isNotEmpty && !email.contains('@')) {
                            return 'Enter a valid email address';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _saveSociety,
                          icon: const Icon(Icons.save),
                          label: Text(
                            _isEditing ? 'Save Changes' : 'Add Society',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  /// On wide windows the form sits in a centered card instead of spanning the
  /// whole window.
  Widget _wideCard(BuildContext context, Widget form) {
    if (!isWideWeb(context)) return form;
    return WebConstrained(
      maxWidth: 640,
      padding: EdgeInsets.zero,
      child: Card(
        child: Padding(padding: const EdgeInsets.all(28), child: form),
      ),
    );
  }
}
