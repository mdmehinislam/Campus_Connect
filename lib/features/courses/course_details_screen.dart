import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/course_model.dart';
import '../../models/user_model.dart';
import '../../providers/campus_provider.dart';
import '../../utils/app_colors.dart';

/// Dedicated course details page. It is opened immediately after a course is
/// created and from the course list, so the newly generated Firestore
/// document ID is always the source of truth.
class CourseDetailsScreen extends StatelessWidget {
  final CourseModel course;
  final UserModel currentUser;

  const CourseDetailsScreen({
    super.key,
    required this.course,
    required this.currentUser,
  });

  @override
  Widget build(BuildContext context) {
    final campus = context.watch<CampusProvider>();
    final attendance = campus.attendance
        .where((item) =>
            item.courseCode.trim().toUpperCase() ==
            course.code.trim().toUpperCase())
        .toList();
    final totalClasses =
        attendance.fold<int>(0, (sum, item) => sum + item.totalClasses);
    final attendedClasses =
        attendance.fold<int>(0, (sum, item) => sum + item.attendedClasses);
    final attendanceLabel = totalClasses == 0
        ? 'Not available'
        : '${(attendedClasses * 100 / totalClasses).toStringAsFixed(1)}%';
    final courseGrades = campus.results
        .expand((semester) => semester.grades)
        .where((grade) =>
            grade.courseCode.trim().toUpperCase() ==
                course.code.trim().toUpperCase() &&
            grade.isPublished)
        .toList();
    final averageGpa = courseGrades.isEmpty
        ? null
        : courseGrades.fold<double>(0, (sum, grade) => sum + grade.gradePoint) /
            courseGrades.length;
    final canManage = currentUser.role == UserRole.superAdmin ||
        currentUser.role == UserRole.programCoordinator ||
        (currentUser.role == UserRole.teacher &&
            course.teacherUid.trim() == currentUser.uid.trim());

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      appBar: AppBar(
        title: const Text('Course Details'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF173B70), Color(0xFF2563A6)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    course.code,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    course.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _chip('${course.credits} Credits'),
                      _chip(course.department),
                      _chip(course.semester),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _section(
              title: 'Course Instructor',
              icon: Icons.person_outline,
              child: Text(
                course.teacher.trim().isEmpty
                    ? 'Not assigned yet'
                    : course.teacher,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _section(
              title: 'Syllabus & Scope',
              icon: Icons.description_outlined,
              child: Text(
                course.syllabusSummary.trim().isEmpty
                    ? 'No syllabus summary has been added for this course yet.'
                    : course.syllabusSummary,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.55,
                  color: Color(0xFF475569),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _metric(
                    label: 'Attendance',
                    value: attendanceLabel,
                    color: const Color(0xFF10B981),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _metric(
                    label: 'Average GPA',
                    value: averageGpa == null
                        ? 'Pending'
                        : averageGpa.toStringAsFixed(2),
                    color: AppColors.primaryBlue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Course Information',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _infoRow('Firestore Course ID', course.id),
                  _infoRow('Course Code', course.code),
                  _infoRow('Department', course.department),
                  _infoRow('Semester', course.semester),
                  _infoRow('Credits', '${course.credits}'),
                  _infoRow(
                    'Assigned Teacher',
                    course.teacher.trim().isEmpty
                        ? 'Not assigned'
                        : course.teacher,
                  ),
                  _infoRow(
                    'Access',
                    canManage ? 'Manage this course' : 'View only',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _section({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primaryBlue),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _metric({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF64748B),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
