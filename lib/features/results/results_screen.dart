import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/result_model.dart';
import '../../models/component_mark_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/role_badge_pill.dart';
import '../../utils/app_colors.dart';
import '../../core/routes/app_routes.dart';

class ResultsScreen extends StatefulWidget {
  final bool pendingOnly;

  const ResultsScreen({super.key, this.pendingOnly = false});

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  int _selectedSemesterIndex = 0;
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

    final componentMarksByCourse = _groupComponentMarks(campus.componentMarks);
    final allResults = _mergePublishedComponentsIntoResults(
      campus.results,
      componentMarksByCourse,
    );
    final results = widget.pendingOnly
        ? allResults
            .where((semester) =>
                semester.grades.any((grade) => !grade.isFinalized))
            .toList()
        : allResults;
    final canPublish = user.role == UserRole.teacher ||
        user.role == UserRole.programCoordinator ||
        user.role == UserRole.superAdmin;
    final totalCredits =
        results.fold<int>(0, (total, item) => total + item.creditsCompleted);

    final weightedGpa = results.fold<double>(
        0, (total, item) => total + item.gpa * item.creditsCompleted);
    final displayCgpa =
        totalCredits == 0 ? user.cgpa : weightedGpa / totalCredits;

    // Prevent invalid index if the result list changes.
    final safeIndex = results.isEmpty
        ? 0
        : _selectedSemesterIndex.clamp(0, results.length - 1).toInt();

