import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../models/office_hours_model.dart';
import '../../models/user_model.dart';
import '../../widgets/role_badge_pill.dart';
import '../../widgets/r2_profile_avatar.dart';
import '../../core/utils/helpers.dart';

class TeacherDashboard extends StatefulWidget {
  const TeacherDashboard({super.key});

  @override
  State<TeacherDashboard> createState() => _TeacherDashboardState();
}

class TeacherDashboardStatItem {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final Color bg;
  final String route;
  final String hint;
  final Object? routeArgs;
  const TeacherDashboardStatItem(this.label, this.value, this.icon, this.color,
      this.bg, this.route, this.hint,
      {this.routeArgs});
}

List<TeacherDashboardStatItem> teacherDashboardStatItems({
  int myCoursesCount = 0,
  int studentCount = 0,
  int todayClasses = 0,
  int attendanceCount = 0,
  int resultsCount = 0,
  int pendingResultGroups = 0,
  String today = '',
}) {
  return [
    TeacherDashboardStatItem(
        'My Courses',
        '$myCoursesCount',
        Icons.menu_book_rounded,
        const Color(0xFF0F766E),
        const Color(0xFFECFEFF),
        '/courses',
        'Assigned to you'),
    TeacherDashboardStatItem(
        'Students',
        '$studentCount',
        Icons.groups_rounded,
        const Color(0xFF2563EB),
        const Color(0xFFEFF6FF),
        '/attendance',
        'In your scope'),
    TeacherDashboardStatItem(
        'Today Classes',
        '$todayClasses',
        Icons.today_rounded,
        const Color(0xFFD97706),
        const Color(0xFFFFFBEB),
        '/routine',
        today),
    TeacherDashboardStatItem(
        'Attendance',
        '$attendanceCount',
        Icons.fact_check_rounded,
        const Color(0xFF059669),
        const Color(0xFFECFDF5),
        '/attendance',
        'Course records'),
    // Results + Pending Results remain available outside the Teacher
    // Dashboard printed grid; do not duplicate printed shortcuts here.
  ];
}

class _GridIcon extends StatelessWidget {
  const _GridIcon({
    required this.icon,
    required this.color,
    required this.backgroundColor,
  });

  final IconData icon;
  final Color color;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.10)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.12),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Icon(icon, color: color, size: 20, weight: 600),
    );
  }
}

class _TeacherDashboardState extends State<TeacherDashboard> {
  String _rosterSearch = '';
  String? _subscriptionUserKey;
  bool _creatingDefaultOfficeHours = false;

  static const Color _background = Color(0xFFF5F8FC);
  static const Color _dark = Color(0xFF14213D);
  static const Color _muted = Color(0xFF718096);
  static const Color _green = Color(0xFF0D9488);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;

    final userKey =
        '${user.uid}_${user.role.name}_${user.studentId}_${user.department}_${user.semester}';

    if (_subscriptionUserKey == userKey) return;
    _subscriptionUserKey = userKey;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final latestUser = context.read<AuthProvider>().currentUser;
      if (latestUser == null) return;

      final latestKey =
          '${latestUser.uid}_${latestUser.role.name}_${latestUser.studentId}_${latestUser.department}_${latestUser.semester}';

      if (latestKey != userKey) return;

