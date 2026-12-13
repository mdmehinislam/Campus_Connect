import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/services/grade_api_service.dart';
import '../../core/utils/course_code.dart';
import '../../models/user_model.dart';
import 'assignment_details_screen.dart';

class AssignmentsScreen extends StatefulWidget {
  final UserModel currentUser;

  const AssignmentsScreen({super.key, required this.currentUser});

  @override
  State<AssignmentsScreen> createState() => _AssignmentsScreenState();
}

class _AssignmentsScreenState extends State<AssignmentsScreen> {
  final _db = FirebaseFirestore.instance;
  final _gradeApi = GradeApiService();

  bool get _isStudent =>
      widget.currentUser.role == UserRole.student ||
      widget.currentUser.role == UserRole.cr;

  bool get _canCreate => widget.currentUser.role == UserRole.teacher;

  bool get _canAccess =>
      _isStudent || widget.currentUser.role == UserRole.teacher;

  Query<Map<String, dynamic>> get _assignments {
    Query<Map<String, dynamic>> query = _db.collection('assignments');
    final user = widget.currentUser;
    if (user.role == UserRole.teacher) {
      return query.where('teacherUid', isEqualTo: user.uid);
    }
    return query;
  }

  Future<List<Map<String, dynamic>>> _loadAvailableCourses() async {
    Query<Map<String, dynamic>> query = _db.collection('courses');
    final user = widget.currentUser;
    if (user.role == UserRole.teacher) {
      query = query.where('teacherUid', isEqualTo: user.uid);
    }
    final snapshot = await query.get();
    return snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
  }

