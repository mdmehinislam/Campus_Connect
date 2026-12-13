import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/role_badge_pill.dart';
import '../../widgets/r2_profile_avatar.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/department.dart';
import '../../core/utils/helpers.dart';
import '../../utils/app_colors.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminStat {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final Color bg;
  final String route;
  final String hint;
  final Object? routeArgs;
  const _AdminStat(this.label, this.value, this.icon, this.color, this.bg,
      this.route, this.hint,
      {this.routeArgs});
}

class _AdminDashboardState extends State<AdminDashboard> {
  @visibleForTesting
  Widget buildAdminStatsForTest(CampusProvider campus, UserModel user) {
    return _buildAdminStats(campus, user);
  }

  @visibleForTesting
  Widget buildOperationCardForTest({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return _buildOperationCard(
      icon: icon,
      title: title,
      subtitle: subtitle,
      color: color,
      onTap: onTap,
    );
  }

  // --------------------------------------------------
  // STUDENT TRANSFER
  // --------------------------------------------------

  String? _scheduledAcademicUserKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final user = context.read<AuthProvider>().currentUser;

    if (user == null) return;

    final userKey =
        '${user.uid}_${user.role.name}_${user.studentId}_${user.department}_${user.semester}';

    if (_scheduledAcademicUserKey == userKey) return;

    _scheduledAcademicUserKey = userKey;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final latestUser = context.read<AuthProvider>().currentUser;

      if (latestUser == null) return;

      final latestUserKey =
          '${latestUser.uid}_${latestUser.role.name}_${latestUser.studentId}_${latestUser.department}_${latestUser.semester}';

      if (latestUserKey != userKey) return;

      final campus = context.read<CampusProvider>();

      campus.watchStudentRoster(latestUser);
      campus.watchAcademicRecordsForUser(latestUser);
    });
  }

  void _openStudentTransferModal(AuthProvider auth) {
    final studentIdController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    String newDept = AppConstants.departments[1];
    String newSem = AppConstants.semesters[4];

    final modalFuture = showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.admin_panel_settings,
                            color: Color(0xFFDC2626),
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Student Academic Transfer',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Transfer a student to another department or semester.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: studentIdController,
                        decoration: const InputDecoration(
                          labelText: 'Target Student ID',
                          prefixIcon: Icon(Icons.badge_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Student ID is required';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: newDept,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'New Department',
                          prefixIcon: Icon(Icons.account_balance_outlined),
                          border: OutlineInputBorder(),
                        ),
                        items: AppConstants.departments.map((dept) {
                          return DropdownMenuItem(
                            value: dept,
                            child: Text(
                              dept,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setModalState(() => newDept = value);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: newSem,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'New Semester',
                          prefixIcon: Icon(Icons.calendar_today_outlined),
                          border: OutlineInputBorder(),
                        ),
                        items: AppConstants.semesters.map((semester) {
                          return DropdownMenuItem(
                            value: semester,
                            child: Text(semester),
                          );
                        }).toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setModalState(() => newSem = value);
                          }
                        },
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 50,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Execute Student Transfer'),
                          onPressed: () async {
                            if (!formKey.currentState!.validate()) return;

                            final studentId = studentIdController.text.trim();

                            final success =
                                await auth.updateStudentBySuperAdmin(
                              targetStudentId: studentId,
                              newDepartment: newDept,
                              newSemester: newSem,
                            );

                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);

                            if (!mounted) return;
                            AppHelpers.showSnackBar(
                              context,
                              success
                                  ? 'Student $studentId transferred to $newDept ($newSem).'
                                  : (auth.errorMessage ??
                                      'Student transfer failed.'),
                              isError: !success,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    modalFuture.whenComplete(studentIdController.dispose);
  }

  // --------------------------------------------------
  // NOTICE PUBLISHER
  // --------------------------------------------------

  void _openNoticePublisherModal(
    CampusProvider campus,
    UserModel user,
  ) {
    final titleController = TextEditingController();
    final contentController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    String category = 'Academic';
    String audience = 'everyone';
    bool isImportant = false;
    bool isSaving = false;

    final modalFuture = showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Publish Official Notice',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: titleController,
                        decoration: const InputDecoration(
                          labelText: 'Notice Title',
                          prefixIcon: Icon(Icons.title),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Notice title is required';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: category,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Notice Category',
                          prefixIcon: Icon(Icons.category_outlined),
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          'Academic',
                          'Administrative',
                          'Events',
                        ].map((item) {
                          return DropdownMenuItem(
                            value: item,
                            child: Text(item),
                          );
                        }).toList(),
                        onChanged: isSaving
                            ? null
                            : (value) {
                                if (value != null) {
                                  setModalState(() => category = value);
                                }
                              },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: audience,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Notice Audience',
                            prefixIcon: Icon(Icons.groups_outlined),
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
                                  setModalState(() => audience = value);
                                }
                              },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: contentController,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Notice Details',
                          hintText: 'Enter full official notice text...',
                          alignLabelWithHint: true,
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Notice details are required';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: CheckboxListTile(
                          value: isImportant,
                          activeColor: const Color(0xFFDC2626),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text(
                            'High-Priority Urgent Notice',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onChanged: isSaving
                              ? null
                              : (value) {
                                  setModalState(() {
                                    isImportant = value ?? false;
                                  });
                                },
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 50,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryBlue,
                            foregroundColor: Colors.white,
                          ),
                          icon: isSaving
                              ? const SizedBox(
                                  height: 17,
                                  width: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.campaign_outlined),
                          label: Text(
                            isSaving ? 'Publishing...' : 'Publish Notice',
                          ),
                          onPressed: isSaving
                              ? null
                              : () async {
                                  if (!formKey.currentState!.validate()) {
                                    return;
                                  }

                                  setModalState(() => isSaving = true);

                                  try {
                                    await campus.addNotice(
                                      title: titleController.text.trim(),
                                      department:
                                          user.role == UserRole.superAdmin
                                              ? 'All'
                                              : user.department,
                                      category: category,
                                      content: contentController.text.trim(),
                                      isImportant: isImportant,
                                      author: user.name,
                                      creatorUid: user.uid,
                                      audience: audience,
                                      creatorRole: user.role == UserRole.cr
                                          ? 'CR'
                                          : user.role == UserRole.teacher
                                              ? 'Teacher'
                                              : user.role == UserRole.superAdmin
                                                  ? 'Super Admin'
                                                  : 'Program Coordinator',
                                    );

                                    if (!ctx.mounted) return;
                                    Navigator.pop(ctx);

                                    if (!mounted) return;
                                    AppHelpers.showSnackBar(
                                      context,
                                      'Notice published successfully!',
                                    );
                                  } catch (error) {
                                    if (!ctx.mounted) return;
                                    setModalState(() => isSaving = false);

                                    AppHelpers.showSnackBar(
                                      ctx,
                                      'Notice publishing failed: $error',
                                      isError: true,
                                    );
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    modalFuture.whenComplete(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      titleController.dispose();
      contentController.dispose();
    });
  }

  // --------------------------------------------------
  // MAIN DASHBOARD
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final campus = context.watch<CampusProvider>();
    final user = auth.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final isSuperAdmin = user.role == UserRole.superAdmin;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF6F8FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Row(
          children: [
            R2ProfileAvatar(
              photoPath: user.photoUrl,
              name: user.name,
              radius: 19,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    user.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    isSuperAdmin
                        ? 'Central Super Administrator'
                        : 'Program Coordinator',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  Text(
                    user.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: RoleBadgePill(
              currentRole: user.role,
              onRoleSelected: (role) => auth.switchRole(role),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final latest = context.read<AuthProvider>().currentUser;
          if (latest == null) return;
          final campusProvider = context.read<CampusProvider>();
          campusProvider.watchStudentRoster(latest);
          campusProvider.watchAcademicRecordsForUser(latest);
          await Future<void>.delayed(const Duration(milliseconds: 300));
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeroCard(
                isSuperAdmin: isSuperAdmin,
                user: user,
                campus: campus,
              ),
              const SizedBox(height: 14),
              _buildAdminStats(campus, user),
              const SizedBox(height: 24),
              if (isSuperAdmin) ...[
                _buildTransferCard(auth),
                const SizedBox(height: 22),
              ],
              const Text(
                'Program Coordination Workspace',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Quick access to your academic management tools.',
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 620 ? 3 : 2;
                  return GridView.count(
                    crossAxisCount: columns,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.0,
                    children: [
                      _buildOperationCard(
                        icon: Icons.menu_book_rounded,
                        title: 'Academic Courses',
                        subtitle: 'Create and manage courses',
                        color: const Color(0xFF0D9488),
                        onTap: () => Navigator.pushNamed(context, '/courses'),
                      ),
                      _buildOperationCard(
                        icon: Icons.campaign_rounded,
                        title: 'Publish Notice',
                        subtitle: 'Share academic announcements',
                        color: const Color(0xFF2563EB),
                        onTap: () => _openNoticePublisherModal(campus, user),
                      ),
                      _buildOperationCard(
                        icon: Icons.calendar_month_rounded,
                        title: 'Class Routine',
                        subtitle: 'Build and view schedules',
                        color: const Color(0xFFE28A24),
                        onTap: () => Navigator.pushNamed(context, '/routine'),
                      ),
                      _buildOperationCard(
                        icon: Icons.manage_accounts_rounded,
                        title: 'Manage Users',
                        subtitle: 'Students, teachers and CRs',
                        color: const Color(0xFF3157C8),
                        onTap: () =>
                            Navigator.pushNamed(context, '/manage_users'),
                      ),
                      _buildOperationCard(
                        icon: Icons.account_balance_rounded,
                        title: 'Departments',
                        subtitle: 'Department information',
                        color: const Color(0xFF1689A8),
                        onTap: () =>
                            Navigator.pushNamed(context, '/departments'),
                      ),
                      _buildOperationCard(
                        icon: Icons.auto_graph_rounded,
                        title: 'Grade Management',
                        subtitle: 'Assessments and results',
                        color: const Color(0xFF0F766E),
                        onTap: () =>
                            Navigator.pushNamed(context, '/grade_management'),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              _buildAuditLogs(),
              const SizedBox(height: 20),
              _buildInformationCard(isSuperAdmin),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOperationCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE5EAF2)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x080F172A),
                blurRadius: 14,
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
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.11),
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF14213D),
                  )),
              const SizedBox(height: 4),
              Text(subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    height: 1.35,
                    color: Color(0xFF718096),
                  )),
            ],
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // STATISTICS
  // --------------------------------------------------

  String _weekdayName(int weekday) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[(weekday - 1).clamp(0, 6)];
  }

  Widget _buildAdminStats(CampusProvider campus, UserModel user) {
    final isSuperAdmin = user.role == UserRole.superAdmin;
    final dept = user.department.trim().toLowerCase();
    final visibleNoticeCount = campus.notices.where((notice) {
      final d = normalizeDepartment(notice.department);
      return d == 'all' ||
          (d.isNotEmpty && isSameDepartment(d, user.department));
    }).length;
    final routines = campus.getRoutinesForUser(user).length;
    final pending =
        campus.results.where((r) => r.grades.any((g) => !g.isFinalized)).length;
    final published =
        campus.results.where((r) => r.grades.any((g) => g.isFinalized)).length;
    final cards = <_AdminStat>[
      _AdminStat(
          'Students',
          '${campus.studentRoster.length}',
          Icons.people_alt_rounded,
          const Color(0xFF2563EB),
          const Color(0xFFEFF6FF),
          '/manage_users',
          isSuperAdmin ? 'All users scope' : 'Department scope'),
      _AdminStat(
          'Courses',
          '${(user.role == UserRole.superAdmin ? campus.courses.length : campus.courses.where((c) => c.department.trim().toLowerCase() == dept).length)}',
          Icons.menu_book_rounded,
          const Color(0xFF0F766E),
          const Color(0xFFECFDF5),
          '/courses',
          user.role == UserRole.superAdmin
              ? 'All courses'
              : 'Department courses'),
      _AdminStat(
          'Routines',
          '$routines',
          Icons.calendar_month_rounded,
          const Color(0xFFD97706),
          const Color(0xFFFFFBEB),
          '/routine',
          'Visible schedules'),
      _AdminStat(
          'Notices',
          '$visibleNoticeCount',
          Icons.campaign_rounded,
          const Color(0xFF7C3AED),
          const Color(0xFFF5F3FF),
          '/notices',
          'Visible to you'),
      _AdminStat(
          'Pending Results',
          '$pending',
          Icons.pending_actions_rounded,
          const Color(0xFFDC2626),
          const Color(0xFFFEF2F2),
          '/grade_management',
          'Need action',
          routeArgs: 'pending'),
      _AdminStat(
          'Published Groups',
          '$published',
          Icons.verified_rounded,
          const Color(0xFF059669),
          const Color(0xFFECFDF5),
          '/grade_management',
          'Finalized/published',
          routeArgs: 'publish'),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final medium = constraints.maxWidth >= 560;
      final columns = wide ? 4 : (medium ? 3 : 2);
      final aspect = wide ? 1.25 : (medium ? 1.1 : 0.95);
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: cards.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: aspect),
        itemBuilder: (context, index) {
          final item = cards[index];
          return Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.pushNamed(context, item.route,
                  arguments: item.routeArgs),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFE7EDF5)),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x060F172A),
                          blurRadius: 10,
                          offset: Offset(0, 4))
                    ]),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                                color: item.bg,
                                borderRadius: BorderRadius.circular(12)),
                            child:
                                Icon(item.icon, color: item.color, size: 20)),
                        const Spacer(),
                        Icon(Icons.arrow_outward_rounded,
                            size: 15, color: Colors.grey.shade400),
                      ]),
                      const Spacer(),
                      Text(item.value,
                          style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF14213D),
                              height: 1)),
                      const SizedBox(height: 4),
                      Text(item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF14213D))),
                      const SizedBox(height: 2),
                      Text(item.hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 10, color: Color(0xFF718096))),
                    ]),
              ),
            ),
          );
        },
      );
    });
  }

  Widget _buildHeroCard({
    required bool isSuperAdmin,
    required UserModel user,
    required CampusProvider campus,
  }) {
    final today = _weekdayName(DateTime.now().weekday);
    final todayCount = campus
        .getRoutinesForUser(user)
        .where((r) => r.dayOfWeek == today)
        .length;
    final accent =
        isSuperAdmin ? const Color(0xFFB91C1C) : const Color(0xFF0F766E);
    final accent2 =
        isSuperAdmin ? const Color(0xFFEF4444) : const Color(0xFF14B8A6);
    final firstName = user.name.trim().split(' ').first;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
            colors: [accent, accent2],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
              color: accent.withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 10))
        ],
      ),
      child: Stack(children: [
        Positioned(
            right: -10,
            top: -16,
            child: Icon(
                isSuperAdmin
                    ? Icons.admin_panel_settings_rounded
                    : Icons.school_rounded,
                size: 120,
                color: Colors.white.withValues(alpha: 0.10))),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
                border:
                    Border.all(color: Colors.white.withValues(alpha: 0.22))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                  isSuperAdmin
                      ? Icons.security_rounded
                      : Icons.workspace_premium_rounded,
                  size: 14,
                  color: Colors.white),
              const SizedBox(width: 6),
              Text(
                  isSuperAdmin
                      ? 'SUPER ADMIN CONTROL CENTER'
                      : 'PROGRAM COORDINATION WORKSPACE',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8)),
            ]),
          ),
          const SizedBox(height: 16),
          Text('Welcome, $firstName!',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4)),
          const SizedBox(height: 6),
          Text(
            isSuperAdmin
                ? 'Monitor departments, manage users, and keep academic operations running smoothly.'
                : 'Manage courses, routines, notices, and student progress for your department.',
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.9),
                fontSize: 12,
                height: 1.55),
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _heroChip(Icons.apartment_outlined,
                isSuperAdmin ? 'All departments' : user.department),
            _heroChip(Icons.today_outlined,
                '$todayCount class${todayCount == 1 ? '' : 'es'} today'),
            _heroChip(Icons.people_alt_outlined,
                '${campus.studentRoster.length} students in scope'),
          ]),
        ]),
      ]),
    );
  }

  Widget _heroChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: Colors.white),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _buildTransferCard(AuthProvider auth) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.security_rounded,
                color: Color(0xFFDC2626),
                size: 21,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Student Academic Transfer',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF991B1B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Super Admin can reassign a student to another department or semester.',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Color(0xFF7F1D1D),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              icon: const Icon(Icons.swap_horiz_rounded),
              label: const Text('Transfer Department & Semester'),
              onPressed: () => _openStudentTransferModal(auth),
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // AUDIT LOGS
  // --------------------------------------------------

  Widget _buildAuditLogs() {
    final user = context.watch<AuthProvider>().currentUser;
    if (user == null) return const SizedBox.shrink();

    Query<Map<String, dynamic>> query =
        FirebaseFirestore.instance.collection('auditLogs');
    final department = user.department.trim();
    final isCse = ['cse', 'bsc in cse'].contains(department.toLowerCase());
    query = isCse
        ? query.where('department',
            whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
        : query.where('department', isEqualTo: department);
    query = query.orderBy('createdAt', descending: true).limit(6);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Academic System Audit Logs',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: query.snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child:
                      Text('Audit logs could not be loaded: ${snapshot.error}'),
                );
              }
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final docs = snapshot.data!.docs;
              if (docs.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('No audit events recorded yet.'),
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < docs.length; i++) ...[
                    _buildAuditItem(
                      icon: _auditIcon(
                          (docs[i].data()['action'] ?? '').toString()),
                      iconColor: _auditColor(
                          (docs[i].data()['action'] ?? '').toString()),
                      backgroundColor: _auditColor(
                              (docs[i].data()['action'] ?? '').toString())
                          .withValues(alpha: 0.12),
                      title: _auditTitle(
                          (docs[i].data()['action'] ?? '').toString()),
                      subtitle: _auditDescription(docs[i].data()),
                      time: _auditTime(docs[i].data()['createdAt']),
                    ),
                    if (i != docs.length - 1)
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  IconData _auditIcon(String action) {
    if (action.contains('USER')) return Icons.person_add_alt_1_rounded;
    if (action.contains('MARK')) return Icons.fact_check_outlined;
    if (action.contains('RESULT') || action.contains('GRADE')) {
      return Icons.school_outlined;
    }
    if (action.contains('ASSESSMENT')) return Icons.assignment_outlined;
    if (action.contains('TRANSFER')) return Icons.swap_horiz_rounded;
    return Icons.history_rounded;
  }

  Color _auditColor(String action) {
    if (action.contains('USER')) return const Color(0xFF2563EB);
    if (action.contains('MARK') || action.contains('RESULT')) {
      return const Color(0xFF059669);
    }
    if (action.contains('TRANSFER')) return const Color(0xFFDC2626);
    return const Color(0xFF8B5CF6);
  }

  String _auditTitle(String action) {
    const labels = {
      'CREATE_USER': 'Account Created',
      'CREATE_ASSESSMENT': 'Assessment Created',
      'SAVE_ASSESSMENT_MARKS': 'Student Marks Saved',
      'SUBMIT_COURSE_GRADES': 'Course Grades Submitted',
      'START_RESULT_REVIEW': 'Result Review Started',
      'APPROVE_RESULT': 'Result Approved',
      'RETURN_RESULT': 'Result Returned for Correction',
      'PUBLISH_COURSE_RESULTS': 'Course Results Published',
      'UPDATE_GRADE_SCALE': 'Grade Scale Updated',
      'MIGRATE_LEGACY_RESULTS': 'Legacy Results Migrated',
      'TRANSFER_STUDENT': 'Student Academic Transfer',
    };
    return labels[action] ?? action.replaceAll('_', ' ').toLowerCase();
  }

  String _auditDescription(Map<String, dynamic> data) {
    final actor = (data['actorUid'] ?? '').toString();
    final role = (data['actorRole'] ?? '').toString();
    final target = (data['targetRole'] ?? '').toString();
    final courseId = (data['courseId'] ?? '').toString();
    final parts = <String>[];
    if (role.isNotEmpty) parts.add(role);
    if (actor.isNotEmpty) parts.add('by $actor');
    if (target.isNotEmpty) parts.add('· $target');
    if (courseId.isNotEmpty) parts.add('· Course $courseId');
    return parts.isEmpty ? 'Academic system event' : parts.join(' ');
  }

  String _auditTime(dynamic value) {
    if (value is Timestamp) {
      final date = value.toDate().toLocal();
      return '${date.day.toString().padLeft(2, '0')}/'
          '${date.month.toString().padLeft(2, '0')} '
          '${date.hour.toString().padLeft(2, '0')}:'
          '${date.minute.toString().padLeft(2, '0')}';
    }
    return 'Just now';
  }

  Widget _buildAuditItem({
    required IconData icon,
    required Color iconColor,
    required Color backgroundColor,
    required String title,
    required String subtitle,
    required String time,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 5,
      ),
      leading: CircleAvatar(
        backgroundColor: backgroundColor,
        child: Icon(icon, color: iconColor, size: 19),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 13,
          color: Color(0xFF0F172A),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(
          fontSize: 11,
          color: Color(0xFF64748B),
        ),
      ),
      trailing: Text(
        time,
        style: const TextStyle(fontSize: 10, color: Colors.grey),
      ),
    );
  }

  // --------------------------------------------------
  // INFORMATION CARD
  // --------------------------------------------------

  Widget _buildInformationCard(bool isSuperAdmin) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFF2563EB),
            size: 21,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isSuperAdmin
                  ? 'Super Admin actions should be protected by server-side role verification and Firestore security rules. The dashboard UI alone does not enforce permissions.'
                  : 'Program Coordinator actions should be restricted to the assigned department through Firestore security rules.',
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF1E40AF),
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
