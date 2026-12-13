import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/course_code.dart';
import '../../models/attendance_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/r2_profile_avatar.dart';

class StudentRecordsScreen extends StatefulWidget {
  const StudentRecordsScreen({super.key});

  @override
  State<StudentRecordsScreen> createState() => _StudentRecordsScreenState();
}

class _StudentRecordsScreenState extends State<StudentRecordsScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final campus = context.watch<CampusProvider>();

    if (user == null ||
        (user.role != UserRole.teacher &&
            user.role != UserRole.programCoordinator &&
            user.role != UserRole.superAdmin)) {
      return const Scaffold(
        body: Center(child: Text('You do not have access to Student Records.')),
      );
    }

    final students = campus.studentRoster.where((student) {
      final query = _search.trim().toLowerCase();
      return query.isEmpty ||
          student.studentName.toLowerCase().contains(query) ||
          student.studentId.toLowerCase().contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Student Records')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              onChanged: (value) => setState(() => _search = value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search student name or ID',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: students.isEmpty
                ? const Center(
                    child: Text('No approved enrolled students found.'),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: students.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final student = students[index];
                      return ListTile(
                        leading: R2ProfileAvatar(
                          photoPath: student.photoUrl,
                          name: student.studentName,
                          radius: 23,
                        ),
                        title: Text(student.studentName),
                        subtitle: Text('Student ID: ${student.studentId}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => _StudentRecordDetails(
                            student: student,
                            viewer: user,
                            assignedCourseCodes: user.role == UserRole.teacher
                                ? campus.courses
                                    .where((course) =>
                                        course.teacherUid == user.uid)
                                    .map((course) => course.code.toUpperCase())
                                    .toSet()
                                : null,
                            assignedCourseIds: user.role == UserRole.teacher
                                ? campus.courses
                                    .where((course) =>
                                        course.teacherUid == user.uid)
                                    .map((course) => course.id)
                                    .toSet()
                                : null,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _StudentRecordDetails extends StatelessWidget {
  const _StudentRecordDetails({
    required this.student,
    required this.viewer,
    required this.assignedCourseCodes,
    required this.assignedCourseIds,
  });

  final StudentAttendanceEntry student;
  final UserModel viewer;
  final Set<String>? assignedCourseCodes;
  final Set<String>? assignedCourseIds;

  @override
  Widget build(BuildContext context) {
    Query<Map<String, dynamic>> attendanceQuery = FirebaseFirestore.instance
        .collection('attendance')
        .where('studentId', isEqualTo: student.studentId);
    Query<Map<String, dynamic>> resultsQuery = FirebaseFirestore.instance
        .collection('results')
        .where('studentId', isEqualTo: student.studentId);
    if (viewer.role == UserRole.teacher) {
      final courseIds = (assignedCourseIds ?? {}).toList();
      final isCse = ['cse', 'bsc in cse'].contains(
        viewer.department.trim().toLowerCase(),
      );
      attendanceQuery = isCse
          ? attendanceQuery.where('department',
              whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
          : attendanceQuery.where('department', isEqualTo: viewer.department);
      resultsQuery = courseIds.isNotEmpty && courseIds.length <= 30
          ? resultsQuery.where('courseId', whereIn: courseIds)
          : resultsQuery.where('courseId', isEqualTo: '__no_assigned_course__');
    } else if (viewer.role == UserRole.programCoordinator) {
      final isCse = ['cse', 'bsc in cse'].contains(
        viewer.department.trim().toLowerCase(),
      );
      attendanceQuery = isCse
          ? attendanceQuery.where('department',
              whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
          : attendanceQuery.where('department', isEqualTo: viewer.department);
      resultsQuery = isCse
          ? resultsQuery.where('department',
              whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
          : resultsQuery.where('department', isEqualTo: viewer.department);
    } else if (viewer.role != UserRole.superAdmin) {
      attendanceQuery = attendanceQuery.where(
        'department',
        isEqualTo: viewer.department,
      );
      resultsQuery = resultsQuery.where(
        'department',
        isEqualTo: viewer.department,
      );
    }
    final attendance = attendanceQuery.snapshots();
    final results = resultsQuery.snapshots();

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.78,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                R2ProfileAvatar(
                  photoPath: student.photoUrl,
                  name: student.studentName,
                  radius: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(student.studentName,
                          style: Theme.of(context).textTheme.titleMedium),
                      Text('ID: ${student.studentId}'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Attendance', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: attendance,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('Attendance records could not be loaded.');
                }
                if (!snapshot.hasData) {
                  return const LinearProgressIndicator();
                }
                final rows = snapshot.data!.docs.where((doc) {
                  if (assignedCourseCodes == null) return true;
                  final code =
                      (doc.data()['courseCode'] ?? '').toString().toUpperCase();
                  return assignedCourseCodes!.contains(code);
                }).toList();
                if (rows.isEmpty) return const Text('No attendance records.');
                final grouped = <String, List<Map<String, dynamic>>>{};
                for (final row in rows) {
                  final data = row.data();
                  final code = (data['courseCode'] ?? 'Unknown').toString();
                  grouped.putIfAbsent(code, () => []).add(data);
                }
                return Column(
                  children: grouped.entries.map((entry) {
                    final total = entry.value.length;
                    final present = entry.value.where((row) {
                      final status = (row['attendanceStatus'] ?? '').toString();
                      return status == 'Present' ||
                          status == 'Late' ||
                          (status.isEmpty && row['isPresent'] == true);
                    }).length;
                    final percentage = total == 0 ? 0.0 : present * 100 / total;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(normalizeCourseCode(entry.key)),
                      subtitle: Text('$present / $total classes attended'),
                      trailing: Text('${percentage.toStringAsFixed(1)}%'),
                    );
                  }).toList(),
                );
              },
            ),
            const Divider(height: 28),
            Text('Published Results',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: results,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('Result records could not be loaded.');
                }
                if (!snapshot.hasData) {
                  return const LinearProgressIndicator();
                }
                final rows = snapshot.data!.docs.where((doc) {
                  final data = doc.data();
                  if (data['status'] != 'published') return false;
                  if (assignedCourseCodes == null) return true;
                  final code =
                      (data['courseCode'] ?? '').toString().toUpperCase();
                  return assignedCourseCodes!.contains(code);
                }).toList();
                if (rows.isEmpty) return const Text('No published results.');
                return Column(
                  children: rows.map((doc) {
                    final data = doc.data();
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        normalizeCourseCode(
                            (data['courseCode'] ?? '').toString()),
                      ),
                      subtitle: Text(
                        '${data['semester'] ?? ''} · ${data['percentage'] ?? 0}%',
                      ),
                      trailing: Text(
                        '${data['letterGrade'] ?? ''} (${data['gradePoint'] ?? 0})',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