  Future<void> _createAssignment() async {
    final courses = await _loadAvailableCourses();
    if (!mounted) return;
    if (courses.isEmpty) {
      _message('No eligible courses are available for assignment creation.',
          error: true);
      return;
    }

    final formKey = GlobalKey<FormState>();
    final title = TextEditingController();
    final description = TextEditingController();
    final due = TextEditingController();
    final maxMarks = TextEditingController(text: '10');
    String? selectedCourseId = courses.first['id']?.toString();
    bool saving = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Create Assignment'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: selectedCourseId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Assigned Course',
                        ),
                        items: courses.map((course) {
                          final id = course['id'].toString();
                          return DropdownMenuItem(
                            value: id,
                            child: Text(
                              '${normalizeCourseCode((course['code'] ?? '').toString())} · '
                              '${course['title'] ?? ''} · '
                              '${course['semester'] ?? ''}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: saving
                            ? null
                            : (value) => setDialogState(
                                  () => selectedCourseId = value,
                                ),
                      ),
                      TextFormField(
                        controller: title,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Assignment title',
                        ),
                        validator: _required,
                      ),
                      TextFormField(
                        controller: description,
                        enabled: !saving,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Instructions',
                        ),
                        validator: _required,
                      ),
                      TextFormField(
                        controller: due,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Due date (YYYY-MM-DD)',
                        ),
                        validator: _validateDate,
                      ),
                      TextFormField(
                        controller: maxMarks,
                        enabled: !saving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Maximum marks (max 10)',
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(value ?? '');
                          if (parsed == null ||
                              !parsed.isFinite ||
                              parsed <= 0 ||
                              parsed > 10) {
                            return 'Enter a value from 1 to 10';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate() ||
                            selectedCourseId == null) {
                          return;
                        }
                        final course = courses.firstWhere(
                          (item) => item['id'].toString() == selectedCourseId,
                        );
                        final parsedDate = DateTime.parse(due.text.trim());
                        final dueDate = DateTime(
                          parsedDate.year,
                          parsedDate.month,
                          parsedDate.day,
                          23,
                          59,
                          59,
                          999,
                        );
                        if (dueDate.isBefore(DateTime.now())) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'The due date must be in the future.',
                              ),
                              backgroundColor: Colors.red,
                            ),
                          );
                          return;
                        }

                        setDialogState(() => saving = true);
                        var publishStage = 'Existing assignments query';
                        try {
                          // Guard: max 2 assignments per course (normalized to one 10% component).
                          final existing = await _db
                              .collection('assignments')
                              .where('courseId', isEqualTo: selectedCourseId)
                              .where('teacherUid',
                                  isEqualTo: widget.currentUser.uid)
                              .get();
                          if (existing.docs.length >= 2) {
                            throw Exception(
                              'This course already has 2 assignments. Only 1 or 2 assignments are allowed (combined into 10%).',
                            );
                          }
                          final normalizedTitle =
                              title.text.trim().toLowerCase();
                          final duplicate = existing.docs.any(
                            (doc) =>
                                (doc.data()['title'] ?? '')
                                    .toString()
                                    .trim()
                                    .toLowerCase() ==
                                normalizedTitle,
                          );
                          if (duplicate) {
                            throw Exception(
                              'An assignment with this title already exists '
                              'for the selected course.',
                            );
                          }

                          final maxMarksValue =
                              double.tryParse(maxMarks.text.trim());
                          if (maxMarksValue == null ||
                              !maxMarksValue.isFinite ||
                              maxMarksValue <= 0 ||
                              maxMarksValue > 10) {
                            throw Exception(
                              'Maximum marks must be between 1 and 10.',
                            );
                          }

                          publishStage = 'Grade API assessment setup';
                          final combinedAssessment = await _gradeApi
                              .ensureCombinedAssignmentAssessment(
                            selectedCourseId!,
                          );
                          publishStage = 'Firestore assignment creation';
                          final assignmentRef =
                              await _db.collection('assignments').add({
                            'title': title.text.trim(),
                            'courseId': selectedCourseId,
                            'gradeAssessmentId': combinedAssessment['id'],
                            'courseCode': (course['code'] ?? '').toString(),
                            'courseTitle': (course['title'] ?? '').toString(),
                            'description': description.text.trim(),
                            'department':
                                (course['department'] ?? '').toString(),
                            'semester': (course['semester'] ?? '').toString(),
                            'teacherUid':
                                (course['teacherUid'] ?? widget.currentUser.uid)
                                    .toString(),
                            'teacher': (course['teacher'] ?? '').toString(),
                            'createdBy': widget.currentUser.uid,
                            'createdByName': widget.currentUser.name,
                            'maxMarks': maxMarksValue,
                            'published': true,
                            'createdAt': FieldValue.serverTimestamp(),
                            'dueAt': Timestamp.fromDate(dueDate),
                          });
                          // Notify enrolled students (real-time in-app notifications).
                          try {
                            final enrollments = await _db
                                .collection('courseEnrollments')
                                .where('courseId', isEqualTo: selectedCourseId)
                                .where('status', isEqualTo: 'approved')
                                .get();
                            final recipients = <String>{};
                            for (final doc in enrollments.docs) {
                              final uid = (doc.data()['studentUid'] ?? '')
                                  .toString()
                                  .trim();
                              if (uid.isNotEmpty) recipients.add(uid);
                            }
                            var pending = _db.batch();
                            var count = 0;
                            var batchOps = 0;
                            for (final uid in recipients) {
                              final notifRef = _db
                                  .collection('userNotifications')
                                  .doc(
                                      'assignment_publish_${assignmentRef.id}_$uid');
                              pending.set(
                                  notifRef,
                                  {
                                    'recipientUid': uid,
                                    'title': 'New Assignment Posted',
                                    'body':
                                        '${title.text.trim()} (${(course['code'] ?? '').toString()}) was published by ${(course['teacher'] ?? widget.currentUser.name).toString()}.',
                                    'type': 'assignment',
                                    'data': {
                                      'assignmentId': assignmentRef.id,
                                      'courseId': selectedCourseId,
                                      'courseCode':
                                          (course['code'] ?? '').toString(),
                                    },
                                    'isRead': false,
                                    'createdAt': FieldValue.serverTimestamp(),
                                  },
                                  SetOptions(merge: true));
                              count++;
                              batchOps++;
                              if (batchOps >= 400) {
                                await pending.commit();
                                pending = _db.batch();
                                batchOps = 0;
                              }
                            }
                            if (batchOps > 0) await pending.commit();
                            if (count > 0) {
                              debugPrint(
                                  'Assignment publish notified $count students.');
                            }
                          } catch (error) {
                            debugPrint(
                                'Assignment publish notification failed: $error');
                          }

                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          if (mounted) _message('Assignment published.');
                        } catch (error) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() => saving = false);
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                  'Could not publish ($publishStage): $error'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      },
                icon: saving
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.publish_outlined),
                label: Text(saving ? 'Publishing...' : 'Publish'),
              ),
            ],
          ),
        ),
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      title.dispose();
      description.dispose();
      due.dispose();
      maxMarks.dispose();
    }
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  String? _validateDate(String? value) {
    if (value == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value.trim())) {
      return 'Use YYYY-MM-DD';
    }
    final date = DateTime.tryParse(value.trim());
    if (date == null ||
        date.year.toString().padLeft(4, '0') != value.trim().substring(0, 4) ||
        date.month.toString().padLeft(2, '0') != value.trim().substring(5, 7) ||
        date.day.toString().padLeft(2, '0') != value.trim().substring(8, 10)) {
      return 'Enter a valid date';
    }
    return null;
  }

  bool _isExpired(Map<String, dynamic> data) {
    final dueAt = data['dueAt'];
    return dueAt is Timestamp && DateTime.now().isAfter(dueAt.toDate());
  }

  void _message(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : null,
      ),
    );
  }

  Widget _buildAssignmentStream(
    Stream<QuerySnapshot<Map<String, dynamic>>> stream,
  ) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Could not load assignments. ${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snapshot.data!.docs.toList()
          ..sort((a, b) {
            final aExpired = _isExpired(a.data());
            final bExpired = _isExpired(b.data());
            if (aExpired != bExpired) return aExpired ? 1 : -1;
            final aTime =
                (a.data()['dueAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
            final bTime =
                (b.data()['dueAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
            return aTime.compareTo(bTime);
          });

        if (docs.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No assignments available for this semester yet.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data();
            final expired = _isExpired(data);
            final teacher = (data['createdByName'] ?? data['teacher'] ?? '')
                .toString()
                .trim();

            return Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AssignmentDetailsScreen(
                      assignmentId: doc.id,
                      initialData: data,
                      currentUser: widget.currentUser,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              normalizeCourseCode(
                                  (data['courseCode'] ?? 'Course').toString()),
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: expired
                                  ? const Color(0xFFFEF2F2)
                                  : const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              expired ? 'EXPIRED' : 'ACTIVE',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: expired
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF047857),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        (data['title'] ?? 'Assignment').toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        (data['courseTitle'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        children: [
                          if (teacher.isNotEmpty)
                            _meta(Icons.person_outline, teacher),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              expired
                                  ? 'Deadline passed'
                                  : 'Open for details and submission',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: expired
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => AssignmentDetailsScreen(
                                  assignmentId: doc.id,
                                  initialData: data,
                                  currentUser: widget.currentUser,
                                ),
                              ),
                            ),
                            icon:
                                const Icon(Icons.visibility_outlined, size: 17),
                            label: const Text('View'),
                          ),
                        ],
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
  }

  Widget _meta(IconData icon, String label, {Color? color}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color ?? const Color(0xFF64748B)),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: color ?? const Color(0xFF64748B),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_canAccess) {
      return Scaffold(
        appBar: AppBar(title: const Text('Assignments')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 46,
                  color: Color(0xFF64748B),
                ),
                SizedBox(height: 14),
                Text(
                  'Assignments are available to students, CRs and teachers.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569),
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      appBar: AppBar(
        title: const Text('Assignments'),
        actions: [
          if (_canCreate)
            IconButton(
              onPressed: _createAssignment,
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Create assignment',
            ),
        ],
      ),
      floatingActionButton: !_canCreate
          ? null
          : FloatingActionButton.extended(
              heroTag: 'assignments_create_fab',
              onPressed: _createAssignment,
              icon: const Icon(Icons.add),
              label: const Text('Create Assignment'),
            ),
      body: _isStudent
          ? StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _db
                  .collection('courseEnrollments')
                  .where('studentUid', isEqualTo: widget.currentUser.uid)
                  .where('status', isEqualTo: 'approved')
                  .snapshots(),
              builder: (context, enrollmentSnapshot) {
                if (enrollmentSnapshot.hasError) {
                  return Center(
                    child: Text(
                      'Could not load approved courses: '
                      '${enrollmentSnapshot.error}',
                    ),
                  );
                }
                if (!enrollmentSnapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final courseIds = enrollmentSnapshot.data!.docs
                    .map((doc) => (doc.data()['courseId'] ?? '').toString())
                    .where((id) => id.isNotEmpty)
                    .toSet()
                    .toList();
                if (courseIds.isEmpty) {
                  return const Center(
                    child: Text('You have no approved course enrollments yet.'),
                  );
                }
                if (courseIds.length > 30) {
                  return const Center(
                    child: Text(
                      'Too many approved courses to load assignments at once.',
                    ),
                  );
                }
                final query = _db
                    .collection('assignments')
                    .where('courseId', whereIn: courseIds)
                    .where('published', isEqualTo: true);
                return _buildAssignmentStream(query.snapshots());
              },
            )
          : _buildAssignmentStream(_assignments.snapshots()),
    );
  }
}
