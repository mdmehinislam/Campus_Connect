import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/routes/app_routes.dart';
import '../../core/utils/course_code.dart';
import '../../core/utils/department.dart';
import '../../models/result_model.dart';
import '../../widgets/r2_profile_avatar.dart';
import '../../widgets/consultation_hours_card.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/role_badge_pill.dart';
import '../../utils/app_colors.dart';

class StudentDashboard extends StatefulWidget {
  final Function(int)? onTabChange;

  const StudentDashboard({
    super.key,
    this.onTabChange,
  });

  @override
  State<StudentDashboard> createState() => _StudentDashboardState();
}

class _StudentDashboardState extends State<StudentDashboard> {
  String? _academicWatchKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;

    final key =
        '${user.uid}_${user.role.name}_${user.studentId}_${user.department}_${user.semester}';
    if (_academicWatchKey == key) return;
    _academicWatchKey = key;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final latestUser = context.read<AuthProvider>().currentUser;
      if (latestUser == null) return;
      final latestKey =
          '${latestUser.uid}_${latestUser.role.name}_${latestUser.studentId}_${latestUser.department}_${latestUser.semester}';
      if (latestKey != key) return;
      context.read<CampusProvider>().watchAcademicRecordsForUser(latestUser);
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    final campus = Provider.of<CampusProvider>(context);
    final user = auth.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final userRoutines = campus.getRoutinesForUser(user);
    final results = campus.results;
    final totalCredits = results.fold<int>(
      0,
      (total, result) => total + result.creditsCompleted,
    );
    final weightedGpa = results.fold<double>(
      0,
      (total, result) => total + result.gpa * result.creditsCompleted,
    );
    final dashboardCgpa =
        totalCredits > 0 ? weightedGpa / totalCredits : user.cgpa;
    final visibleNotices = campus.notices.where((notice) {
      final department = normalizeDepartment(notice.department);
      return department == 'all' ||
          isSameDepartment(department, user.department);
    }).toList();
    final orderedResults = List<SemesterResult>.from(results)
      ..sort((a, b) =>
          _semesterNumber(b.semester).compareTo(_semesterNumber(a.semester)));

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      appBar: AppBar(
        title: Row(
          children: [
            R2ProfileAvatar(
              photoPath: user.photoUrl,
              name: user.name,
              radius: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Hello, ${user.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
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
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 14),

            _buildCampusBanner(),

            const SizedBox(height: 16),

            _buildCgpaCard(context, dashboardCgpa),

            const SizedBox(height: 12),

            _buildLatestResultCard(
              context,
              orderedResults.isEmpty ? null : orderedResults.first,
            ),

            const SizedBox(height: 24),

            const Text(
              'Academic Services',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),

            const SizedBox(height: 12),

            // Responsive Academic Services Grid
            GridView.count(
              crossAxisCount: 3,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 0.85,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _buildActionTile(
                  context: context,
                  icon: Icons.calendar_month_rounded,
                  label: 'Class Routine',
                  color: AppColors.accentBlue,
                  bgColor: AppColors.accentBlueLight,
                  route: AppRoutes.routine,
                ),
                _buildActionTile(
                  context: context,
                  icon: Icons.assignment_outlined,
                  label: 'Assignments',
                  color: AppColors.accentOrange,
                  bgColor: AppColors.accentOrangeLight,
                  route: AppRoutes.assignments,
                ),
                _buildActionTile(
                  context: context,
                  icon: Icons.check_circle_outline_rounded,
                  label: 'Attendance',
                  color: AppColors.accentGreen,
                  bgColor: AppColors.accentGreenLight,
                  route: AppRoutes.attendance,
                ),
                _buildActionTile(
                  context: context,
                  icon: Icons.grade_rounded,
                  label: 'Results',
                  color: AppColors.accentPurple,
                  bgColor: AppColors.accentPurpleLight,
                  route: AppRoutes.results,
                ),
                _buildActionTile(
                  context: context,
                  icon: Icons.menu_book_rounded,
                  label: 'Academic Resources',
                  color: AppColors.accentTeal,
                  bgColor: AppColors.accentTealLight,
                  route: AppRoutes.notes,
                ),
                _buildActionTile(
                  context: context,
                  icon: Icons.book_outlined,
                  label: 'Courses',
                  color: AppColors.accentBlue,
                  bgColor: AppColors.accentBlueLight,
                  route: AppRoutes.courses,
                ),
              ],
            ),

            ConsultationHoursCard(
              user: user,
              courses: campus.courses,
            ),

            const SizedBox(height: 24),

            // Department Routine
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Your Department Routine',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pushNamed(context, '/routine'),
                  child: const Text('View All'),
                ),
              ],
            ),

