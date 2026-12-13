import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../widgets/r2_profile_avatar.dart';
import '../../providers/campus_provider.dart';
import '../../core/routes/app_routes.dart';

Future<void> _migrateLegacyCoordinatorProfiles(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Migrate Program Coordinator roles?'),
      content: const Text(
        'All user profiles with the legacy role “Department Admin” will be '
        'updated to “Program Coordinator”. Department assignments and all '
        'other profile data will remain unchanged.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Migrate roles'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) return;

  try {
    final oldProfiles = await FirebaseFirestore.instance
        .collection('users')
        .where('role', isEqualTo: 'Department Admin')
        .get(const GetOptions(source: Source.server));

    if (!context.mounted) return;

    if (oldProfiles.docs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('All accounts already use the new role.'),
        ),
      );
      return;
    }
    var migrated = 0;
    final docs = oldProfiles.docs;
    for (var start = 0; start < docs.length; start += 5) {
      // Small batches stay comfortably within Firestore Rules access-call limits.
      final batch = FirebaseFirestore.instance.batch();
      final end = (start + 5 < docs.length) ? start + 5 : docs.length;
      for (final doc in docs.sublist(start, end)) {
        batch.update(doc.reference, {'role': 'Program Coordinator'});
      }
      await batch.commit();
      migrated += end - start;
    }

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$migrated Program Coordinator account(s) migrated successfully.',
        ),
      ),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Role migration failed: $error')),
    );
  }
}

class SuperAdminDashboard extends StatelessWidget {
  const SuperAdminDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final theme = Theme.of(context);

