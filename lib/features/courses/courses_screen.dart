import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/course_code.dart';
import '../../models/course_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/role_badge_pill.dart';
import '../../utils/app_colors.dart';
import 'course_details_screen.dart';

class CoursesScreen extends StatelessWidget {
  const CoursesScreen({super.key});
  String normalizeDepartment(String value) {
    final normalized = value.trim().toLowerCase();

    if (normalized == 'cse' || normalized == 'bsc in cse') {
      return 'BSc in CSE';
    }

    return value.trim();
  }

  void _showCourseDetails(BuildContext context, CourseModel course) {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CourseDetailsScreen(
          course: course,
          currentUser: user,
        ),
      ),
    );
  }

  Widget _buildStudentEnrollmentAction(
    BuildContext context,
    UserModel user,
    CourseModel course,
  ) {
    final enrollmentId = '${course.id}_${user.uid}'.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '_',
    );

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection(AppConstants.colCourseEnrollments)
          .doc(enrollmentId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          );
        }

        if (snapshot.hasError) {
          debugPrint('ENROLLMENT STATUS ERROR: ${snapshot.error}');

          return const Text(
            'Unavailable',
            style: TextStyle(fontSize: 10, color: Colors.red),
          );
        }

        final data = snapshot.data?.data();

        if (data != null) {
          final status = (data['status'] ?? 'pending').toString();

          final color = status == 'approved'
              ? Colors.green
              : status == 'rejected'
                  ? Colors.red
                  : Colors.orange;

          final label = status == 'approved'
              ? 'Enrolled'
              : status == 'rejected'
                  ? 'Rejected'
                  : 'Pending';

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                status == 'approved'
                    ? Icons.check_circle
                    : status == 'rejected'
                        ? Icons.cancel
                        : Icons.hourglass_top,
                color: color,
                size: 20,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          );
        }

        return OutlinedButton(
          onPressed: () async {
            try {
              await context.read<CampusProvider>().requestCourseEnrollment(
                    student: user,
                    course: course,
                  );

              if (!context.mounted) return;

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Enrollment request submitted.'),
                  backgroundColor: Colors.green,
                ),
              );
            } catch (error) {
              if (!context.mounted) return;

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(error.toString()),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            minimumSize: const Size(0, 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text(
            'Request',
            style: TextStyle(fontSize: 11),
          ),
        );
      },
    );
  }

  Widget _buildPendingEnrollmentRequests(
    BuildContext context,
    UserModel user,
  ) {
    return _PendingEnrollmentList(reviewer: user);
  }

  Future<void> _showCreateCourseDialog(
    BuildContext context,
    UserModel user,
  ) async {
    final isSuperAdmin = user.role == UserRole.superAdmin;
    final isProgramCoordinator = user.role == UserRole.programCoordinator;

    if (!isSuperAdmin && !isProgramCoordinator) return;

    final formKey = GlobalKey<FormState>();
    final code = TextEditingController();
    final title = TextEditingController();
    final credits = TextEditingController(text: '3');
    final syllabus = TextEditingController();

    String selectedDepartment =
        AppConstants.departments.contains(user.department)
            ? user.department
            : AppConstants.departments.first;

    String selectedSemester = AppConstants.semesters.contains(user.semester)
        ? user.semester
        : AppConstants.semesters.first;

    bool isSaving = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              return AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                title: const Row(
                  children: [
                    Icon(
                      Icons.add_circle_outline,
                      color: AppColors.primaryBlue,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Add Academic Course',
                        style: TextStyle(fontSize: 18),
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: double.maxFinite,
                  child: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isSuperAdmin) ...[
                            DropdownButtonFormField<String>(
                              initialValue: selectedDepartment,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Department',
                                prefixIcon: Icon(
                                  Icons.account_balance_outlined,
                                ),
                                border: OutlineInputBorder(),
                              ),
                              items: AppConstants.departments.map((dept) {
                                return DropdownMenuItem<String>(
                                  value: dept,
                                  child: Text(
                                    dept,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }).toList(),
                              onChanged: isSaving
                                  ? null
                                  : (value) {
                                      if (value != null) {
                                        setDialogState(() {
                                          selectedDepartment = value;
                                        });
                                      }
                                    },
                            ),
                          ] else ...[
                            TextFormField(
                              initialValue: user.department,
                              readOnly: true,
                              decoration: const InputDecoration(
                                labelText: 'Department',
                                prefixIcon: Icon(
                                  Icons.account_balance_outlined,
                                ),
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            initialValue: selectedSemester,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Semester',
                              prefixIcon: Icon(
                                Icons.calendar_month_outlined,
                              ),
                              border: OutlineInputBorder(),
                            ),
                            items: AppConstants.semesters.map((semester) {
                              return DropdownMenuItem<String>(
                                value: semester,
                                child: Text(semester),
                              );
                            }).toList(),
                            onChanged: isSaving
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setDialogState(() {
                                        selectedSemester = value;
                                      });
                                    }
                                  },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: code,
                            enabled: !isSaving,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Course Code',
                              prefixIcon: Icon(Icons.tag),
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              return value == null || value.trim().isEmpty
                                  ? 'Course code is required'
                                  : null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: title,
                            enabled: !isSaving,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Course Title',
                              prefixIcon: Icon(Icons.menu_book_outlined),
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              return value == null || value.trim().isEmpty
                                  ? 'Course title is required'
                                  : null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: credits,
                            enabled: !isSaving,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Credits',
                              prefixIcon: Icon(Icons.school_outlined),
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              final number = int.tryParse(value ?? '');
                              return number == null || number < 1 || number > 6
                                  ? 'Enter 1-6 credits'
                                  : null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: syllabus,
                            enabled: !isSaving,
                            maxLines: 3,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Syllabus Summary',
                              alignLabelWithHint: true,
                              prefixIcon: Icon(Icons.description_outlined),
                              border: OutlineInputBorder(),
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

                            setDialogState(() {
                              isSaving = true;
                            });

                            try {
                              final coursesRef = FirebaseFirestore.instance
                                  .collection(AppConstants.colCourses);
                              final normalizedCode =
                                  code.text.trim().toUpperCase();
                              final department = isSuperAdmin
                                  ? selectedDepartment
                                  : user.department;

                              // Duplicate guard: one code per department and
                              // semester. Querying a single field avoids a
                              // composite index requirement; the remaining
                              // fields are checked locally.
                              final existing = await coursesRef
                                  .where('code', isEqualTo: normalizedCode)
                                  .get();
                              final duplicate = existing.docs.any((doc) {
                                final data = doc.data();
                                return (data['department'] ?? '')
                                            .toString()
                                            .trim()
                                            .toLowerCase() ==
                                        department.trim().toLowerCase() &&
                                    (data['semester'] ?? '')
                                            .toString()
                                            .trim()
                                            .toLowerCase() ==
                                        selectedSemester.trim().toLowerCase();
                              });

                              if (duplicate) {
                                throw Exception(
                                  'A course with code $normalizedCode already '
                                  'exists for $department - $selectedSemester.',
                                );
                              }

                              final docRef = coursesRef.doc();
                              final courseData = {
                                'code': normalizedCode,
                                'title': title.text.trim(),
                                'credits': int.parse(credits.text.trim()),
                                'teacher': '',
                                'teacherUid': '',
                                'department': department,
                                'semester': selectedSemester,
                                'syllabusSummary': syllabus.text.trim(),
                                'colorCategory': 'blue',
                                'isCompleted': false,
                                'createdBy': user.uid,
                                'createdAt': FieldValue.serverTimestamp(),
                              };

                              await docRef.set(courseData);

                              if (!dialogContext.mounted) return;

                              Navigator.of(dialogContext).pop();

                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Course added successfully.',
                                    ),
                                    backgroundColor: Colors.green,
                                  ),
                                );

                                // Redirect to the newly created course using
                                // the exact Firestore document ID.
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => CourseDetailsScreen(
                                      course: CourseModel(
                                        id: docRef.id,
                                        code: normalizedCode,
                                        title: title.text.trim(),
                                        credits: int.parse(credits.text.trim()),
                                        department: department,
                                        teacher: '',
                                        semester: selectedSemester,
                                        colorCategory: 'blue',
                                        syllabusSummary: syllabus.text.trim(),
                                        attendanceRate: 0,
                                        letterGrade: 'Pending',
                                      ),
                                      currentUser: user,
                                    ),
                                  ),
                                );
                              }
                            } catch (error) {
                              if (!dialogContext.mounted) return;

                              setDialogState(() {
                                isSaving = false;
                              });

                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not add course: $error',
                                  ),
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
                            ),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(isSaving ? 'Saving...' : 'Save Course'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      code.dispose();
      title.dispose();
      credits.dispose();
      syllabus.dispose();
    }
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

    final isSuperAdmin = user.role == UserRole.superAdmin;
    final isProgramCoordinator = user.role == UserRole.programCoordinator;
    final canAddCourse = isSuperAdmin || isProgramCoordinator;

    final courses = campus.courses.where((course) {
      if (isSuperAdmin) return true;

      // Teachers can only see courses assigned to their own account.
      if (user.role == UserRole.teacher) {
        return course.teacherUid.trim() == user.uid.trim();
      }

      final courseDepartment = normalizeDepartment(course.department);
      final userDepartment = normalizeDepartment(user.department);

      if (isProgramCoordinator) {
        return courseDepartment == userDepartment;
      }

      return courseDepartment == userDepartment &&
          course.semester.trim() == user.semester.trim();
    }).toList();
    courses.sort((a, b) {
      final departmentCompare = a.department.compareTo(b.department);
      if (departmentCompare != 0) return departmentCompare;
      final semesterCompare = a.semester.compareTo(b.semester);
      if (semesterCompare != 0) return semesterCompare;
      return a.code.compareTo(b.code);
    });

    final totalCredits = courses.fold<int>(
      0,
      (total, course) => total + course.credits,
    );

    final scopeLabel = isSuperAdmin
        ? 'All Departments · All Semesters'
        : isProgramCoordinator
            ? '${user.department} · All Semesters'
            : '${user.department} · ${user.semester}';

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      floatingActionButton: canAddCourse
          ? FloatingActionButton.extended(
              heroTag: 'courses_add_fab',
              onPressed: () => _showCreateCourseDialog(context, user),
              icon: const Icon(Icons.add),
              label: const Text('Add Course'),
            )
          : null,
      appBar: AppBar(
        title: const Text('Academic Courses'),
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
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF173B70),
                    Color(0xFF2563A6),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.auto_stories_rounded,
                        color: Colors.white,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Academic Course Overview',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    scopeLabel,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _OverviewValue(
                        value: '${courses.length}',
                        label: 'Courses',
                      ),
                      const SizedBox(width: 28),
                      _OverviewValue(
                        value: '$totalCredits',
                        label: 'Total Credits',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (canAddCourse) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () => _showCreateCourseDialog(context, user),
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Create a New Academic Course'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primaryBlue,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
            if (canAddCourse) ...[
              const SizedBox(height: 18),
              _PendingEnrollmentCard(
                user: user,
                buildRequests: (context) =>
                    _buildPendingEnrollmentRequests(context, user),
              ),
            ],
            const SizedBox(height: 18),
            if (courses.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 36,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.menu_book_outlined,
                      size: 46,
                      color: Colors.blueGrey.shade300,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No Courses Found',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      canAddCourse
                          ? 'Add a course to get started.'
                          : 'No courses are available for your academic group yet.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              )
            else
              ...courses.map((course) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _showCourseDetails(context, course),
                      child: Container(
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 24,
                              backgroundColor: const Color(0xFFEFF6FF),
                              child: Text(
                                '${course.credits}Cr',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primaryBlue,
                                ),
                              ),
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    course.code,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.primaryBlue,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    course.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    '${course.department} · ${course.semester}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    course.teacher.isEmpty
                                        ? 'Teacher: Not assigned'
                                        : 'Teacher: ${course.teacher}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (user.role == UserRole.student ||
                                user.role == UserRole.cr)
                              SizedBox(
                                width: 78,
                                child: _buildStudentEnrollmentAction(
                                  context,
                                  user,
                                  course,
                                ),
                              )
                            else
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFF94A3B8),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            const SizedBox(height: 70),
          ],
        ),
      ),
    );
  }
}