    final currentResult = results.isNotEmpty ? results[safeIndex] : null;
    final pendingCourseCount = results.fold<int>(
      0,
      (total, semester) =>
          total + semester.grades.where((grade) => !grade.isFinalized).length,
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      floatingActionButton: canPublish
          ? FloatingActionButton.extended(
              heroTag: 'results_manage_grades_fab',
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.gradeManagement),
              icon: const Icon(Icons.publish),
              label: const Text('Manage Grades'),
            )
          : null,
      appBar: AppBar(
        title: const Text(
          'Academic Results',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.bold,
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
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Show CGPA only for the normal results view; pending grades are not final.
            if (!widget.pendingOnly)
              _buildCgpaCard(
                cgpa: displayCgpa,
                semesterCount: results.length,
              )
            else
              Card(
                child: ListTile(
                  leading:
                      const Icon(Icons.pending_actions, color: Colors.orange),
                  title: Text('$pendingCourseCount pending course result(s)'),
                  subtitle: const Text('These grades are not finalized yet.'),
                ),
              ),

            const SizedBox(height: 24),

            // SEMESTER SELECTOR
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.pendingOnly
                        ? 'Pending Course Results'
                        : 'Semester Results',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                Text(
                  '${results.length} Records',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            if (results.isNotEmpty) _buildSemesterSelector(results),

            const SizedBox(height: 18),

            if (currentResult != null) ...[
              _buildSemesterSummary(currentResult),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Course-wise Grades',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  Text(
                    '${currentResult.grades.length} Courses',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (currentResult.grades.isEmpty)
                _buildEmptyState(
                  title: 'No Course Grades',
                  subtitle:
                      'Course-wise grades are not available for this semester.',
                )
              else
                ...currentResult.grades.map(
                  (grade) => _buildCourseGradeCard(grade),
                ),
            ] else
              _buildEmptyState(
                title: 'No Results Available',
                subtitle:
                    'Your academic results will appear here when published.',
              ),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Map<String, List<PublishedComponentMark>> _groupComponentMarks(
    List<PublishedComponentMark> marks,
  ) {
    final grouped = <String, List<PublishedComponentMark>>{};
    for (final mark in marks) {
      final key = mark.courseId.trim().isNotEmpty
          ? mark.courseId.trim()
          : mark.courseCode.trim().toUpperCase();
      if (key.isEmpty) continue;
      grouped.putIfAbsent(key, () => []).add(mark);
    }
    return grouped;
  }

  String _courseKeyFromGrade(CourseGrade grade) {
    final code = grade.courseCode.trim().toUpperCase();
    if (code.isNotEmpty) return 'code:$code';
    final title = grade.courseTitle.trim().toUpperCase();
    return title.isEmpty ? '' : 'title:$title';
  }

  String _courseKeyFromMarks(List<PublishedComponentMark> marks) {
    if (marks.isEmpty) return '';
    final code = marks.first.courseCode.trim().toUpperCase();
    if (code.isNotEmpty) return 'code:$code';
    final title = marks.first.courseTitle.trim().toUpperCase();
    return title.isEmpty ? '' : 'title:$title';
  }

  double? _markForComponent(
    Map<String, PublishedComponentMark> byKey,
    String componentKey,
  ) {
    final mark = byKey[componentKey];
    if (mark == null) return null;
    return mark.marks;
  }

  CourseGrade _overlayPublishedComponents(
    CourseGrade grade,
    List<PublishedComponentMark> marks,
  ) {
    if (grade.isFinalized || marks.isEmpty) return grade;
    final byKey = {for (final mark in marks) mark.componentKey: mark};

    return CourseGrade(
      courseCode: grade.courseCode.isNotEmpty
          ? grade.courseCode
          : marks.first.courseCode,
      courseTitle: grade.courseTitle.isNotEmpty
          ? grade.courseTitle
          : marks.first.courseTitle,
      credits: grade.credits,
      letterGrade: '',
      gradePoint: 0,
      attendanceScore:
          _markForComponent(byKey, 'attendance') ?? grade.attendanceScore,
      midtermScore: _markForComponent(byKey, 'midterm') ?? grade.midtermScore,
      finalExamScore: _markForComponent(byKey, 'final') ?? grade.finalExamScore,
      assignmentScore:
          _markForComponent(byKey, 'assignment') ?? grade.assignmentScore,
      classTestScore: _markForComponent(byKey, 'ct') ?? grade.classTestScore,
      presentationScore:
          _markForComponent(byKey, 'presentation') ?? grade.presentationScore,
      totalMarks: 0,
      percentage: 0,
      assessments: grade.assessments,
      status: 'pending',
    );
  }

  CourseGrade _courseGradeFromPublishedComponents(
    List<PublishedComponentMark> marks,
  ) {
    final byKey = {for (final mark in marks) mark.componentKey: mark};
    final first = marks.first;
    return CourseGrade(
      courseCode: first.courseCode,
      courseTitle: first.courseTitle,
      credits: 0,
      letterGrade: '',
      gradePoint: 0,
      attendanceScore: _markForComponent(byKey, 'attendance'),
      midtermScore: _markForComponent(byKey, 'midterm'),
      finalExamScore: _markForComponent(byKey, 'final'),
      assignmentScore: _markForComponent(byKey, 'assignment'),
      classTestScore: _markForComponent(byKey, 'ct'),
      presentationScore: _markForComponent(byKey, 'presentation'),
      totalMarks: 0,
      percentage: 0,
      status: 'pending',
    );
  }

  List<PublishedComponentMark> _matchingComponentMarks(
    CourseGrade grade,
    Map<String, List<PublishedComponentMark>> componentMarksByCourse,
  ) {
    final key = _courseKeyFromGrade(grade);
    if (key.isEmpty) return const [];

    final direct = componentMarksByCourse[key];
    if (direct != null && direct.isNotEmpty) return direct;

    for (final marks in componentMarksByCourse.values) {
      if (marks.isEmpty) continue;
      if (_courseKeyFromMarks(marks) == key) return marks;
    }
    return const [];
  }

  List<SemesterResult> _mergePublishedComponentsIntoResults(
    List<SemesterResult> results,
    Map<String, List<PublishedComponentMark>> componentMarksByCourse,
  ) {
    if (componentMarksByCourse.isEmpty) return results;

    final merged = [
      for (final result in results)
        SemesterResult(semester: result.semester, grades: [...result.grades]),
    ];

    // Overlay published components in place, preserving printed order and all
    // already-present course information. Finalized results are never replaced.
    for (final semester in merged) {
      for (var i = 0; i < semester.grades.length; i++) {
        final grade = semester.grades[i];
        if (grade.isFinalized) continue;
        final marks = _matchingComponentMarks(grade, componentMarksByCourse);
        if (marks.isEmpty) continue;
        semester.grades[i] = _overlayPublishedComponents(grade, marks);
      }
    }

    // Add synthetic pending courses for published components not already in an
    // existing result. No absent component is converted to zero.
    for (final marks in componentMarksByCourse.values) {
      if (marks.isEmpty) continue;
      final synthetic = _courseGradeFromPublishedComponents(marks);
      final key = _courseKeyFromGrade(synthetic);
      if (key.isNotEmpty &&
          merged.any((semester) => semester.grades
              .any((grade) => _courseKeyFromGrade(grade) == key))) {
        continue;
      }

      final first = marks.first;
      final semesterLabel = first.semester.trim().isNotEmpty
          ? first.semester
          : 'Published Components';
      final semesterIndex =
          merged.indexWhere((semester) => semester.semester == semesterLabel);
      if (semesterIndex >= 0) {
        merged[semesterIndex].grades.add(synthetic);
      } else {
        merged.insert(
          0,
          SemesterResult(semester: semesterLabel, grades: [synthetic]),
        );
      }
    }

    return merged;
  }

  Widget _buildCgpaCard({
    required double cgpa,
    required int semesterCount,
  }) {
    return Container(
      padding: const EdgeInsets.all(22),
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
            color: AppColors.primaryBlue.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                Icons.school_outlined,
                color: Colors.white70,
                size: 20,
              ),
              Text(
                'Cumulative GPA (CGPA)',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                cgpa.toStringAsFixed(2),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 42,
                  fontWeight: FontWeight.bold,
                  height: 1,
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 5),
                child: Text(
                  '/ 4.00',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Your cumulative academic performance',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.menu_book_outlined,
                  color: Colors.white,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$semesterCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text(
                        'Semester Records',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.trending_up_rounded,
                  color: Colors.white,
                  size: 25,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // SEMESTER SELECTOR
  // --------------------------------------------------

  Widget _buildSemesterSelector(List results) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: results.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final result = results[index];
          final selected = index == _selectedSemesterIndex;

          return ChoiceChip(
            label: Text(result.semester),
            selected: selected,
            selectedColor: AppColors.primaryBlue,
            backgroundColor: Colors.white,
            showCheckmark: false,
            labelStyle: TextStyle(
              color: selected ? Colors.white : const Color(0xFF475569),
              fontSize: 12,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color:
                    selected ? AppColors.primaryBlue : const Color(0xFFE2E8F0),
              ),
            ),
            onSelected: (value) {
              if (value) {
                setState(() {
                  _selectedSemesterIndex = index;
                });
              }
            },
          );
        },
      ),
    );
  }

  // --------------------------------------------------
  // SEMESTER SUMMARY
  // --------------------------------------------------

  Widget _buildSemesterSummary(dynamic result) {
    return Container(
      padding: const EdgeInsets.all(17),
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Semester Overview',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFBFDBFE),
                  ),
                ),
                child: Text(
                  'SGPA: ${result.gpa.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryBlue,
                  ),
                ),
              ),
              if (result.pendingCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFED7AA)),
                  ),
                  child: Text(
                    '${result.pendingCount} pending',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFC2410C),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            result.semester,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _summaryItem(
                  Icons.credit_score_outlined,
                  '${result.creditsCompleted}',
                  'Credits Completed',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _summaryItem(
                  Icons.menu_book_outlined,
                  '${result.grades.length}',
                  'Courses',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(
    IconData icon,
    String value,
    String label,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF5FAF7),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            color: AppColors.primaryBlue,
            size: 20,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  label,
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 10,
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

  // --------------------------------------------------
  // COURSE GRADE CARD
  // --------------------------------------------------

  Widget _buildCourseGradeCard(CourseGrade grade) {
    final badgeColor = _getGradeColor(grade.letterGrade);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // COURSE HEADER
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                grade.courseCode,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryBlue,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: grade.isFinalized
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  grade.isFinalized ? 'FINALIZED' : 'PENDING',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: grade.isFinalized
                        ? const Color(0xFF166534)
                        : const Color(0xFFC2410C),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: grade.isFinalized
                      ? badgeColor.withValues(alpha: 0.10)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: grade.isFinalized
                        ? badgeColor.withValues(alpha: 0.25)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Text(
                  grade.isFinalized
                      ? '${grade.letterGrade} (${grade.gradePoint.toStringAsFixed(2)})'
                      : 'Not published',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: grade.isFinalized
                        ? badgeColor
                        : const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 9),

          Text(
            grade.courseTitle,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
            ),
          ),

          const SizedBox(height: 7),

          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.credit_score_outlined,
                    size: 15,
                    color: Color(0xFF64748B),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${grade.credits} Credits',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.assessment_outlined,
                    size: 15,
                    color: Color(0xFF64748B),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    grade.isFinalized
                        ? 'Score: ${grade.totalScore.toStringAsFixed(2)}/100'
                        : 'Score: Pending',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 15),

          const Text(
            'Score Breakdown',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xFF334155),
            ),
          ),

          const SizedBox(height: 10),

          LayoutBuilder(
            builder: (context, constraints) {
              const componentSpacing = 8.0;
              final componentWidth =
                  (constraints.maxWidth - componentSpacing) / 2;
              final components = <Widget>[
                _buildScoreItem(
                  'Attendance',
                  _scoreLabel(grade.attendanceScore, 5),
                ),
                _buildScoreItem(
                  'Midterm',
                  _scoreLabel(grade.midtermScore, 30),
                ),
                _buildScoreItem(
                  'Final',
                  _scoreLabel(grade.finalExamScore, 40),
                ),
                _buildScoreItem(
                  'Assignment',
                  _scoreLabel(grade.assignmentScore, 10),
                ),
                _buildScoreItem(
                  'CT',
                  _scoreLabel(grade.classTestScore, 10),
                ),
                _buildScoreItem(
                  'Presentation',
                  _scoreLabel(grade.presentationScore, 5),
                ),
              ];

              return Column(
                children: [
                  for (var row = 0; row < 3; row++) ...[
                    Row(
                      children: [
                        SizedBox(
                          width: componentWidth,
                          child: components[row * 2],
                        ),
                        const SizedBox(width: componentSpacing),
                        SizedBox(
                          width: componentWidth,
                          child: components[row * 2 + 1],
                        ),
                      ],
                    ),
                    if (row < 2) const SizedBox(height: componentSpacing),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // GRADE COLOR
  // --------------------------------------------------

  Color _getGradeColor(String grade) {
    if (grade.startsWith('A')) {
      return const Color(0xFF059669);
    }

    if (grade.startsWith('B')) {
      return const Color(0xFF2563EB);
    }

    if (grade.startsWith('C')) {
      return const Color(0xFFD97706);
    }

    if (grade.startsWith('D')) {
      return const Color(0xFFEA580C);
    }

    return const Color(0xFFDC2626);
  }

  // --------------------------------------------------
  // SCORE ITEM
  // --------------------------------------------------

  String _scoreLabel(double? score, double maxMarks) {
    if (score == null) return 'Pending / $maxMarks';
    final s =
        score % 1 == 0 ? score.toStringAsFixed(0) : score.toStringAsFixed(1);
    final m = maxMarks % 1 == 0
        ? maxMarks.toStringAsFixed(0)
        : maxMarks.toStringAsFixed(1);
    return '$s/$m';
  }

  Widget _buildScoreItem(String label, String value) {
    return Container(
      constraints: const BoxConstraints(
        minWidth: 105,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 9,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFF5FAF7),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: const Color(0xFFF1F5F9),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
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
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 24,
        vertical: 35,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: [
          Container(
            height: 70,
            width: 70,
            decoration: const BoxDecoration(
              color: Color(0xFFEFF6FF),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.school_outlined,
              size: 34,
              color: AppColors.primaryBlue,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}
