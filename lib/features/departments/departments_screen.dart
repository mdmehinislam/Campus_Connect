import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';

class DepartmentsScreen extends StatelessWidget {
  const DepartmentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;

    if (user == null || user.role != UserRole.superAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Department Management')),
        body: const Center(
          child: Text('Only Super Admin can manage departments.'),
        ),
      );
    }

    return const _DepartmentsView();
  }
}

class _DepartmentsView extends StatelessWidget {
  const _DepartmentsView();

  CollectionReference<Map<String, dynamic>> get _departments =>
      FirebaseFirestore.instance.collection('departments');

  Future<void> _showDepartmentDialog(
    BuildContext context, {
    String? documentId,
    Map<String, dynamic>? existingData,
  }) async {
    final isEditing = documentId != null;
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController(
      text: existingData?['name']?.toString() ?? '',
    );
    final codeController = TextEditingController(
      text: documentId ?? '',
    );

    try {
      final result = await showDialog<Map<String, String>>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(isEditing ? 'Edit Department' : 'Add Department'),
            content: SizedBox(
              width: 420,
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Department Name',
                        hintText: 'Computer Science and Engineering',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Department name is required.';
                        }
                        if (value.trim().length > 120) {
                          return 'Name is too long.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: codeController,
                      enabled: !isEditing,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: 'Department Code',
                        hintText: 'CSE',
                        helperText: isEditing
                            ? 'Department code cannot be changed.'
                            : 'Example: CSE, CE, ME, TE, ELL',
                        border: const OutlineInputBorder(),
                      ),
                      validator: (value) {
                        final code = value?.trim().toUpperCase() ?? '';
                        if (code.isEmpty) {
                          return 'Department code is required.';
                        }
                        if (!RegExp(r'^[A-Z0-9_-]{2,12}$').hasMatch(code)) {
                          return 'Use 2–12 letters, numbers, _ or -.';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;

                  Navigator.pop(dialogContext, {
                    'name': nameController.text.trim(),
                    'code': codeController.text.trim().toUpperCase(),
                  });
                },
                child: Text(isEditing ? 'Save Changes' : 'Add Department'),
              ),
            ],
          );
        },
      );

      if (result == null) return;

      final code = result['code']!;
      final name = result['name']!;

      if (isEditing) {
        await _departments.doc(documentId).update({
          'name': name,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        final doc = _departments.doc(code);
        final existing = await doc.get();

        if (existing.exists) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Department code $code already exists.')),
          );
          return;
        }

        await doc.set({
          'name': name,
          'code': code,
          'institution': 'BUBT',
          'isActive': true,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEditing ? 'Department updated.' : 'Department added.',
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Operation failed: $error')),
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      nameController.dispose();
      codeController.dispose();
    }
  }

  Future<void> _toggleDepartment(
    BuildContext context,
    String code,
    bool isActive,
  ) async {
    try {
      await _departments.doc(code).update({
        'isActive': !isActive,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update department: $error')),
      );
    }
  }

  Future<void> _deleteDepartment(
    BuildContext context,
    String code,
    String name,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Department?'),
        content: Text(
          'Are you sure you want to delete $name ($code)? '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      // Never delete a department while users are assigned to it.
      final users = await FirebaseFirestore.instance
          .collection('users')
          .where('department', isEqualTo: code)
          .limit(1)
          .get();

      if (users.docs.isNotEmpty) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$name has assigned users. Reassign them before deleting.',
            ),
          ),
        );
        return;
      }

      await _departments.doc(code).delete();

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$name deleted.')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete department: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Department Management'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'departments_create_fab',
        onPressed: () => _showDepartmentDialog(context),
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('Add Department'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _departments.orderBy('name').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Could not load departments.\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final docs = snapshot.data?.docs ?? [];

          if (docs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.account_balance_outlined,
                      size: 64,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No departments added yet',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Add your first BUBT department to get started.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
            children: [
              Text(
                '${docs.length} Department${docs.length == 1 ? '' : 's'}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              ...docs.map((doc) {
                final data = doc.data();
                final code = doc.id;
                final name = (data['name'] ?? code).toString();
                final isActive = data['isActive'] == true;

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Text(
                        code.length > 3 ? code.substring(0, 3) : code,
                        style: TextStyle(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Row(
                        children: [
                          Text(code),
                          const SizedBox(width: 10),
                          Icon(
                            Icons.circle,
                            size: 9,
                            color: isActive ? Colors.green : Colors.grey,
                          ),
                          const SizedBox(width: 5),
                          Text(isActive ? 'Active' : 'Inactive'),
                        ],
                      ),
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'edit') {
                          _showDepartmentDialog(
                            context,
                            documentId: code,
                            existingData: data,
                          );
                        } else if (action == 'toggle') {
                          _toggleDepartment(context, code, isActive);
                        } else if (action == 'delete') {
                          _deleteDepartment(context, code, name);
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: ListTile(
                            dense: true,
                            leading: Icon(Icons.edit_outlined),
                            title: Text('Edit Name'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'toggle',
                          child: ListTile(
                            dense: true,
                            leading: Icon(
                              isActive
                                  ? Icons.pause_circle_outline
                                  : Icons.check_circle_outline,
                            ),
                            title: Text(
                              isActive ? 'Deactivate' : 'Activate',
                            ),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: ListTile(
                            dense: true,
                            leading: Icon(Icons.delete_outline),
                            title: Text('Delete'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}