            const SizedBox(height: 6),

            if (userRoutines.isEmpty)
              _buildEmptyCard(
                icon: Icons.calendar_month_outlined,
                message: 'No class routines uploaded yet for this department.',
              )
            else
              ...userRoutines.take(2).map(
                    (routine) => _buildRoutineCard(routine),
                  ),

            const SizedBox(height: 24),

            // Campus Announcements
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Campus Announcements',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pushNamed(context, '/notices'),
                  child: const Text('View All'),
                ),
              ],
            ),

            const SizedBox(height: 6),

            if (visibleNotices.isEmpty)
              _buildEmptyCard(
                icon: Icons.notifications_none_rounded,
                message: 'No announcements available right now.',
              )
            else
              ...visibleNotices.take(2).map(
                    (notice) => _buildNoticeCard(notice),
                  ),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildCampusBanner() {
    return Container(
      height: 142,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF075B3A), Color(0xFF13A66A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF087A4B).withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/bubt_campus_banner.jpg',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.black.withValues(alpha: 0.68),
                  Colors.black.withValues(alpha: 0.28),
                ],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                  child: const Icon(
                    Icons.school_rounded,
                    color: Color(0xFFDDF8E9),
                    size: 28,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Welcome to',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Bangladesh University of Business and Technology',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.2,
                        ),
                      ),
                      SizedBox(height: 5),
                      Text(
                        'Connect • Learn • Manage • Grow',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xFFDDF8E9),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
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
  }

  // CGPA Card
  Widget _buildCgpaCard(BuildContext context, double cgpa) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF075B3A),
            Color(0xFF087A4B),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryBlue.withValues(alpha: 0.3),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Cumulative GPA (CGPA)',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      cgpa.toStringAsFixed(2),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      '/ 4.00',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Your academic performance',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: () => Navigator.pushNamed(context, '/results'),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Column(
                children: [
                  Icon(
                    Icons.assessment_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Grades',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  int _semesterNumber(String semester) {
    final match = RegExp(r'(\d+)').firstMatch(semester);
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }

  Widget _buildLatestResultCard(
    BuildContext context,
    SemesterResult? result,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primaryBlue.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Academic Results',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color.fromARGB(255, 255, 255, 255),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  result == null
                      ? 'No results have been published yet.'
                      : '${result.semester} · ${result.creditsCompleted} credits',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          if (result != null)
            Text(
              result.gpa.toStringAsFixed(2),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF7C3AED),
              ),
            ),
          IconButton(
            onPressed: () => Navigator.pushNamed(context, '/results'),
            icon: const Icon(
              Icons.assessment_rounded,
              color: Colors.white,
              size: 24,
            ),
            tooltip: 'View results',
          ),
        ],
      ),
    );
  }

  // Responsive Quick Action Tile
  Widget _buildActionTile({
    required BuildContext context,
    required IconData icon,
    required String label,
    required Color color,
    required Color bgColor,
    required String route,
  }) {
    return InkWell(
      onTap: () => Navigator.pushNamed(context, route),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: 4,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                color: color,
                size: 22,
              ),
            ),
            const SizedBox(height: 6),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Routine Card
  Widget _buildRoutineCard(dynamic routine) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  routine.dayOfWeek,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryBlue,
                  ),
                ),
                Text(
                  routine.startTime,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${normalizeCourseCode(routine.courseCode)} · ${routine.courseName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${routine.room} (${routine.building}) · ${routine.teacher}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Notice Card
  Widget _buildNoticeCard(dynamic notice) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    notice.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryBlue,
                    ),
                  ),
                ),
              ),
              const Spacer(),
              Text(
                notice.date,
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            notice.title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            notice.content,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  // Empty State
  Widget _buildEmptyCard({
    required IconData icon,
    required String message,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            size: 28,
            color: const Color(0xFF94A3B8),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}