      final campus = context.read<CampusProvider>();
      campus.watchStudentRoster(latestUser);
      campus.watchAcademicRecordsForUser(latestUser);
    });
  }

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

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        title: Row(
          children: [
            R2ProfileAvatar(
              photoPath: user.photoUrl,
              name: user.name,
              radius: 21,
            ),
            const SizedBox(width: 11),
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
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _dark,
                    ),
                  ),
                  Text(
                    user.department,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: _muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Center(
              child: RoleBadgePill(
                currentRole: user.role,
                onRoleSelected: (role) => auth.switchRole(role),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final latestUser = context.read<AuthProvider>().currentUser;
          if (latestUser == null) return;

          final provider = context.read<CampusProvider>();
          provider.watchStudentRoster(latestUser);
          provider.watchAcademicRecordsForUser(latestUser);

          await Future<void>.delayed(
            const Duration(milliseconds: 400),
          );
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildWelcomeCard(user, campus),
              const SizedBox(height: 22),
              _buildSectionHeading(
                'Faculty Overview',
                'Your academic activity at a glance',
              ),
              const SizedBox(height: 13),
              _buildStatistics(campus, user),
              const SizedBox(height: 26),
              _buildSectionHeading(
                'Quick Actions',
                'Manage your teaching activities',
              ),
              const SizedBox(height: 13),
              _buildQuickActions(),
              const SizedBox(height: 26),
              _buildOfficeHoursCard(user),
              const SizedBox(height: 26),
              _buildSectionHeading(
                'Student Directory',
                '${campus.studentRoster.length} enrolled students',
              ),
              const SizedBox(height: 13),
              _buildStudentSearch(),
              const SizedBox(height: 12),
              _buildStudentRoster(campus),
              const SizedBox(height: 22),
              _buildInformationCard(),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // WELCOME CARD
  // --------------------------------------------------

  Widget _buildWelcomeCard(UserModel user, CampusProvider campus) {
    final firstName = user.name.trim().split(' ').first;
    final today = _weekdayName(DateTime.now().weekday);
    final todayCount = campus
        .getRoutinesForUser(user)
        .where((r) => r.dayOfWeek == today)
        .length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F766E), Color(0xFF0D9488), Color(0xFF14B8A6)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
              color: _green.withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 9)),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -14,
            top: -20,
            child: Icon(Icons.school_rounded,
                size: 125, color: Colors.white.withValues(alpha: 0.09)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.17),
                  borderRadius: BorderRadius.circular(20),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.22)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome_rounded,
                        size: 14, color: Colors.white),
                    SizedBox(width: 6),
                    Text('FACULTY WORKSPACE',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text('Welcome back, $firstName!',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5)),
              const SizedBox(height: 6),
              Text(
                'Manage classes, attendance, grades, and course work from one place.',
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 12,
                    height: 1.55),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _heroChip(Icons.account_balance_outlined, user.department),
                  _heroChip(Icons.today_outlined,
                      '$todayCount class${todayCount == 1 ? '' : 'es'} today'),
                  _heroChip(Icons.groups_outlined,
                      '${campus.studentRoster.length} students'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 6),
          Flexible(
              child: Text(label,
                  softWrap: true,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // SECTION HEADING
  // --------------------------------------------------

  Widget _buildSectionHeading(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: _dark,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(
            color: _muted,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  // --------------------------------------------------
  // STATISTICS
  // --------------------------------------------------

  Widget _buildStatistics(CampusProvider campus, UserModel user) {
    final myCourses = campus.courses
        .where((course) => course.teacherUid.trim() == user.uid.trim())
        .toList();
    final today = _weekdayName(DateTime.now().weekday);
    final todayClasses = campus
        .getRoutinesForUser(user)
        .where((r) => r.dayOfWeek == today)
        .length;
    final pendingResultGroups =
        campus.results.where((r) => r.grades.any((g) => !g.isFinalized)).length;

    final items = teacherDashboardStatItems(
      myCoursesCount: myCourses.length,
      studentCount: campus.studentRoster.length,
      todayClasses: todayClasses,
      attendanceCount: campus.attendance.length,
      resultsCount: campus.results.length,
      pendingResultGroups: pendingResultGroups,
      today: today,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final medium = constraints.maxWidth >= 420;
        final columns = wide ? 3 : (medium ? 2 : 2);
        final aspect = wide ? 1.35 : (medium ? 1.05 : 0.95);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: aspect,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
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
                          offset: Offset(0, 4)),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _GridIcon(
                            icon: item.icon,
                            color: item.color,
                            backgroundColor: item.bg,
                          ),
                          const Spacer(),
                          Icon(Icons.arrow_outward_rounded,
                              size: 15, color: Colors.grey.shade400),
                        ],
                      ),
                      const Spacer(),
                      Text(item.value,
                          style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: _dark,
                              height: 1)),
                      const SizedBox(height: 4),
                      Text(item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _dark)),
                      const SizedBox(height: 2),
                      Text(item.hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10, color: _muted)),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _weekdayName(int weekday) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[(weekday - 1).clamp(0, 6)];
  }

  // --------------------------------------------------
  // QUICK ACTIONS
  // --------------------------------------------------

  Widget _buildQuickActions() {
    final actions = [
      (
        'Submit Grade',
        'Manage student results',
        Icons.grade_rounded,
        const Color(0xFF7C3AED),
        const Color(0xFFF5F3FF),
        '/grade_management',
      ),
      (
        'Assignments',
        'Manage class tasks',
        Icons.assignment_rounded,
        const Color(0xFF2563EB),
        const Color(0xFFEFF6FF),
        '/assignments',
      ),
      (
        'Student Records',
        'View academic records',
        Icons.people_alt_rounded,
        const Color(0xFFEA580C),
        const Color(0xFFFFF7ED),
        '/student_records',
      ),
      (
        'Course Notes',
        'Share learning materials',
        Icons.folder_open_rounded,
        const Color(0xFF0891B2),
        const Color(0xFFECFEFF),
        '/notes',
      ),
      (
        'My Courses',
        'View assigned courses',
        Icons.menu_book_rounded,
        const Color(0xFFB45309),
        const Color(0xFFFFFBEB),
        '/courses',
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: actions.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 1.12,
      ),
      itemBuilder: (context, index) {
        final item = actions[index];

        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              Navigator.pushNamed(context, item.$6);
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFFE9EEF5),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _GridIcon(
                    icon: item.$3,
                    color: item.$4,
                    backgroundColor: item.$5,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: _dark,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            color: _muted,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // --------------------------------------------------
  // OFFICE HOURS
  // --------------------------------------------------

  Future<void> _saveOfficeHours({
    required UserModel user,
    required String days,
    required String time,
    required String room,
    required bool isAvailable,
  }) async {
    final assignedCourses = await FirebaseFirestore.instance
        .collection('courses')
        .where('teacherUid', isEqualTo: user.uid)
        .get();
    final courseIds = assignedCourses.docs.map((doc) => doc.id).toList();

    final model = OfficeHoursModel(
      teacherUid: user.uid,
      teacherName: user.name,
      department: user.department,
      days: days,
      time: time,
      room: room,
      isAvailable: isAvailable,
      courseIds: courseIds,
    );

    await FirebaseFirestore.instance
        .collection('officeHours')
        .doc(user.uid)
        .set(model.toMap(), SetOptions(merge: true));
  }

  Future<void> _editOfficeHours(
    UserModel user,
    OfficeHoursModel current,
  ) async {
    final days = TextEditingController(text: current.days);
    final time = TextEditingController(text: current.time);
    final room = TextEditingController(text: current.room);
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Edit Consultation Schedule'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: days,
                  decoration: const InputDecoration(
                    labelText: 'Days',
                    hintText: 'Mon & Wed',
                  ),
                ),
                TextField(
                  controller: time,
                  decoration: const InputDecoration(
                    labelText: 'Time',
                    hintText: '02:00 PM - 04:00 PM',
                  ),
                ),
                TextField(
                  controller: room,
                  decoration: const InputDecoration(
                    labelText: 'Room / Location',
                    hintText: 'Faculty Room 302',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (days.text.trim().isEmpty ||
                    time.text.trim().isEmpty ||
                    room.text.trim().isEmpty) {
                  return;
                }
                try {
                  await _saveOfficeHours(
                    user: user,
                    days: days.text.trim(),
                    time: time.text.trim(),
                    room: room.text.trim(),
                    isAvailable: current.isAvailable,
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  if (mounted) {
                    AppHelpers.showSnackBar(context, 'Office hours updated.');
                  }
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(
                          content: Text('Could not save schedule: $error')),
                    );
                  }
                }
              },
              child: const Text('Save Schedule'),
            ),
          ],
        ),
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      days.dispose();
      time.dispose();
      room.dispose();
    }
  }

  Widget _buildOfficeHoursCard(UserModel user) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('officeHours')
          .doc(user.uid)
          .snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        if (snapshot.hasData &&
            !snapshot.data!.exists &&
            !_creatingDefaultOfficeHours) {
          _creatingDefaultOfficeHours = true;
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            try {
              await _saveOfficeHours(
                user: user,
                days: 'Mon & Wed',
                time: '02:00 PM - 04:00 PM',
                room: 'Faculty Room 302',
                isAvailable: true,
              );
            } catch (error) {
              _creatingDefaultOfficeHours = false;
              if (context.mounted) {
                AppHelpers.showSnackBar(
                  context,
                  'Could not initialize office hours: $error',
                  isError: true,
                );
              }
            }
          });
        }
        final office = data == null
            ? OfficeHoursModel(
                teacherUid: user.uid,
                teacherName: user.name,
                department: user.department,
                days: 'Mon & Wed',
                time: '02:00 PM - 04:00 PM',
                room: 'Faculty Room 302',
                isAvailable: true,
                courseIds: const [],
              )
            : OfficeHoursModel.fromMap(data);

        return Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(19),
            border: Border.all(color: const Color(0xFFE7EDF4)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.025),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.meeting_room_rounded,
                      color: Color(0xFF2563EB), size: 22),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('Office Hours',
                        style: TextStyle(
                            color: _dark,
                            fontSize: 15,
                            fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    tooltip: 'Edit schedule',
                    onPressed: () => _editOfficeHours(user, office),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  Switch(
                    value: office.isAvailable,
                    activeTrackColor: const Color(0xFF10B981),
                    onChanged: (value) async {
                      try {
                        await _saveOfficeHours(
                          user: user,
                          days: office.days,
                          time: office.time,
                          room: office.room,
                          isAvailable: value,
                        );
                      } catch (error) {
                        if (context.mounted) {
                          AppHelpers.showSnackBar(
                            context,
                            'Could not update status: $error',
                            isError: true,
                          );
                        }
                      }
                    },
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: office.isAvailable
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  office.isAvailable
                      ? 'Available for consultation'
                      : 'Currently busy',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: office.isAvailable
                        ? const Color(0xFF059669)
                        : const Color(0xFFDC2626),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _officeDetailRow(
                  Icons.calendar_month_rounded, 'Schedule', office.days),
              const SizedBox(height: 10),
              _officeDetailRow(Icons.access_time_rounded, 'Time', office.time),
              const SizedBox(height: 10),
              _officeDetailRow(
                  Icons.location_on_rounded, 'Location', office.room),
              if (snapshot.hasError) ...[
                const SizedBox(height: 8),
                const Text('Could not sync office hours with the server.',
                    style: TextStyle(color: Colors.red, fontSize: 11)),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _officeDetailRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 17, color: _muted),
        const SizedBox(width: 10),
        SizedBox(
          width: 62,
          child:
              Text(label, style: const TextStyle(color: _muted, fontSize: 11)),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            value,
            maxLines: 2,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: const TextStyle(
                color: _dark, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _buildStudentSearch() {
    return TextField(
      onChanged: (value) {
        setState(() {
          _rosterSearch = value.trim().toLowerCase();
        });
      },
      decoration: InputDecoration(
        hintText: 'Search by student name or ID',
        hintStyle: const TextStyle(
          fontSize: 12,
          color: Color(0xFF94A3B8),
        ),
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: Color(0xFF64748B),
        ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: Color(0xFFE7EDF4),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: _green,
            width: 1.5,
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // STUDENT ROSTER
  // --------------------------------------------------

  Widget _buildStudentRoster(CampusProvider campus) {
    final roster = campus.studentRoster.where((student) {
      return student.studentName.toLowerCase().contains(_rosterSearch) ||
          student.studentId.toLowerCase().contains(_rosterSearch);
    }).toList();

    if (roster.isEmpty) {
      return _buildEmptyState(
        icon: Icons.people_outline_rounded,
        title: _rosterSearch.isEmpty
            ? 'No Students Available'
            : 'No Matching Students',
        subtitle: _rosterSearch.isEmpty
            ? 'Student roster has not been uploaded yet.'
            : 'Try searching with another name or student ID.',
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: const Color(0xFFE7EDF4),
        ),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: roster.length > 8 ? 8 : roster.length,
        separatorBuilder: (_, __) => const Divider(
          height: 1,
          indent: 68,
          color: Color(0xFFEDF1F5),
        ),
        itemBuilder: (context, index) {
          final student = roster[index];

          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 13,
              vertical: 3,
            ),
            leading: R2ProfileAvatar(
              photoPath: student.photoUrl,
              name: student.studentName,
              radius: 21,
            ),
            title: Text(
              student.studentName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _dark,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            subtitle: Text(
              'ID: ${student.studentId}',
              style: const TextStyle(
                color: _muted,
                fontSize: 10,
              ),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: Color(0xFF94A3B8),
            ),
            onTap: () {
              Navigator.pushNamed(context, '/student_records');
            },
          );
        },
      ),
    );
  }

  // --------------------------------------------------
  // INFORMATION CARD
  // --------------------------------------------------

  Widget _buildInformationCard() {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFDBEAFE),
        ),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.lightbulb_outline_rounded,
            color: Color(0xFF2563EB),
            size: 21,
          ),
          SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Faculty Workspace Tip',
                  style: TextStyle(
                    color: Color(0xFF1E40AF),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  'Use Quick Actions to manage attendance, results and assignments. Student statistics are loaded from your academic records.',
                  style: TextStyle(
                    color: Color(0xFF1E40AF),
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // EMPTY STATE
  // --------------------------------------------------

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: const Color(0xFFE7EDF4),
        ),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            size: 38,
            color: const Color(0xFF94A3B8),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              color: _dark,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _muted,
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