    return SafeArea(
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('users').snapshots(),
        builder: (context, userSnapshot) {
          if (userSnapshot.hasError) {
            return _ErrorView(
              message: 'Could not load user statistics.',
              onRetry: () {
                FirebaseFirestore.instance.enableNetwork();
              },
            );
          }

          if (!userSnapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final users = userSnapshot.data!.docs;
          final totalUsers = users.length;

          int countRole(String role) {
            return users.where((doc) {
              return (doc.data()['role'] ?? '').toString() == role;
            }).length;
          }

          final students = countRole('Student');
          final teachers = countRole('Teacher');
          final crs = countRole('Class Representative (CR)') + countRole('CR');
          final programCoordinators =
              countRole('Program Coordinator') + countRole('Department Admin');
          final superAdmins = countRole('Super Admin');

          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('departments')
                .snapshots(),
            builder: (context, departmentSnapshot) {
              final departmentCount = departmentSnapshot.data?.docs.length ?? 0;

              void openUsers(String role) {
                Navigator.pushNamed(
                  context,
                  AppRoutes.manageUsers,
                  arguments: role,
                );
              }

              return RefreshIndicator(
                onRefresh: () async {
                  await FirebaseFirestore.instance
                      .collection('users')
                      .get(const GetOptions(source: Source.server));

                  await FirebaseFirestore.instance
                      .collection('departments')
                      .get(const GetOptions(source: Source.server));
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
                  children: [
                    _DashboardHeader(
                      name: user?.name ?? 'Super Admin',
                      email: user?.email ?? '',
                      photoPath: user?.photoUrl,
                    ),
                    const SizedBox(height: 24),

                    Text(
                      'System Overview',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Live overview of your Campus Connect platform',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // QUICK ACTIONS
                    DashboardQuickAction(
                      icon: Icons.add_circle_rounded,
                      title: 'Add Academic Course',
                      subtitle:
                          'Create courses for any department and semester',
                      color: const Color(0xFF0D9488),
                      onTap: () {
                        Navigator.pushNamed(context, AppRoutes.courses);
                      },
                    ),
                    const SizedBox(height: 10),
                    DashboardQuickAction(
                      icon: Icons.campaign_rounded,
                      title: 'Publish Notice',
                      subtitle: 'Share an announcement with the campus',
                      color: const Color(0xFF168B70),
                      onTap: () {
                        _showPublishNoticeDialog(
                          context,
                          user?.name ?? 'Super Admin',
                          user?.uid ?? '',
                        );
                      },
                    ),
                    if (countRole('Department Admin') > 0) ...[
                      const SizedBox(height: 10),
                      DashboardQuickAction(
                        icon: Icons.upgrade_rounded,
                        title: 'Migrate Program Coordinator Roles',
                        subtitle:
                            '${countRole('Department Admin')} legacy account(s) still use Department Admin',
                        color: const Color(0xFFB45309),
                        onTap: () => _migrateLegacyCoordinatorProfiles(context),
                      ),
                    ],

                    const SizedBox(height: 20),

                    // SYSTEM STATISTICS
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 650 ? 3 : 2;
                        const spacing = 12.0;
                        final cardWidth =
                            (constraints.maxWidth - spacing * (columns - 1)) /
                                columns;

                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            _StatCard(
                              width: cardWidth,
                              title: 'Total Users',
                              value: '$totalUsers',
                              icon: Icons.people_alt_rounded,
                              color: const Color(0xFF3157C8),
                              onTap: () => openUsers('All'),
                            ),
                            _StatCard(
                              width: cardWidth,
                              title: 'Students',
                              value: '$students',
                              icon: Icons.school_rounded,
                              color: const Color(0xFF168B70),
                              onTap: () => openUsers('Student'),
                            ),
                            _StatCard(
                              width: cardWidth,
                              title: 'Teachers',
                              value: '$teachers',
                              icon: Icons.cast_for_education_rounded,
                              color: const Color(0xFF8B5CF6),
                              onTap: () => openUsers('Teacher'),
                            ),
                            _StatCard(
                              width: cardWidth,
                              title: 'Class Representatives',
                              value: '$crs',
                              icon: Icons.groups_rounded,
                              color: const Color(0xFFE28A24),
                              onTap: () =>
                                  openUsers('Class Representative (CR)'),
                            ),
                            _StatCard(
                              width: cardWidth,
                              title: 'Program Coordinators',
                              value: '$programCoordinators',
                              icon: Icons.admin_panel_settings_rounded,
                              color: const Color(0xFFDC5267),
                              onTap: () => openUsers('Program Coordinator'),
                            ),
                            _StatCard(
                              width: cardWidth,
                              title: 'Super Admins',
                              value: '$superAdmins',
                              icon: Icons.shield_outlined,
                              color: const Color(0xFF475569),
                              onTap: () => openUsers('Super Admin'),
                            ),
                            _StatCard(
                              width: cardWidth,
                              title: 'Departments',
                              value: departmentSnapshot.hasError
                                  ? '-'
                                  : '$departmentCount',
                              icon: Icons.account_balance_rounded,
                              color: const Color(0xFF1689A8),
                              onTap: () {
                                Navigator.pushNamed(
                                  context,
                                  AppRoutes.departments,
                                );
                              },
                            ),
                          ],
                        );
                      },
                    ),

                    if (departmentSnapshot.hasError) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Department statistics could not be loaded.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],

                    const SizedBox(height: 28),

                    Text(
                      'Management Center',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Manage academic and institutional activities',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),

                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 650 ? 3 : 2;
                        return GridView.count(
                          crossAxisCount: columns,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 1.12,
                          children: [
                            ManagementTile(
                              icon: Icons.menu_book_rounded,
                              title: 'Academic Courses',
                              subtitle: 'Create and manage courses',
                              color: const Color(0xFF0D9488),
                              onTap: () => Navigator.pushNamed(
                                  context, AppRoutes.courses),
                            ),
                            ManagementTile(
                              icon: Icons.grade_rounded,
                              title: 'Grade Management',
                              subtitle: 'Review and publish results',
                              color: const Color(0xFF7C3AED),
                              onTap: () => Navigator.pushNamed(
                                  context, AppRoutes.gradeManagement),
                            ),
                            ManagementTile(
                              icon: Icons.manage_accounts_rounded,
                              title: 'Manage Users',
                              subtitle: 'Manage all campus accounts',
                              color: const Color(0xFF3157C8),
                              onTap: () => Navigator.pushNamed(
                                  context, AppRoutes.manageUsers),
                            ),
                            ManagementTile(
                              icon: Icons.account_balance_rounded,
                              title: 'Departments',
                              subtitle: 'Manage BUBT departments',
                              color: const Color(0xFF1689A8),
                              onTap: () => Navigator.pushNamed(
                                  context, AppRoutes.departments),
                            ),
                            ManagementTile(
                              icon: Icons.campaign_rounded,
                              title: 'Notices',
                              subtitle: 'Campus announcements',
                              color: const Color(0xFF168B70),
                              onTap: () => Navigator.pushNamed(
                                  context, AppRoutes.notices),
                            ),
                            ManagementTile(
                              icon: Icons.calendar_month_rounded,
                              title: 'Class Routine',
                              subtitle: 'View academic schedules',
                              color: const Color(0xFFE28A24),
                              onTap: () => Navigator.pushNamed(
                                  context, AppRoutes.routine),
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 22),

                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant
                              .withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.security_rounded,
                            color: theme.colorScheme.primary,
                            size: 28,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Super Admin Access',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'You have platform-level administrative access.',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// --------------------------------------------------
// QUICK ACTION
// --------------------------------------------------

@visibleForTesting
class DashboardQuickAction extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const DashboardQuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                height: 46,
                width: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: Colors.white, size: 25),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------
// DASHBOARD HEADER
// --------------------------------------------------

class _DashboardHeader extends StatelessWidget {
  final String name;
  final String email;
  final String? photoPath;

  const _DashboardHeader({
    required this.name,
    required this.email,
    required this.photoPath,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF172B65),
            Color(0xFF3157C8),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF172B65).withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            height: 58,
            width: 58,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
            ),
            child: R2ProfileAvatar(
              photoPath: photoPath,
              name: name,
              radius: 27,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Super Admin Dashboard',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Welcome, $name',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
                if (email.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white70,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------
// STAT CARD
// --------------------------------------------------

class _StatCard extends StatelessWidget {
  final double width;
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _StatCard({
    required this.width,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(17),
        child: Container(
          width: width,
          height: 160,
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.035),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 38,
                width: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: color, size: 21),
              ),
              const SizedBox(height: 13),
              Text(
                value,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------
// MANAGEMENT TILE
// --------------------------------------------------

@visibleForTesting
class ManagementTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const ManagementTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(19),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(19),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            border: Border.all(color: const Color(0xFFE5EAF2)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x080F172A),
                blurRadius: 13,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    height: 42,
                    width: 42,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(icon, color: color, size: 22),
                  ),
                  const Spacer(),
                  Icon(Icons.arrow_outward_rounded,
                      size: 16, color: Colors.blueGrey.shade300),
                ],
              ),
              const Spacer(),
              Text(title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: Color(0xFF14213D),
                  )),
              const SizedBox(height: 4),
              Text(subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    height: 1.3,
                    color: Color(0xFF718096),
                  )),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------
// ERROR VIEW
// --------------------------------------------------

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 42),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// SUPER ADMIN PUBLISH NOTICE DIALOG
// --------------------------------------------------

Future<void> _showPublishNoticeDialog(
  BuildContext pageContext,
  String author,
  String authorUid,
) async {
  final formKey = GlobalKey<FormState>();
  final titleController = TextEditingController();
  final contentController = TextEditingController();

  String category = 'Academic';
  String audience = 'everyone';
  bool isImportant = false;
  bool isSaving = false;

  try {
    await showDialog<void>(
      context: pageContext,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Publish Campus Notice'),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: titleController,
                        enabled: !isSaving,
                        decoration: const InputDecoration(
                          labelText: 'Notice Title',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter notice title';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: category,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'Academic',
                            child: Text('Academic'),
                          ),
                          DropdownMenuItem(
                            value: 'Administrative',
                            child: Text('Administrative'),
                          ),
                          DropdownMenuItem(
                            value: 'Events',
                            child: Text('Events'),
                          ),
                        ],
                        onChanged: isSaving
                            ? null
                            : (value) {
                                if (value != null) {
                                  setDialogState(() {
                                    category = value;
                                  });
                                }
                              },
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: audience,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Notice Audience',
                            border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(
                              value: 'everyone', child: Text('Everyone')),
                          DropdownMenuItem(
                              value: 'teachers_admins',
                              child: Text('Teachers & Admins Only')),
                        ],
                        onChanged: isSaving
                            ? null
                            : (value) {
                                if (value != null) {
                                  setDialogState(() => audience = value);
                                }
                              },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: contentController,
                        enabled: !isSaving,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Notice Details',
                          alignLabelWithHint: true,
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter notice details';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 10),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Important Notice'),
                        value: isImportant,
                        onChanged: isSaving
                            ? null
                            : (value) {
                                setDialogState(() {
                                  isImportant = value ?? false;
                                });
                              },
                      ),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Department: All',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                      isSaving ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;

                          setDialogState(() => isSaving = true);

                          try {
                            await pageContext.read<CampusProvider>().addNotice(
                                  title: titleController.text.trim(),
                                  department: 'All',
                                  category: category,
                                  content: contentController.text.trim(),
                                  isImportant: isImportant,
                                  author: author,
                                  creatorUid: authorUid,
                                  audience: audience,
                                  creatorRole: 'Super Admin',
                                );

                            if (!pageContext.mounted ||
                                !dialogContext.mounted) {
                              return;
                            }

                            Navigator.pop(dialogContext);

                            ScaffoldMessenger.of(pageContext).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Notice published successfully',
                                ),
                                backgroundColor: Colors.green,
                              ),
                            );
                          } catch (error) {
                            if (!dialogContext.mounted) return;

                            setDialogState(() => isSaving = false);

                            if (pageContext.mounted) {
                              ScaffoldMessenger.of(pageContext).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not publish notice: $error',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                  icon: isSaving
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.publish),
                  label: Text(isSaving ? 'Publishing...' : 'Publish'),
                ),
              ],
            );
          },
        );
      },
    );
  } finally {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    titleController.dispose();
    contentController.dispose();
  }
}
