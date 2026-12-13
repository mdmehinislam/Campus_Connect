import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/course_code.dart';
import '../../models/user_model.dart';
import '../../models/course_model.dart';
import '../../models/attendance_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/r2_profile_avatar.dart';
import '../../widgets/role_badge_pill.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  @visibleForTesting
  Future<void> saveAttendanceForTest({
    required CampusProvider campus,
    required CourseModel course,
    required UserModel user,
  }) {
    return _saveAttendance(campus: campus, course: course, user: user);
  }

  @visibleForTesting
  Widget buildStudentCardForTest({
    required StudentAttendanceEntry student,
    required double? percentage,
  }) {
    return _buildStudentCard(
      student: student,
      percentage: percentage,
      onStatusChanged: (_) {},
    );
  }

  @visibleForTesting
  void selectAttendanceCourseForTest(String courseId) {
    _selectedSemester = '6th Semester';
    _selectedCourseId = courseId;
    if (mounted) setState(() {});
  }

  static const Color _primary = Color(0xFF087A4B);
  static const Color _darkGreen = Color(0xFF075B3A);
  static const Color _background = Color(0xFFF5F8F6);
  static const Color _textDark = Color(0xFF17231D);
  static const Color _textMuted = Color(0xFF718078);

  String? _selectedCourseId;
  String? _selectedSemester;
  DateTime _selectedDate = DateTime.now();

  bool _isSaving = false;
  bool _alreadySavedForSelectedDate = false;
  bool _checkingSavedState = false;
  String? _savedStateKey;

  String _selectedDateKey() =>
      '${_selectedDate.year.toString().padLeft(4, '0')}-'
      '${_selectedDate.month.toString().padLeft(2, '0')}-'
      '${_selectedDate.day.toString().padLeft(2, '0')}';

  void _scheduleSavedStateCheck(
    CampusProvider campus,
    CourseModel? selectedCourse,
    bool isManager,
    String recordedBy,
  ) {
    if (!isManager || selectedCourse == null) {
      return;
    }
    final key = '${recordedBy}_${selectedCourse.id}_${_selectedDateKey()}';
    if (_savedStateKey == key) return;
    _savedStateKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      setState(() {
        _checkingSavedState = true;
        _alreadySavedForSelectedDate = false;
      });
      try {
        final exists = await campus.hasAttendanceForCourseDate(
          courseId: selectedCourse.id,
          date: _selectedDateKey(),
          recordedBy: recordedBy,
        );
        if (!mounted || _savedStateKey != key) return;
        setState(() {
          _alreadySavedForSelectedDate = exists;
          _checkingSavedState = false;
        });
      } catch (_) {
        if (!mounted || _savedStateKey != key) return;
        setState(() => _checkingSavedState = false);
      }
    });
  }

  String? _academicWatchKey;
  String? _rosterWatchKey;

  // Schedule provider listeners after the current build completes.
  // This avoids notifying listeners directly during build().
  void _scheduleProviderUpdates({
    required CampusProvider campus,
    required UserModel user,
    required CourseModel? selectedCourse,
    required bool isManager,
  }) {
    final academicKey = '${user.uid}_${user.role.name}';

    final dateKey = '${_selectedDate.year.toString().padLeft(4, '0')}-'
        '${_selectedDate.month.toString().padLeft(2, '0')}-'
        '${_selectedDate.day.toString().padLeft(2, '0')}';

    final rosterKey = isManager
        ? '${user.uid}_${selectedCourse?.id ?? 'no_course'}_$dateKey'
        : '';

    final shouldWatchAcademic = _academicWatchKey != academicKey;
    final shouldWatchRoster = isManager && _rosterWatchKey != rosterKey;

    if (!shouldWatchAcademic && !shouldWatchRoster) return;

    if (shouldWatchAcademic) {
      _academicWatchKey = academicKey;
    }

    if (shouldWatchRoster) {
      _rosterWatchKey = rosterKey;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (shouldWatchAcademic) {
        campus.watchAcademicRecordsForUser(user);
      }

      if (shouldWatchRoster) {
        campus.watchStudentRoster(user, selectedCourse, _selectedDate);
      }
    });
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: 'Select Attendance Date',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: _primary,
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: _textDark,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
        );
      });
    }
  }

  final List<String> _attendanceSemesters = [
    '1st Semester',
    '2nd Semester',
    '3rd Semester',
    '4th Semester',
    '5th Semester',
    '6th Semester',
    '7th Semester',
    '8th Semester',
  ];

  String _normalizeSemester(String value) {
    return value.toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '',
        );
  }

  List<CourseModel> _getSemesterCourses(
    List<CourseModel> courses,
  ) {
    if (_selectedSemester == null) return [];

    final selected = _normalizeSemester(_selectedSemester!);

    return courses.where((course) {
      return _normalizeSemester(course.semester) == selected;
    }).toList();
  }

  List<CourseModel> _getAvailableCourses(
    CampusProvider campus,
    UserModel user,
  ) {
    final isTeacher = user.role == UserRole.teacher;
    final isProgramCoordinator = user.role == UserRole.programCoordinator;
    final isSuperAdmin = user.role == UserRole.superAdmin;

    if (isTeacher) {
      return campus.courses.where((course) {
        return course.teacherUid == user.uid;
      }).toList();
    }

    if (isProgramCoordinator) {
      final isCse = ['cse', 'bsc in cse'].contains(
        user.department.trim().toLowerCase(),
      );
      return campus.courses.where((course) {
        final courseDepartment = course.department.trim().toLowerCase();
        return isCse
            ? ['cse', 'bsc in cse'].contains(courseDepartment)
            : courseDepartment == user.department.trim().toLowerCase();
      }).toList();
    }

    if (isSuperAdmin) {
      return List<CourseModel>.from(campus.courses);
    }

    return [];
  }

  CourseModel? _getSelectedCourse(List<CourseModel> courses) {
    for (final course in courses) {
      if (course.id == _selectedCourseId) {
        return course;
      }
    }

    return courses.isNotEmpty ? courses.first : null;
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

    final isTeacher = user.role == UserRole.teacher;
    final isProgramCoordinator = user.role == UserRole.programCoordinator;
    final isSuperAdmin = user.role == UserRole.superAdmin;

    final isManager = isTeacher || isProgramCoordinator || isSuperAdmin;

    final allAvailableCourses = _getAvailableCourses(campus, user);

    final availableCourses = isTeacher
        ? _getSemesterCourses(allAvailableCourses)
        : allAvailableCourses;

    final selectedCourse = _getSelectedCourse(availableCourses);

    // Keep the selected course ID synchronized.
    if (selectedCourse != null && _selectedCourseId != selectedCourse.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedCourseId != selectedCourse.id) {
          setState(() {
            _selectedCourseId = selectedCourse.id;
          });
        }
      });
    }

    _scheduleProviderUpdates(
      campus: campus,
      user: user,
      selectedCourse: selectedCourse,
      isManager: isManager,
    );

    final roster = campus.studentRoster;

    final presentCount = roster.where((s) => s.status == 'Present').length;
    final absentCount = roster.where((s) => s.status == 'Absent').length;
    final lateCount = roster.where((s) => s.status == 'Late').length;
    final cancelledCount = roster.where((s) => s.status == 'Cancelled').length;
    final unmarkedCount = roster.where((s) => !s.isMarked).length;

    final overallPct = _getOverallPercentage(campus);

    _scheduleSavedStateCheck(campus, selectedCourse, isManager, user.uid);

    final canSave = isManager &&
        selectedCourse != null &&
        roster.isNotEmpty &&
        unmarkedCount == 0 &&
        !_isSaving &&
        !_alreadySavedForSelectedDate &&
        !_checkingSavedState;

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Attendance',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: _textDark,
              ),
            ),
            Text(
              'Track your academic presence',
              style: TextStyle(
                fontSize: 11,
                color: _textMuted,
                fontWeight: FontWeight.w500,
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
        color: _primary,
        onRefresh: () async {
          _academicWatchKey = null;
          _rosterWatchKey = null;

          _scheduleProviderUpdates(
            campus: campus,
            user: user,
            selectedCourse: selectedCourse,
            isManager: isManager,
          );

          await Future<void>.delayed(
            const Duration(milliseconds: 500),
          );
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isManager) ...[
                _buildManagerSummary(
                  total: roster.length,
                  present: presentCount,
                  absent: absentCount,
                  late: lateCount,
                  cancelled: cancelledCount,
                  unmarked: unmarkedCount,
                ),
                const SizedBox(height: 24),
                _buildSectionHeading(
                  'Attendance Management',
                  'Manage your assigned class attendance',
                  icon: Icons.fact_check_outlined,
                ),
                const SizedBox(height: 14),
                if (isTeacher) ...[
                  _buildSemesterSelector(),
                  const SizedBox(height: 12),
                ],
                _buildCourseSelector(
                  availableCourses,
                  selectedCourse,
                ),
                const SizedBox(height: 12),
                _buildDateSelector(),
                const SizedBox(height: 22),
                _buildRosterHeading(roster.length),
                const SizedBox(height: 12),
                if (selectedCourse == null)
                  _buildEmptyState(
                    icon: Icons.menu_book_outlined,
                    title: 'No course available',
                    message: 'There is no course assigned to your account.',
                  )
                else if (roster.isEmpty)
                  _buildEmptyState(
                    icon: Icons.people_outline,
                    title: 'No approved students',
                    message: 'Approved course enrollments will appear here.',
                  )
                else ...[
                  _buildStudentList(campus),
                  const SizedBox(height: 16),
                  _buildSaveButton(
                    campus: campus,
                    course: selectedCourse,
                    user: user,
                    canSave: canSave,
                    unmarkedCount: unmarkedCount,
                  ),
                ],
              ] else ...[
                _buildStudentOverallCard(overallPct, campus),
                const SizedBox(height: 24),
                _buildSectionHeading(
                  'Course Breakdown',
                  'Your attendance in each course',
                  icon: Icons.menu_book_outlined,
                ),
                const SizedBox(height: 14),
                if (campus.attendance.isEmpty)
                  _buildEmptyState(
                    icon: Icons.event_note_outlined,
                    title: 'No attendance records',
                    message:
                        'Your attendance records will appear here after your classes.',
                  )
                else
                  ...campus.attendance.map(
                    _buildCourseAttendanceCard,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  double _getOverallPercentage(CampusProvider campus) {
    int total = 0;
    int attended = 0;

    for (final item in campus.attendance) {
      total += item.totalClasses;
      attended += item.attendedClasses;
    }

    if (total == 0) return 0;

    return (attended / total) * 100;
  }

  // ------------------------------------------------------------
  // MANAGER SUMMARY
  // ------------------------------------------------------------

  Widget _buildManagerSummary({
    required int total,
    required int present,
    required int absent,
    required int late,
    required int cancelled,
    required int unmarked,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_darkGreen, _primary, Color(0xFF159765)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: _primary.withValues(alpha: 0.20),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Class Overview',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Current attendance session',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.groups_rounded,
                  color: Colors.white,
                  size: 25,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$total',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 38,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 8, bottom: 4),
                child: Text(
                  'Total Students',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              _summaryItem(
                'Present',
                present,
                const Color(0xFFB7F7D3),
              ),
              _summaryItem(
                'Absent',
                absent,
                const Color(0xFFFFC5C5),
              ),
              _summaryItem(
                'Late',
                late,
                const Color(0xFFFFE1A6),
              ),
              _summaryItem(
                'Cancelled',
                cancelled,
                const Color(0xFFCBD5E1),
              ),
              _summaryItem(
                'Pending',
                unmarked,
                const Color(0xFFE5E7EB),
              ),
            ],
          ),
          const SizedBox(height: 18),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: total == 0
                  ? 0
                  : (present + absent + late + cancelled) / total,
              minHeight: 7,
              backgroundColor: Colors.white.withValues(alpha: 0.20),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            total == 0
                ? 'No students available'
                : '${((present + absent + late + cancelled) / total * 100).toStringAsFixed(0)}% attendance marked',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(String label, int value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            style: TextStyle(
              color: color,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // STUDENT OVERALL SUMMARY
  // ------------------------------------------------------------

  Widget _buildStudentOverallCard(
    double percentage,
    CampusProvider campus,
  ) {
    final isSafe = percentage >= 75;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_darkGreen, _primary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: _primary.withValues(alpha: 0.18),
            blurRadius: 18,
            offset: const Offset(0, 8),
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
                  'Overall Attendance',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${percentage.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isSafe ? 'Good Standing' : 'Attendance Warning',
                    style: TextStyle(
                      color: isSafe
                          ? const Color(0xFFB7F7D3)
                          : const Color(0xFFFFD0D0),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 108,
            height: 108,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 100,
                  height: 100,
                  child: CircularProgressIndicator(
                    value: (percentage / 100).clamp(0.0, 1.0),
                    strokeWidth: 9,
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFFB7F7D3),
                    ),
                    strokeCap: StrokeCap.round,
                  ),
                ),
                const Icon(
                  Icons.school_rounded,
                  color: Colors.white,
                  size: 34,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // SECTION HEADINGS
  // ------------------------------------------------------------

  Widget _buildSectionHeading(
    String title,
    String subtitle, {
    required IconData icon,
  }) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0xFFE6F4EC),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: _primary, size: 21),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: _textDark,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  color: _textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSemesterSelector() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5ECE7)),
      ),
      child: DropdownButtonFormField<String>(
        initialValue: _selectedSemester,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Select Semester',
          prefixIcon: Icon(
            Icons.school_outlined,
            color: _primary,
          ),
          border: InputBorder.none,
        ),
        hint: const Text('Choose a semester'),
        items: _attendanceSemesters.map((semester) {
          return DropdownMenuItem<String>(
            value: semester,
            child: Text(
              semester,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        }).toList(),
        onChanged: (semester) {
          if (semester == null) return;

          setState(() {
            _selectedSemester = semester;
            _selectedCourseId = null;
            _rosterWatchKey = null;
          });
        },
      ),
    );
  }
  // ------------------------------------------------------------
  // COURSE SELECTOR
  // ------------------------------------------------------------

  Widget _buildCourseSelector(
    List<CourseModel> courses,
    CourseModel? selectedCourse,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5ECE7)),
      ),
      child: DropdownButtonFormField<String>(
        initialValue: selectedCourse?.id,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Select Course',
          prefixIcon: Icon(
            Icons.menu_book_rounded,
            color: _primary,
          ),
          border: InputBorder.none,
        ),
        hint: const Text('Choose a course'),
        items: courses.map((course) {
          return DropdownMenuItem<String>(
            value: course.id,
            child: Text(
              '${course.code} - ${course.title}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        }).toList(),
        onChanged: courses.isEmpty
            ? null
            : (id) {
                if (id == null) return;

                setState(() {
                  _selectedCourseId = id;
                  _rosterWatchKey = null;
                });
              },
      ),
    );
  }

  // ------------------------------------------------------------
  // DATE SELECTOR
  // ------------------------------------------------------------

  Widget _buildDateSelector() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: _pickDate,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 15,
            vertical: 15,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE5ECE7)),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.calendar_month_rounded,
                color: _primary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Attendance Date',
                      style: TextStyle(
                        color: _textMuted,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _formatDate(_selectedDate),
                      style: const TextStyle(
                        color: _textDark,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: _textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // STUDENT ROSTER
  // ------------------------------------------------------------

  Widget _buildRosterHeading(int count) {
    return Row(
      children: [
        const Expanded(
          child: Text(
            'Student Roster',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: _textDark,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 11,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFE6F4EC),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '$count Students',
            style: const TextStyle(
              color: _primary,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStudentList(CampusProvider campus) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: campus.studentRoster.length,
      separatorBuilder: (_, __) => const SizedBox(height: 11),
      itemBuilder: (context, index) {
        final student = campus.studentRoster[index];

        final percentage = campus.getRosterAttendancePercentage(student);

        return _buildStudentCard(
          student: student,
          percentage: percentage,
          onStatusChanged: (status) {
            campus.setRosterAttendanceStatus(index, status);
          },
        );
      },
    );
  }

  Widget _buildStudentCard({
    required StudentAttendanceEntry student,
    required double? percentage,
    required ValueChanged<String> onStatusChanged,
  }) {
    final statusColor = _statusColor(student.status);
    final hasPercentage = percentage != null;
    final percentageValue = percentage ?? 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: student.isMarked
              ? statusColor.withValues(alpha: 0.22)
              : const Color(0xFFE5ECE7),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildStudentAvatar(student),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.studentName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _textDark,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'ID: ${student.studentId}',
                      style: const TextStyle(
                        color: _textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (student.rollNumber.isNotEmpty &&
                        student.rollNumber != student.studentId) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Roll: ${student.rollNumber}',
                        style: const TextStyle(
                          color: _textMuted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    hasPercentage
                        ? '${percentageValue.toStringAsFixed(1)}%'
                        : '--',
                    style: TextStyle(
                      color: !hasPercentage
                          ? _textMuted
                          : percentageValue >= 75
                              ? _primary
                              : const Color(0xFFDC5555),
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    hasPercentage ? 'Attendance' : 'No records',
                    style: const TextStyle(
                      color: _textMuted,
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 13),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value:
                  hasPercentage ? (percentageValue / 100).clamp(0.0, 1.0) : 0,
              minHeight: 5,
              backgroundColor: const Color(0xFFEDF1EE),
              valueColor: AlwaysStoppedAnimation<Color>(
                !hasPercentage
                    ? _textMuted
                    : percentageValue >= 75
                        ? _primary
                        : const Color(0xFFE58A4B),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Mark Attendance',
            style: TextStyle(
              color: _textMuted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _statusButton(
                label: 'Present',
                icon: Icons.check_circle_outline,
                value: 'Present',
                current: student.status,
                color: const Color(0xFF159765),
                onSelected: onStatusChanged,
              ),
              const SizedBox(width: 6),
              _statusButton(
                label: 'Absent',
                icon: Icons.cancel_outlined,
                value: 'Absent',
                current: student.status,
                color: const Color(0xFFDC5555),
                onSelected: onStatusChanged,
              ),
              const SizedBox(width: 6),
              _statusButton(
                label: 'Late',
                icon: Icons.access_time_rounded,
                value: 'Late',
                current: student.status,
                color: const Color(0xFFD18A27),
                onSelected: onStatusChanged,
              ),
              const SizedBox(width: 6),
              _statusButton(
                label: 'Cancelled',
                icon: Icons.event_busy_outlined,
                value: 'Cancelled',
                current: student.status,
                color: const Color(0xFF64748B),
                onSelected: onStatusChanged,
              ),
            ],
          ),
          if (!student.isMarked) ...[
            const SizedBox(height: 9),
            const Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 13,
                  color: Color(0xFFD18A27),
                ),
                SizedBox(width: 5),
                Text(
                  'Attendance not marked',
                  style: TextStyle(
                    color: Color(0xFFD18A27),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStudentAvatar(StudentAttendanceEntry student) {
    return Container(
      width: 52,
      height: 52,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: const Color(0xFFDCECE2),
          width: 1.5,
        ),
      ),
      child: R2ProfileAvatar(
        photoPath: student.photoUrl,
        name: student.studentName,
        radius: 23,
      ),
    );
  }

  Widget _statusButton({
    required String label,
    required IconData icon,
    required String value,
    required String current,
    required Color color,
    required ValueChanged<String> onSelected,
  }) {
    final selected = current == value;

    return Expanded(
      child: Material(
        color:
            selected ? color.withValues(alpha: 0.12) : const Color(0xFFF7F9F7),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: () => onSelected(value),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 3,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected
                    ? color.withValues(alpha: 0.65)
                    : const Color(0xFFE8EDE9),
                width: selected ? 1.3 : 1,
              ),
            ),
            child: Column(
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: selected ? color : _textMuted,
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'Present':
        return const Color(0xFF159765);
      case 'Absent':
        return const Color(0xFFDC5555);
      case 'Late':
        return const Color(0xFFD18A27);
      default:
        return const Color(0xFF89958D);
    }
  }

  // ------------------------------------------------------------
  // SAVE ATTENDANCE
  // ------------------------------------------------------------

  Widget _buildSaveButton({
    required CampusProvider campus,
    required CourseModel course,
    required UserModel user,
    required bool canSave,
    required int unmarkedCount,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unmarkedCount > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '$unmarkedCount student(s) still need attendance status.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFD18A27),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        SizedBox(
          height: 52,
          child: ElevatedButton.icon(
            onPressed: canSave
                ? () => _saveAttendance(
                      campus: campus,
                      course: course,
                      user: user,
                    )
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: _primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: const Color(0xFFD9E2DC),
              disabledForegroundColor: const Color(0xFF829087),
              elevation: canSave ? 2 : 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            icon: _isSaving
                ? const SizedBox(
                    width: 19,
                    height: 19,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(_alreadySavedForSelectedDate
                    ? Icons.check_circle_rounded
                    : Icons.save_rounded),
            label: Text(
              _isSaving
                  ? 'Saving Attendance...'
                  : _alreadySavedForSelectedDate
                      ? 'Attendance Saved'
                      : _checkingSavedState
                          ? 'Checking...'
                          : 'Save Attendance',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _saveAttendance({
    required CampusProvider campus,
    required CourseModel course,
    required UserModel user,
  }) async {
    if (_isSaving) return;

    if (user.role == UserRole.teacher && course.teacherUid != user.uid) {
      _showMessage('You can only take attendance for your assigned course.');
      return;
    }

    if (campus.studentRoster.any((student) => !student.isMarked)) {
      _showMessage('Please mark attendance for every student.');
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final matchingRoutines = campus.getRoutinesForUser(user).where(
            (item) =>
                (item.courseId.isNotEmpty && item.courseId == course.id) ||
                item.courseCode.trim().toUpperCase() ==
                    course.code.trim().toUpperCase(),
          );
      final teacherName = matchingRoutines.isNotEmpty
          ? matchingRoutines.first.teacher.trim()
          : '';

      final gradeMarksSynced = await campus.submitRosterAttendance(
        courseId: course.id,
        courseCode: course.code,
        department: course.department,
        semester: course.semester,
        recordedBy: user.uid,
        teacherName: teacherName,
        attendanceDate: _selectedDate,
      );

      if (!mounted) return;

      if (mounted) {
        setState(() {
          _alreadySavedForSelectedDate = true;
          _savedStateKey = '${user.uid}_${course.id}_${_selectedDateKey()}';
        });
      }
      _showMessage(gradeMarksSynced
          ? 'Attendance saved and Grade Management marks updated.'
          : 'Attendance saved, but Grade Management sync failed. Please retry after checking the connection.');
    } catch (error) {
      if (!mounted) return;

      final message = error.toString().replaceFirst('Exception: ', '').trim();
      if (message.contains('already been saved')) {
        if (mounted) {
          setState(() {
            _alreadySavedForSelectedDate = true;
            _savedStateKey = '${user.uid}_${course.id}_${_selectedDateKey()}';
          });
        }
        _showMessage(message);
      } else if (message
          .startsWith('Attendance saved, but grade management sync failed')) {
        // Attendance was persisted but sync failed - mark as saved to prevent duplicate.
        if (mounted) {
          setState(() {
            _alreadySavedForSelectedDate = true;
            _savedStateKey = '${user.uid}_${course.id}_${_selectedDateKey()}';
          });
        }
        _showMessage(message);
      } else {
        _showMessage('Attendance save failed: $message');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  // ------------------------------------------------------------
  // COURSE ATTENDANCE BREAKDOWN
  // ------------------------------------------------------------

  Widget _buildCourseAttendanceCard(CourseAttendance course) {
    final percentage = course.percentage;
    final isSafe = percentage >= 75;

    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5ECE7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 9,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFE6F4EC),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.menu_book_rounded,
                  color: _primary,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      normalizeCourseCode(course.courseCode),
                      style: const TextStyle(
                        color: _primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      course.courseName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _textDark,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${percentage.toStringAsFixed(1)}%',
                style: TextStyle(
                  color: isSafe ? _primary : const Color(0xFFDC5555),
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: course.totalClasses > 0
                  ? (course.attendedClasses / course.totalClasses)
                      .clamp(0.0, 1.0)
                  : 0,
              minHeight: 8,
              backgroundColor: const Color(0xFFEDF1EE),
              valueColor: AlwaysStoppedAnimation<Color>(
                isSafe ? const Color(0xFF159765) : const Color(0xFFE58A4B),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.person_outline_rounded,
                size: 15,
                color: _textMuted,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  course.teacherName.isNotEmpty
                      ? course.teacherName
                      : 'Instructor not available',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _textMuted,
                    fontSize: 11,
                  ),
                ),
              ),
              Text(
                '${course.attendedClasses}/${course.totalClasses} classes',
                style: const TextStyle(
                  color: _textDark,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (course.history.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(height: 1, color: Color(0xFFEDF1EE)),
            const SizedBox(height: 12),
            const Text(
              'Recent Sessions',
              style: TextStyle(
                color: _textDark,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: course.history.take(8).map((history) {
                final status = history.status.toLowerCase();
                final isCancelled = status == 'cancelled';
                final isPresent = status == 'present' || status == 'late';

                final color = isCancelled
                    ? const Color(0xFF64748B)
                    : status == 'late'
                        ? const Color(0xFFD18A27)
                        : isPresent
                            ? _primary
                            : const Color(0xFFDC5555);

                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: color.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isCancelled
                            ? Icons.event_busy_outlined
                            : status == 'late'
                                ? Icons.access_time_rounded
                                : isPresent
                                    ? Icons.check_circle_outline
                                    : Icons.cancel_outlined,
                        color: color,
                        size: 12,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${history.date}: ${history.status}',
                        style: TextStyle(
                          color: color,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // EMPTY STATE
  // ------------------------------------------------------------

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String message,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: 22,
        vertical: 30,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5ECE7)),
      ),
      child: Column(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: const BoxDecoration(
              color: Color(0xFFE6F4EC),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: _primary, size: 29),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _textDark,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _textMuted,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