class _OverviewValue extends StatelessWidget {
  final String value;
  final String label;

  const _OverviewValue({
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 25,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}

class _PendingEnrollmentCard extends StatefulWidget {
  final UserModel user;
  final Widget Function(BuildContext context) buildRequests;

  const _PendingEnrollmentCard({
    required this.user,
    required this.buildRequests,
  });

  @override
  State<_PendingEnrollmentCard> createState() => _PendingEnrollmentCardState();
}

class _PendingEnrollmentCardState extends State<_PendingEnrollmentCard> {
  bool isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(
          color: Color(0xFFE2E8F0),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                isExpanded = !isExpanded;
              });
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(
                    Icons.pending_actions_rounded,
                    color: Color(0xFF2563A6),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pending Enrollment Requests',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Review student course enrollment requests',
                          style: TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    isExpanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: Colors.blueGrey,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            child: isExpanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      12,
                      0,
                      12,
                      12,
                    ),
                    child: widget.buildRequests(context),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Table-like pending enrollment reviewer with row checkboxes, Select All and
/// a validated bulk approval action.
class _PendingEnrollmentList extends StatefulWidget {
  final UserModel reviewer;

  const _PendingEnrollmentList({required this.reviewer});

  @override
  State<_PendingEnrollmentList> createState() => _PendingEnrollmentListState();
}

class _PendingEnrollmentListState extends State<_PendingEnrollmentList> {
  final Set<String> _selected = {};
  bool _working = false;

  Query<Map<String, dynamic>> get _query {
    var query = FirebaseFirestore.instance
        .collection(AppConstants.colCourseEnrollments)
        .where('status', isEqualTo: 'pending');
    if (widget.reviewer.role == UserRole.programCoordinator) {
      query = query.where('department', isEqualTo: widget.reviewer.department);
    }
    return query;
  }

  bool _sameDepartment(String first, String second) {
    String normalize(String value) => value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '')
        .replaceAll('bscin', '');
    return normalize(first) == normalize(second);
  }

  bool _isAuthorized(Map<String, dynamic> data) {
    if (widget.reviewer.role == UserRole.superAdmin) return true;
    return _sameDepartment(
      widget.reviewer.department,
      (data['department'] ?? '').toString(),
    );
  }

  Future<void> _bulkApprove(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> rows) async {
    final ids = _selected.toList();
    if (ids.isEmpty) {
      _message('Select at least one request first.', error: true);
      return;
    }
    setState(() => _working = true);
    try {
      final result =
          await context.read<CampusProvider>().bulkApproveEnrollments(
                reviewer: widget.reviewer,
                enrollmentIds: ids,
              );
      if (!mounted) return;
      setState(() => _selected.clear());
      _message(result.summary, error: result.hasFailures);
      if (result.hasFailures) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Partial approval'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: result.failed.entries
                    .map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('· ${entry.key}: ${entry.value}'),
                      ),
                    )
                    .toList(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      }
    } catch (error) {
      if (mounted) _message('Could not approve requests: $error', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _reviewOne(String id, String status) async {
    setState(() => _working = true);
    try {
      await context.read<CampusProvider>().reviewCourseEnrollment(
            enrollmentId: id,
            status: status,
            reviewedBy: widget.reviewer.uid,
          );
      if (!mounted) return;
      setState(() => _selected.remove(id));
      _message(status == 'approved'
          ? 'Enrollment approved.'
          : 'Enrollment rejected.');
    } catch (error) {
      if (mounted) _message('Could not update request: $error', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _message(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : Colors.green,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _query.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Could not load enrollment requests.',
              style: TextStyle(color: Colors.red),
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final rows = (snapshot.data?.docs ?? [])
            .where((doc) => _isAuthorized(doc.data()))
            .toList()
          ..sort((a, b) {
            final courseCompare =
                (a.data()['courseCode'] ?? '').toString().compareTo(
                      (b.data()['courseCode'] ?? '').toString(),
                    );
            if (courseCompare != 0) return courseCompare;
            return (a.data()['studentId'] ?? '').toString().compareTo(
                  (b.data()['studentId'] ?? '').toString(),
                );
          });

        // Remove selected IDs that are no longer pending.
        final rowIds = rows.map((row) => row.id).toSet();
        _selected.removeWhere((id) => !rowIds.contains(id));

        if (rows.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'No pending enrollment requests.',
              textAlign: TextAlign.center,
            ),
          );
        }

        final allSelected = _selected.length == rows.length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Checkbox(
                    value: allSelected,
                    tristate: true,
                    onChanged: _working
                        ? null
                        : (value) {
                            setState(() {
                              if (value == true) {
                                _selected.addAll(rowIds);
                              } else {
                                _selected.clear();
                              }
                            });
                          },
                  ),
                  Expanded(
                    child: Text(
                      '${_selected.length} of ${rows.length} selected',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _working || _selected.isEmpty
                        ? null
                        : () => _bulkApprove(rows),
                    icon: _working
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.done_all, size: 18),
                    label: const Text('Bulk Approve'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            ...rows.map((doc) {
              final data = doc.data();
              final selected = _selected.contains(doc.id);
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: selected,
                        onChanged: _working
                            ? null
                            : (value) {
                                setState(() {
                                  if (value == true) {
                                    _selected.add(doc.id);
                                  } else {
                                    _selected.remove(doc.id);
                                  }
                                });
                              },
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 8),
                            Text(
                              (data['studentName'] ?? 'Unknown Student')
                                  .toString(),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${data['studentId'] ?? ''} · '
                              '${normalizeCourseCode((data['courseCode'] ?? '').toString())} '
                              '${data['courseTitle'] ?? ''}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            Text(
                              '${data['department'] ?? ''} · '
                              '${data['semester'] ?? ''}',
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.blueGrey,
                              ),
                            ),
                            Wrap(
                              spacing: 4,
                              alignment: WrapAlignment.end,
                              children: [
                                TextButton(
                                  onPressed: _working
                                      ? null
                                      : () => _reviewOne(doc.id, 'rejected'),
                                  child: const Text(
                                    'Reject',
                                    style: TextStyle(
                                      color: Colors.red,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: _working
                                      ? null
                                      : () => _reviewOne(doc.id, 'approved'),
                                  child: const Text(
                                    'Approve',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ],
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
    );
  }
}
