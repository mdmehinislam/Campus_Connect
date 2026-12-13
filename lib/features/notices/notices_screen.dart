import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/department.dart';
import '../../models/notice_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/role_badge_pill.dart';
import '../../utils/app_colors.dart';
import '../../models/user_model.dart';

/// Whether [notice] is visible to a user with [userRole] and
/// [userDepartment].
///
/// This is the single notice-visibility implementation used by the UI. The
/// audience policy is unchanged:
/// - CR notices: Students + CRs.
/// - Teacher notices: Students + CRs + Teachers.
/// - Coordinator/Super Admin notices: Everyone, or Teachers & Admins only
///   when the audience is `teachers_admins`.
/// - Admin-only notices (`teachers_admins`): Teachers + Program Coordinators
///   + Super Admin.
bool canUserSeeNotice({
  required UserRole userRole,
  required String userDepartment,
  required NoticeModel notice,
}) {
  final audience = notice.audience.trim().toLowerCase();

  final canSeeAudience = switch (userRole) {
    UserRole.student ||
    UserRole.cr =>
      ['students_cr', 'students_cr_teachers', 'everyone'].contains(audience),
    UserRole.teacher => ['students_cr_teachers', 'everyone', 'teachers_admins']
        .contains(audience),
    UserRole.programCoordinator ||
    UserRole.superAdmin =>
      ['everyone', 'teachers_admins'].contains(audience),
  };

  if (!canSeeAudience) return false;

  if (userRole == UserRole.superAdmin) return true;

  final noticeDepartment = normalizeDepartment(notice.department);
  return noticeDepartment == 'all' ||
      isSameDepartment(noticeDepartment, userDepartment);
}

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key});

  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> {
  String _selectedCategory = 'All';
  String _searchQuery = '';

  final List<String> _categories = const [
    'All',
    'Academic',
    'Administrative',
    'Events',
  ];

  // --------------------------------------------------
  // NOTICE DETAILS
  // --------------------------------------------------

  bool _wasEdited(NoticeModel notice) {
    final created = notice.createdAt;
    final updated = notice.updatedAt;
    if (updated == null) return false;
    if (created == null) return true;
    return updated.difference(created).inSeconds.abs() > 60;
  }

  void _showNoticeDetail(NoticeModel notice) {
    final user = context.read<AuthProvider>().currentUser;
    showDialog(
      context: context,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.75,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _categoryBadge(notice.category),
                            if (notice.isImportant) _urgentBadge(),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          notice.title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _detailInfo(
                          Icons.calendar_today_outlined,
                          'Published',
                          notice.createdAt != null
                              ? _formatDateTime(notice.createdAt)
                              : notice.date,
                        ),
                        const SizedBox(height: 9),
                        _detailInfo(
                          Icons.person_outline,
                          'Issued by',
                          notice.author,
                        ),
                        if (notice.creatorRole.trim().isNotEmpty) ...[
                          const SizedBox(height: 9),
                          _detailInfo(
                            Icons.badge_outlined,
                            'Role',
                            notice.creatorRole,
                          ),
                        ],
                        if (_wasEdited(notice)) ...[
                          const SizedBox(height: 9),
                          _detailInfo(
                            Icons.update,
                            'Last updated',
                            _formatDateTime(notice.updatedAt),
                          ),
                        ],
                        const SizedBox(height: 9),
                        _detailInfo(
                          Icons.account_balance_outlined,
                          'Department',
                          notice.department,
                        ),
                        const SizedBox(height: 18),
                        const Divider(
                          color: Color(0xFFE2E8F0),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Notice Details',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          notice.content,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.7,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (user != null && _canManageNotice(notice, user))
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    _showEditNoticeDialog(user, notice),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: const Text('Edit'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _deleteNotice(user, notice),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: Colors.red,
                                ),
                                label: const Text(
                                  'Delete',
                                  style: TextStyle(color: Colors.red),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(
                                    color: Color(0xFFFECACA),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (user != null && _canManageNotice(notice, user))
                        const SizedBox(height: 10),
                      SizedBox(
                        height: 46,
                        child: ElevatedButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryBlue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Close Notice'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
  // --------------------------------------------------
  // ADD NOTICE
  // --------------------------------------------------

  Future<void> _showCreateNoticeDialog(UserModel user) async {
    final formKey = GlobalKey<FormState>();
    final titleController = TextEditingController();
    final contentController = TextEditingController();

    String category = 'Academic';
    String audience = 'everyone';

    final isCr = user.role == UserRole.cr;
    final canChooseAudience = user.role == UserRole.programCoordinator ||
        user.role == UserRole.superAdmin;

    bool isImportant = false;
    bool isSaving = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              return AlertDialog(
                title: const Text('Publish New Notice'),
                content: SizedBox(
                  width: double.maxFinite,
                  child: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextFormField(
                            controller: titleController,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Notice Title',
                              prefixIcon: Icon(Icons.title),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Enter notice title';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            initialValue: category,
                            decoration: const InputDecoration(
                              labelText: 'Notice Category',
                              prefixIcon: Icon(Icons.category_outlined),
                            ),
                            items: isCr
                                ? const [
                                    DropdownMenuItem(
                                      value: 'Academic',
                                      child: Text('Academic'),
                                    ),
                                  ]
                                : const [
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
                          const SizedBox(height: 14),
                          if (canChooseAudience) ...[
                            const SizedBox(height: 14),
                            DropdownButtonFormField<String>(
                              initialValue: audience,
                              decoration: const InputDecoration(
                                labelText: 'Notice Audience',
                                prefixIcon: Icon(Icons.groups_outlined),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'everyone',
                                  child: Text('Everyone'),
                                ),
                                DropdownMenuItem(
                                  value: 'teachers_admins',
                                  child: Text('Teachers & Admins Only'),
                                ),
                              ],
                              onChanged: isSaving
                                  ? null
                                  : (value) {
                                      if (value != null) {
                                        setDialogState(() {
                                          audience = value;
                                        });
                                      }
                                    },
                            ),
                          ],
                          TextFormField(
                            controller: contentController,
                            maxLines: 5,
                            minLines: 3,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Notice Details',
                              alignLabelWithHint: true,
                              prefixIcon: Icon(Icons.description_outlined),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Enter notice details';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: isImportant,
                            activeColor: Colors.red,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text(
                              'Important / Urgent Notice',
                              style: TextStyle(fontSize: 13),
                            ),
                            onChanged: isSaving
                                ? null
                                : (value) {
                                    setDialogState(() {
                                      isImportant = value ?? false;
                                    });
                                  },
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Department: ${user.role == UserRole.superAdmin ? 'All Departments' : user.department}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: isSaving
                        ? null
                        : () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            Navigator.of(dialogContext).pop();
                          },
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton.icon(
                    onPressed: isSaving
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) {
                              return;
                            }

                            setDialogState(() {
                              isSaving = true;
                            });

                            try {
                              await context.read<CampusProvider>().addNotice(
                                    title: titleController.text.trim(),
                                    department: user.role == UserRole.superAdmin
                                        ? 'All'
                                        : user.department,
                                    category: category,
                                    content: contentController.text.trim(),
                                    isImportant: isImportant,
                                    author: user.name,
                                    creatorUid: user.uid,
                                    creatorRole: _roleLabel(user.role),
                                    audience:
                                        canChooseAudience ? audience : null,
                                  );

                              if (!dialogContext.mounted || !mounted) return;

                              Navigator.of(dialogContext).pop();

                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Notice published successfully!',
                                  ),
                                ),
                              );
                            } catch (error) {
                              if (dialogContext.mounted) {
                                setDialogState(() {
                                  isSaving = false;
                                });
                              }

                              if (!mounted) return;

                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not publish notice: $error',
                                  ),
                                ),
                              );
                            }
                          },
                    icon: isSaving
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.campaign_outlined),
                    label: Text(
                      isSaving ? 'Publishing...' : 'Publish',
                    ),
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

  String _roleLabel(UserRole role) {
    switch (role) {
      case UserRole.student:
        return 'Student';
      case UserRole.cr:
        return 'CR';
      case UserRole.teacher:
        return 'Teacher';
      case UserRole.programCoordinator:
        return 'Program Coordinator';
      case UserRole.superAdmin:
        return 'Super Admin';
    }
  }

  String _formatDateTime(DateTime? value) {
    if (value == null) return '';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final local = value.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${local.day.toString().padLeft(2, '0')} '
        '${months[local.month - 1]} ${local.year} · '
        '$hour:${local.minute.toString().padLeft(2, '0')} $period';
  }

  String _formatDateOnly(DateTime? value) {
    final full = _formatDateTime(value);
    final separator = full.indexOf(' · ');
    return separator < 0 ? full : full.substring(0, separator);
  }

  bool _canManageNotice(NoticeModel notice, UserModel user) {
    if (user.role == UserRole.superAdmin) return true;
    return notice.isOwnedBy(user.uid);
  }

  Future<void> _showEditNoticeDialog(
    UserModel user,
    NoticeModel notice,
  ) async {
    if (!_canManageNotice(notice, user)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You can only edit notices that you created.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final formKey = GlobalKey<FormState>();
    final titleController = TextEditingController(text: notice.title);
    final contentController = TextEditingController(text: notice.content);
    String category = notice.category;
    bool isImportant = notice.isImportant;
    bool isSaving = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              return AlertDialog(
                title: const Text('Edit Notice'),
                content: SizedBox(
                  width: double.maxFinite,
                  child: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextFormField(
                            controller: titleController,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Notice Title',
                              prefixIcon: Icon(Icons.title),
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                    ? 'Enter notice title'
                                    : null,
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            initialValue: category,
                            decoration: const InputDecoration(
                              labelText: 'Notice Category',
                              prefixIcon: Icon(Icons.category_outlined),
                            ),
                            items: _categories
                                .where((item) => item != 'All')
                                .map(
                                  (item) => DropdownMenuItem(
                                    value: item,
                                    child: Text(item),
                                  ),
                                )
                                .toList(),
                            onChanged: isSaving
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setDialogState(() => category = value);
                                    }
                                  },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: contentController,
                            maxLines: 5,
                            minLines: 3,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Notice Details',
                              alignLabelWithHint: true,
                              prefixIcon: Icon(Icons.description_outlined),
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                    ? 'Enter notice details'
                                    : null,
                          ),
                          const SizedBox(height: 12),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: isImportant,
                            activeColor: Colors.red,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text(
                              'Important / Urgent Notice',
                              style: TextStyle(fontSize: 13),
                            ),
                            onChanged: isSaving
                                ? null
                                : (value) => setDialogState(
                                      () => isImportant = value ?? false,
                                    ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: isSaving
                        ? null
                        : () => Navigator.of(dialogContext).pop(),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton.icon(
                    onPressed: isSaving
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            setDialogState(() => isSaving = true);
                            try {
                              await context.read<CampusProvider>().updateNotice(
                                    noticeId: notice.id,
                                    title: titleController.text.trim(),
                                    category: category,
                                    content: contentController.text.trim(),
                                    isImportant: isImportant,
                                  );
                              if (!dialogContext.mounted || !mounted) return;
                              Navigator.of(dialogContext).pop();
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Notice updated.'),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            } catch (error) {
                              if (dialogContext.mounted) {
                                setDialogState(() => isSaving = false);
                              }
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content:
                                      Text('Could not update notice: $error'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          },
                    icon: isSaving
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(isSaving ? 'Saving...' : 'Save changes'),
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

  Future<void> _deleteNotice(UserModel user, NoticeModel notice) async {
    if (!_canManageNotice(notice, user)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You can only delete notices that you created.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final campus = context.read<CampusProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete notice?'),
        content: Text(
          '"${notice.title}" will be removed from the notice board.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await campus.deleteNotice(notice.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Notice deleted.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not delete notice: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // --------------------------------------------------
  // MAIN BUILD
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final campus = context.watch<CampusProvider>();
    final user = auth.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    final allNotices = campus.notices;

    final visibleNotices = allNotices
        .where(
          (notice) => canUserSeeNotice(
            userRole: user.role,
            userDepartment: user.department,
            notice: notice,
          ),
        )
        .toList();

    final notices = visibleNotices.where((notice) {
      final matchesCategory = _selectedCategory == 'All' ||
          notice.category.toLowerCase() == _selectedCategory.toLowerCase();

      final query = _searchQuery.trim().toLowerCase();

      final matchesSearch = query.isEmpty ||
          notice.title.toLowerCase().contains(query) ||
          notice.content.toLowerCase().contains(query) ||
          notice.category.toLowerCase().contains(query) ||
          notice.author.toLowerCase().contains(query);

      return matchesCategory && matchesSearch;
    }).toList();

    final urgentCount =
        visibleNotices.where((notice) => notice.isImportant).length;
    final canCreateNotice = user.role == UserRole.cr ||
        user.role == UserRole.teacher ||
        user.role == UserRole.programCoordinator ||
        user.role == UserRole.superAdmin;

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      floatingActionButton: canCreateNotice
          ? FloatingActionButton.extended(
              heroTag: 'notices_create_notice_fab',
              onPressed: () => _showCreateNoticeDialog(user),
              backgroundColor: AppColors.primaryBlue,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add Notice'),
            )
          : null,
      appBar: AppBar(
        title: const Text(
          'Campus Notices',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 19,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: RoleBadgePill(
              currentRole: user.role,
              onRoleSelected: (role) {
                auth.switchRole(role);
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // HEADER SUMMARY
          _buildHeaderSummary(
            totalNotices: visibleNotices.length,
            urgentCount: urgentCount,
          ),

          // SEARCH
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: TextField(
              onChanged: (value) {
                setState(() {
                  _searchQuery = value;
                });
              },
              decoration: InputDecoration(
                hintText: 'Search notices...',
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Color(0xFF64748B),
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          setState(() {
                            _searchQuery = '';
                          });
                        },
                        icon: const Icon(Icons.close),
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 14,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: Color(0xFFE2E8F0),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: Color(0xFFE2E8F0),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: AppColors.primaryBlue,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),

          // CATEGORY FILTER
          _buildCategorySelector(),

          const SizedBox(height: 8),

          // LIST HEADER
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 4,
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Latest Announcements',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                Text(
                  '${notices.length} notices',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),

          // NOTICE LIST
          Expanded(
            child: notices.isEmpty
                ? _buildEmptyState()
                : RefreshIndicator(
                    onRefresh: () => campus.refreshNotices(),
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        16,
                        10,
                        16,
                        24,
                      ),
                      itemCount: notices.length,
                      itemBuilder: (context, index) {
                        final notice = notices[index];

                        return _buildNoticeCard(notice);
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // HEADER SUMMARY
  // --------------------------------------------------

  Widget _buildHeaderSummary({
    required int totalNotices,
    required int urgentCount,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF2563EB),
            Color(0xFF1D4ED8),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Campus Bulletin Board',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Stay informed with the latest campus updates.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white70,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _summaryChip(
                      Icons.notifications_active_outlined,
                      '$totalNotices Total',
                    ),
                    const SizedBox(width: 8),
                    _summaryChip(
                      Icons.priority_high_rounded,
                      '$urgentCount Urgent',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            height: 58,
            width: 58,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              Icons.campaign_rounded,
              color: Colors.white,
              size: 32,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 9,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.17),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            color: Colors.white,
            size: 13,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // CATEGORY SELECTOR
  // --------------------------------------------------

  Widget _buildCategorySelector() {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final category = _categories[index];
          final selected = category == _selectedCategory;

          return Center(
            child: ChoiceChip(
              label: Text(category),
              selected: selected,
              selectedColor: AppColors.primaryBlue,
              backgroundColor: Colors.white,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 0,
              ),
              labelPadding: const EdgeInsets.symmetric(
                horizontal: 4,
              ),
              labelStyle: TextStyle(
                color: selected ? Colors.white : const Color(0xFF475569),
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: selected
                      ? AppColors.primaryBlue
                      : const Color(0xFFE2E8F0),
                ),
              ),
              onSelected: (value) {
                if (value) {
                  setState(() {
                    _selectedCategory = category;
                  });
                }
              },
            ),
          );
        },
      ),
    );
  }

  // --------------------------------------------------
  // NOTICE CARD
  // --------------------------------------------------

  Widget _buildNoticeCard(NoticeModel notice) {
    final user = context.read<AuthProvider>().currentUser;
    final canManage = user != null && _canManageNotice(notice, user);
    final displayDate = _wasEdited(notice)
        ? 'Edited ${_formatDateOnly(notice.updatedAt)}'
        : notice.createdAt != null
            ? _formatDateOnly(notice.createdAt)
            : notice.date;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: notice.isImportant
              ? const Color(0xFFFECACA)
              : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showNoticeDetail(notice),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (notice.isImportant) ...[
                      _urgentBadge(),
                      const SizedBox(width: 7),
                    ],
                    _categoryBadge(notice.category),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        displayDate,
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ),
                    if (canManage)
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        icon: const Icon(
                          Icons.more_vert,
                          size: 18,
                          color: Color(0xFF94A3B8),
                        ),
                        onSelected: (value) {
                          if (value == 'edit') {
                            _showEditNoticeDialog(user, notice);
                          } else if (value == 'delete') {
                            _deleteNotice(user, notice);
                          }
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(
                            value: 'edit',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.edit_outlined),
                              title: Text('Edit notice'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                Icons.delete_outline,
                                color: Colors.red,
                              ),
                              title: Text(
                                'Delete notice',
                                style: TextStyle(color: Colors.red),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  notice.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  notice.content,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 13),
                const Divider(
                  height: 1,
                  color: Color(0xFFF1F5F9),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.person_outline_rounded,
                      size: 15,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        notice.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Read details',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.primaryBlue,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 3),
                    const Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 10,
                      color: AppColors.primaryBlue,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // BADGES
  // --------------------------------------------------

  Widget _categoryBadge(String category) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 9,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        category,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: AppColors.primaryBlue,
        ),
      ),
    );
  }

  Widget _urgentBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: const Color(0xFFFECACA),
        ),
      ),
      child: const Text(
        'URGENT',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: Color(0xFFDC2626),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // DETAIL INFORMATION
  // --------------------------------------------------

  Widget _detailInfo(
    IconData icon,
    String label,
    String value,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 16,
          color: const Color(0xFF64748B),
        ),
        const SizedBox(width: 9),
        Text(
          '$label: ',
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF334155),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  // --------------------------------------------------
  // EMPTY STATE
  // --------------------------------------------------

  Widget _buildEmptyState() {
    final bool searching =
        _searchQuery.trim().isNotEmpty || _selectedCategory != 'All';

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              height: 82,
              width: 82,
              decoration: const BoxDecoration(
                color: Color(0xFFEFF6FF),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.notifications_off_outlined,
                color: AppColors.primaryBlue,
                size: 38,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              searching ? 'No Matching Notices' : 'No Notices Available',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              searching
                  ? 'Try another keyword or select a different category.'
                  : 'There are no campus announcements at the moment.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                height: 1.5,
              ),
            ),
            if (searching) ...[
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _selectedCategory = 'All';
                    _searchQuery = '';
                  });
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Clear Filters'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
