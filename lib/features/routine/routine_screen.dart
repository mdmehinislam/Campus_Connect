import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';

import '../../models/course_model.dart';
import '../../models/user_model.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/course_code.dart';
import '../../core/utils/faculty_directory.dart';
import '../../models/routine_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/campus_provider.dart';
import '../../widgets/role_badge_pill.dart';
import '../../utils/app_colors.dart';

class RoutineScreen extends StatefulWidget {
  const RoutineScreen({super.key});

  @override
  State<RoutineScreen> createState() => _RoutineScreenState();
}

class _RoutineScreenState extends State<RoutineScreen> {
  String _selectedDay = 'All';
  String _selectedDepartment = 'All';
  String _selectedSemester = 'All';

  final List<String> _days = [
    'All',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];

  final List<String> _departments = AppConstants.departments;
  final List<String> _semesters = [
    '1st Semester',
    '2nd Semester',
    '3rd Semester',
    '4th Semester',
    '5th Semester',
    '6th Semester',
    '7th Semester',
    '8th Semester',
  ];

  String _normalize(String value) {
    final normalized = value.toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '',
        );

    const aliases = {
      'bscincse': 'cse',
      'bscineee': 'eee',
      'bscincivil': 'civil',
      'bscintextile': 'textile',
      'bainenglish': 'english',
    };

    return aliases[normalized] ?? normalized;
  }

  String _departmentDropdownValue(String department) {
    return _departments.firstWhere(
      (item) => _normalize(item) == _normalize(department),
      orElse: () => _departments.first,
    );
  }

  bool _canManageRoutineItem(UserModel? user, RoutineItem item) {
    if (user == null) return false;
    switch (user.role) {
      case UserRole.superAdmin:
        return true;
      case UserRole.programCoordinator:
        return _normalize(user.department) == _normalize(item.department);
      case UserRole.cr:
        return _normalize(user.department) == _normalize(item.department) &&
            _normalize(user.semester) == _normalize(item.semester);
      case UserRole.teacher:
        return item.teacherUid.trim().isNotEmpty && item.teacherUid == user.uid;
      case UserRole.student:
        return false;
    }
  }

  int _minutesFromLabel(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)?$')
        .firstMatch(value.trim().toUpperCase());
    if (match == null) return -1;
    var hour = int.tryParse(match.group(1)!) ?? 0;
    final minute = int.tryParse(match.group(2)!) ?? 0;
    final period = match.group(3);
    if (period == 'AM' && hour == 12) hour = 0;
    if (period == 'PM' && hour != 12) hour += 12;
    return hour * 60 + minute;
  }

  /// Returns an error message when the new/edited routine conflicts with an
  /// existing schedule, classroom or teacher booking.
  String? _routineConflict({
    required String? ignoreId,
    required String day,
    required String start,
    required String end,
    required String room,
    required String courseId,
    required String teacherUid,
  }) {
    final startMinutes = _minutesFromLabel(start);
    final endMinutes = _minutesFromLabel(end);
    if (startMinutes < 0 || endMinutes < 0) {
      return 'Use a valid time such as 09:00 AM.';
    }
    if (endMinutes <= startMinutes) {
      return 'End time must be after the start time.';
    }

    final routines =
        Provider.of<CampusProvider>(context, listen: false).allRoutines;
    for (final routine in routines) {
      if (routine.id == ignoreId) continue;
      if (routine.dayOfWeek.trim().toLowerCase() != day.trim().toLowerCase()) {
        continue;
      }
      final existingStart = routine.startMinutesFromMidnight();
      final existingEnd = _minutesFromLabel(routine.endTime);
      final overlaps = startMinutes < existingEnd && endMinutes > existingStart;
      if (!overlaps) continue;

      if (teacherUid.isNotEmpty && routine.teacherUid == teacherUid) {
        return 'This teacher already has ${routine.courseCode} scheduled at '
            '${routine.timeLabel} on ${routine.dayOfWeek}.';
      }
      if (room.trim().isNotEmpty &&
          _normalize(routine.room) == _normalize(room)) {
        return 'Room ${room.trim()} is already booked for '
            '${routine.courseCode} at ${routine.timeLabel} on ${routine.dayOfWeek}.';
      }
      if (courseId.isNotEmpty && routine.courseId == courseId) {
        return 'This course already has a class at ${routine.timeLabel} on '
            '${routine.dayOfWeek}.';
      }
    }
    return null;
  }

  Future<void> _deleteRoutine(UserModel user, RoutineItem routine) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete class routine?'),
        content: Text(
          '${routine.courseCode} - ${routine.dayOfWeek} ${routine.timeLabel}\n'
          'This will remove the class from every student schedule.',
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
    if (confirmed != true || !mounted) return;

    final campus = context.read<CampusProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await FirebaseFirestore.instance
          .collection('routines')
          .doc(routine.id)
          .delete();
      if (routine.teacherUid.trim().isNotEmpty) {
        try {
          await campus.notifyRoutineAssignment(
            teacherUid: routine.teacherUid,
            routineId: routine.id,
            courseName: routine.courseName,
            courseCode: routine.courseCode,
            department: routine.department,
            semester: routine.semester,
            timeLabel: routine.timeLabel,
            room: routine.room,
            day: routine.dayOfWeek,
            action: 'deleted',
          );
        } catch (error) {
          debugPrint('Routine delete notification failed: $error');
        }
      }
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Routine deleted.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not delete routine: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _editRoutine(UserModel user, RoutineItem routine) async {
    final start = TextEditingController(text: routine.startTime);
    final end = TextEditingController(text: routine.endTime);
    final room = TextEditingController(text: routine.room);
    final section = TextEditingController(text: routine.section);
    String day = routine.dayOfWeek;
    bool saving = false;
    final formKey = GlobalKey<FormState>();

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text('Edit ${normalizeCourseCode(routine.courseCode)}'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: day,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Day'),
                      items: _days
                          .where((item) => item != 'All')
                          .map(
                            (item) => DropdownMenuItem(
                              value: item,
                              child: Text(item),
                            ),
                          )
                          .toList(),
                      onChanged: saving
                          ? null
                          : (value) => setDialogState(() => day = value ?? day),
                    ),
                    TextFormField(
                      controller: start,
                      enabled: !saving,
                      decoration:
                          const InputDecoration(labelText: 'Start time'),
                      validator: (value) => _minutesFromLabel(value ?? '') < 0
                          ? 'Use e.g. 09:00 AM'
                          : null,
                    ),
                    TextFormField(
                      controller: end,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'End time'),
                      validator: (value) => _minutesFromLabel(value ?? '') < 0
                          ? 'Use e.g. 10:00 AM'
                          : null,
                    ),
                    TextFormField(
                      controller: room,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Room'),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'Required'
                              : null,
                    ),
                    TextFormField(
                      controller: section,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Section'),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'Required'
                              : null,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        final conflict = _routineConflict(
                          ignoreId: routine.id,
                          day: day,
                          start: start.text,
                          end: end.text,
                          room: room.text,
                          courseId: routine.courseId,
                          teacherUid: routine.teacherUid,
                        );
                        if (conflict != null) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(conflict),
                              backgroundColor: Colors.red,
                            ),
                          );
                          return;
                        }
                        setDialogState(() => saving = true);
                        final campus = context.read<CampusProvider>();
                        final messenger = ScaffoldMessenger.of(context);
                        final navigator = Navigator.of(dialogContext);
                        try {
                          await FirebaseFirestore.instance
                              .collection('routines')
                              .doc(routine.id)
                              .update({
                            'dayOfWeek': day,
                            'dayNumber': {
                                  'Mon': 1,
                                  'Tue': 2,
                                  'Wed': 3,
                                  'Thu': 4,
                                  'Fri': 5,
                                  'Sat': 6,
                                }[day] ??
                                1,
                            'startTime': start.text.trim(),
                            'endTime': end.text.trim(),
                            'timeLabel':
                                '${start.text.trim()} - ${end.text.trim()}',
                            'room': room.text.trim(),
                            'section': section.text.trim(),
                            'updatedAt': FieldValue.serverTimestamp(),
                          });
                          if (routine.teacherUid.trim().isNotEmpty) {
                            try {
                              await campus.notifyRoutineAssignment(
                                teacherUid: routine.teacherUid,
                                routineId: routine.id,
                                courseName: routine.courseName,
                                courseCode: routine.courseCode,
                                department: routine.department,
                                semester: routine.semester,
                                timeLabel:
                                    '${start.text.trim()} - ${end.text.trim()}',
                                room: room.text.trim(),
                                day: day,
                                action: 'updated',
                              );
                            } catch (error) {
                              debugPrint(
                                  'Routine update notification failed: $error');
                            }
                          }
                          if (navigator.mounted) {
                            navigator.pop();
                          }
                          if (mounted) {
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('Routine updated.'),
                                backgroundColor: Colors.green,
                              ),
                            );
                          }
                        } catch (error) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() => saving = false);
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text('Could not update routine: $error'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save changes'),
              ),
            ],
          ),
        ),
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      start.dispose();
      end.dispose();
      room.dispose();
      section.dispose();
    }
  }

  Future<void> _createRoutine(UserModel user) async {
    final formKey = GlobalKey<FormState>();

    final courseCode = TextEditingController();
    final start = TextEditingController(text: '09:00 AM');
    final end = TextEditingController(text: '10:00 AM');
    final room = TextEditingController();
    final section = TextEditingController(text: 'A');

    String day = 'Mon';
    String? selectedFacultyUid;
    String? selectedCourseId;

    final isSuperAdmin = user.role == UserRole.superAdmin;
    final isCr = user.role == UserRole.cr;

    String selectedDepartment =
        isSuperAdmin ? _departments.first : user.department;

    String selectedSemester = (isCr || user.role == UserRole.student)
        ? (_semesters.contains(user.semester)
            ? user.semester
            : _semesters.first)
        : (_semesters.contains(user.semester)
            ? user.semester
            : _semesters.first);

    try {
      final campus = Provider.of<CampusProvider>(
        context,
        listen: false,
      );

      final allCourses = campus.courses.where((course) {
        return course.code.trim().isNotEmpty && course.title.trim().isNotEmpty;
      }).toList();

      debugPrint('========== ROUTINE COURSE DEBUG ==========');
      debugPrint('Total courses loaded: ${allCourses.length}');
      debugPrint('Selected Department: $selectedDepartment');
      debugPrint('Selected Semester: $selectedSemester');

      for (final course in allCourses) {
        debugPrint(
          'Course: ${course.code} | ${course.title} | '
          'Department: ${course.department} | '
          'Semester: ${course.semester}',
        );
      }

      debugPrint('==========================================');

      List<CourseModel> getAvailableCourses() {
        return allCourses.where((course) {
          return _normalize(course.department) ==
                  _normalize(selectedDepartment) &&
              _normalize(course.semester) == _normalize(selectedSemester);
        }).toList();
      }

      // CRs cannot list the `users` collection (its read rule allows only the
      // caller's profile, admins and teachers). Build the faculty list from
      // the courses they are already authorized to read instead of widening
      // any Firestore permission.
      final List<Map<String, String>> faculties;

      if (isCr) {
        faculties = facultyDirectoryFromCourses(getAvailableCourses());
      } else {
        Query<Map<String, dynamic>> facultyQuery =
            FirebaseFirestore.instance.collection('users');

        if (!isSuperAdmin) {
          facultyQuery = facultyQuery.where(
            'department',
            isEqualTo: user.department,
          );
        }

        final facultySnapshot = await facultyQuery.get();

        faculties = facultySnapshot.docs.where((doc) {
          final role = doc.data()['role']?.toString().trim().toLowerCase();

          return role == 'teacher' || role == 'faculty';
        }).map((doc) {
          final data = doc.data();

          return {
            'uid': doc.id,
            'name': (data['name'] ??
                    data['fullName'] ??
                    data['displayName'] ??
                    'Unknown Faculty')
                .toString(),
            'department': (data['department'] ?? user.department).toString(),
          };
        }).toList();

        faculties.sort(
          (a, b) => a['name']!.compareTo(b['name']!),
        );
      }

      if (user.role == UserRole.teacher) {
        // Teachers may only schedule classes for themselves.
        final self =
            faculties.where((item) => item['uid'] == user.uid).toList();
        selectedFacultyUid = user.uid;
        faculties
          ..clear()
          ..addAll(self);
      }

      if (faculties.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isCr
                    ? 'No Teacher is assigned to the courses in your '
                        'department and semester. Ask your coordinator.'
                    : 'No faculty found. Please create a Teacher account first.',
              ),
            ),
          );
        }
        return;
      }

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              final availableCourses = getAvailableCourses();

              return AlertDialog(
                title: const Text('Create Class Routine'),
                content: SizedBox(
                  width: double.maxFinite,
                  child: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Department selection
                          if (isSuperAdmin)
                            DropdownButtonFormField<String>(
                              initialValue: selectedDepartment,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Select Department',
                                prefixIcon: Icon(Icons.domain),
                              ),
                              items: _departments.map((department) {
                                return DropdownMenuItem<String>(
                                  value: department,
                                  child: Text(department),
                                );
                              }).toList(),
                              onChanged: (value) {
                                setDialogState(() {
                                  selectedDepartment =
                                      value ?? _departments.first;
                                  selectedCourseId = null;
                                  courseCode.clear();
                                });
                              },
                            )
                          else
                            TextFormField(
                              initialValue: user.department,
                              readOnly: true,
                              decoration: const InputDecoration(
                                labelText: 'Department',
                                prefixIcon: Icon(Icons.domain),
                                suffixIcon: Icon(Icons.lock_outline),
                              ),
                            ),

                          const SizedBox(height: 14),

                          // Semester selection
                          if (isCr)
                            TextFormField(
                              initialValue: selectedSemester,
                              readOnly: true,
                              decoration: const InputDecoration(
                                labelText: 'Semester',
                                prefixIcon: Icon(Icons.school_outlined),
                                suffixIcon: Icon(Icons.lock_outline),
                              ),
                            )
                          else
                            DropdownButtonFormField<String>(
                              initialValue: selectedSemester,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Select Semester',
                                prefixIcon: Icon(Icons.school_outlined),
                              ),
                              items: _semesters.map((semester) {
                                return DropdownMenuItem<String>(
                                  value: semester,
                                  child: Text(semester),
                                );
                              }).toList(),
                              onChanged: (value) {
                                setDialogState(() {
                                  selectedSemester = value ?? _semesters.first;
                                  selectedCourseId = null;
                                  courseCode.clear();
                                });
                              },
                            ),

                          const SizedBox(height: 14),

                          // Day
                          DropdownButtonFormField<String>(
                            initialValue: day,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Day',
                              prefixIcon: Icon(Icons.calendar_today),
                            ),
                            items: const [
                              'Mon',
                              'Tue',
                              'Wed',
                              'Thu',
                              'Fri',
                              'Sat',
                            ].map((value) {
                              return DropdownMenuItem<String>(
                                value: value,
                                child: Text(value),
                              );
                            }).toList(),
                            onChanged: (value) {
                              setDialogState(() {
                                day = value ?? 'Mon';
                              });
                            },
                          ),

                          const SizedBox(height: 14),

                          // Faculty
                          DropdownButtonFormField<String>(
                            initialValue: selectedFacultyUid,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Select Faculty',
                              prefixIcon: Icon(Icons.person),
                            ),
                            items: faculties.map((faculty) {
                              return DropdownMenuItem<String>(
                                value: faculty['uid'],
                                child: Text(
                                  faculty['name']!,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            validator: (value) {
                              return value == null
                                  ? 'Please select a faculty'
                                  : null;
                            },
                            onChanged: (value) {
                              setDialogState(() {
                                selectedFacultyUid = value;
                              });
                            },
                          ),

                          const SizedBox(height: 14),

                          // Course
                          DropdownButtonFormField<String>(
                            initialValue: selectedCourseId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Select Course Name',
                              prefixIcon: Icon(Icons.menu_book_outlined),
                            ),
                            items: availableCourses.map((course) {
                              return DropdownMenuItem<String>(
                                value: course.id,
                                child: Text(
                                  course.title,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            validator: (value) {
                              if (availableCourses.isEmpty) {
                                return 'No courses found for this department and semester';
                              }
                              return value == null
                                  ? 'Please select a course'
                                  : null;
                            },
                            onChanged: (value) {
                              setDialogState(() {
                                selectedCourseId = value;

                                if (value != null) {
                                  final selectedCourse =
                                      availableCourses.firstWhere(
                                    (course) => course.id == value,
                                  );

                                  courseCode.text = selectedCourse.code;

                                  // One course section has one assigned
                                  // teacher; keep the selection consistent
                                  // with that assignment for CRs.
                                  if (isCr &&
                                      selectedCourse.teacherUid
                                          .trim()
                                          .isNotEmpty) {
                                    selectedFacultyUid =
                                        selectedCourse.teacherUid.trim();
                                  }
                                } else {
                                  courseCode.clear();
                                }
                              });
                            },
                          ),

                          const SizedBox(height: 14),

                          // Course Code
                          TextFormField(
                            controller: courseCode,
                            readOnly: true,
                            decoration: const InputDecoration(
                              labelText: 'Course Code',
                              prefixIcon: Icon(Icons.tag),
                              hintText: 'Automatically filled',
                            ),
                            validator: (value) {
                              return value == null || value.trim().isEmpty
                                  ? 'Please select a course first'
                                  : null;
                            },
                          ),

                          const SizedBox(height: 14),

                          // Start Time
                          TextFormField(
                            controller: start,
                            decoration: const InputDecoration(
                              labelText: 'Start Time (e.g. 09:00 AM)',
                              prefixIcon: Icon(Icons.access_time),
                            ),
                            validator: (value) {
                              return value == null || value.trim().isEmpty
                                  ? 'Required'
                                  : null;
                            },
                          ),

                          const SizedBox(height: 14),

                          // End Time
                          TextFormField(
                            controller: end,
                            decoration: const InputDecoration(
                              labelText: 'End Time (e.g. 10:00 AM)',
                              prefixIcon: Icon(Icons.access_time_filled),
                            ),
                            validator: (value) {
                              return value == null || value.trim().isEmpty
                                  ? 'Required'
                                  : null;
                            },
                          ),

                          const SizedBox(height: 14),

                          // Room
                          TextFormField(
                            controller: room,
                            decoration: const InputDecoration(
                              labelText: 'Room',
                              prefixIcon: Icon(Icons.room_outlined),
                            ),
                            validator: (value) {
                              return value == null || value.trim().isEmpty
                                  ? 'Required'
                                  : null;
                            },
                          ),

                          const SizedBox(height: 14),

                          // Section
                          TextFormField(
                            controller: section,
                            decoration: const InputDecoration(
                              labelText: 'Section',
                              prefixIcon: Icon(Icons.groups_outlined),
                            ),
                            validator: (value) {
                              return value == null || value.trim().isEmpty
                                  ? 'Required'
                                  : null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      Navigator.of(dialogContext).pop();
                    },
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: () async {
                      if (!formKey.currentState!.validate()) return;

                      if (selectedCourseId == null ||
                          selectedFacultyUid == null) {
                        return;
                      }

                      final selectedFaculty = faculties.firstWhere(
                        (faculty) => faculty['uid'] == selectedFacultyUid,
                      );

                      final selectedCourse = availableCourses.firstWhere(
                        (course) => course.id == selectedCourseId,
                      );

                      if (isCr &&
                          !crCanScheduleCourse(
                            course: selectedCourse,
                            teacherUid: selectedFaculty['uid']!,
                          )) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'This course is not assigned to the selected '
                              'Teacher. Ask your coordinator.',
                            ),
                            backgroundColor: Colors.red,
                          ),
                        );
                        return;
                      }

                      final conflict = _routineConflict(
                        ignoreId: null,
                        day: day,
                        start: start.text,
                        end: end.text,
                        room: room.text,
                        courseId: selectedCourse.id,
                        teacherUid: selectedFaculty['uid']!,
                      );
                      if (conflict != null) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(conflict),
                            backgroundColor: Colors.red,
                          ),
                        );
                        return;
                      }

                      try {
                        final firestore = FirebaseFirestore.instance;

                        final courseRef = firestore
                            .collection('courses')
                            .doc(selectedCourse.id);

                        final routineRef =
                            firestore.collection('routines').doc();

                        await firestore.runTransaction((transaction) async {
                          final courseSnapshot =
                              await transaction.get(courseRef);

                          if (!courseSnapshot.exists) {
                            throw Exception('Selected course does not exist.');
                          }

                          final courseData = courseSnapshot.data()!;

                          final assignedTeacherUid =
                              (courseData['teacherUid'] ?? '')
                                  .toString()
                                  .trim();

                          // One course can have only one teacher.
                          if (assignedTeacherUid.isNotEmpty &&
                              assignedTeacherUid != selectedFaculty['uid']) {
                            throw Exception(
                              'This course is already assigned to another Teacher.',
                            );
                          }

                          if (assignedTeacherUid.isEmpty) {
                            if (isCr) {
                              throw Exception(
                                'This course has no assigned Teacher yet. '
                                'Ask your coordinator to assign one.',
                              );
                            }
                            // Assign the teacher to the course.
                            transaction.update(courseRef, {
                              'teacherUid': selectedFaculty['uid'],
                              'teacher': selectedFaculty['name'],
                            });
                          }
                          // When the course already has this teacher, skip the
                          // course update: it is a no-op, and CRs are not
                          // allowed to update course documents.

                          // Create the routine.
                          transaction.set(routineRef, {
                            'dayOfWeek': day,
                            'dayNumber': {
                                  'Mon': 1,
                                  'Tue': 2,
                                  'Wed': 3,
                                  'Thu': 4,
                                  'Fri': 5,
                                  'Sat': 6,
                                }[day] ??
                                1,
                            'startTime': start.text.trim(),
                            'endTime': end.text.trim(),
                            'timeLabel':
                                '${start.text.trim()} - ${end.text.trim()}',
                            'courseCode': selectedCourse.code,
                            'courseName': selectedCourse.title,
                            'courseId': selectedCourse.id,
                            'room': room.text.trim(),
                            'building': 'BUBT Campus',
                            'teacher': selectedFaculty['name'],
                            'teacherUid': selectedFaculty['uid'],
                            'facultyDepartment': selectedFaculty['department'],
                            'colorCategory': selectedCourse.colorCategory,
                            'department': selectedDepartment,
                            'semester': selectedSemester,
                            'section': section.text.trim(),
                            'createdBy': user.uid,
                            'createdAt': FieldValue.serverTimestamp(),
                          });
                        });

                        // Notify the assigned teacher exactly once per routine.
                        try {
                          await campus.notifyRoutineAssignment(
                            teacherUid: selectedFaculty['uid']!,
                            routineId: routineRef.id,
                            courseName: selectedCourse.title,
                            courseCode: selectedCourse.code,
                            department: selectedDepartment,
                            semester: selectedSemester,
                            timeLabel:
                                '${start.text.trim()} - ${end.text.trim()}',
                            room: room.text.trim(),
                            day: day,
                          );
                        } catch (error) {
                          debugPrint('Routine notification failed: $error');
                        }

                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Routine created successfully.'),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (error) {
                        if (dialogContext.mounted) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Could not add routine: $error',
                              ),
                            ),
                          );
                        }
                      }
                    },
                    child: const Text('Save Routine'),
                  ),
                ],
              );
            },
          );
        },
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not load routine form: $error'),
          ),
        );
      }
    } finally {
      // Wait for the dialog route and the keyboard's input connection to detach.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      courseCode.dispose();
      start.dispose();
      end.dispose();
      room.dispose();
      section.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    final campus = Provider.of<CampusProvider>(context);
    final user = auth.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    final isStudentOrCr =
        user.role == UserRole.student || user.role == UserRole.cr;

    final isSuperAdmin = user.role == UserRole.superAdmin;

    final canManageRoutine = user.role == UserRole.teacher ||
        user.role == UserRole.cr ||
        user.role == UserRole.programCoordinator ||
        isSuperAdmin;

    final allRoutines = campus.getRoutinesForUser(user);

    final isCr = user.role == UserRole.cr;
    final effectiveDepartment = (user.role == UserRole.student || isCr)
        ? user.department
        : isSuperAdmin
            ? _selectedDepartment
            : user.department;

    final effectiveSemester = (user.role == UserRole.student || isCr)
        ? user.semester
        : _selectedSemester;

    final departmentFilteredRoutines = allRoutines.where((routine) {
      final departmentMatches = effectiveDepartment == 'All' ||
          _normalize(routine.department) == _normalize(effectiveDepartment);

      final semesterMatches = effectiveSemester == 'All' ||
          _normalize(routine.semester) == _normalize(effectiveSemester);

      return departmentMatches && semesterMatches;
    }).toList();

    final displayedRoutines = _selectedDay == 'All'
        ? departmentFilteredRoutines
        : departmentFilteredRoutines.where((routine) {
            return routine.dayOfWeek.trim().toLowerCase() ==
                _selectedDay.trim().toLowerCase();
          }).toList();

    final departmentLabel = isStudentOrCr
        ? '${user.department} · ${user.semester}'
        : isSuperAdmin
            ? (_selectedDepartment == 'All'
                ? 'All Departments'
                : _selectedDepartment)
            : user.department;

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      floatingActionButton: canManageRoutine
          ? FloatingActionButton.extended(
              heroTag: 'routine_add_class_fab',
              onPressed: () => _createRoutine(user),
              icon: const Icon(Icons.add),
              label: const Text('Add Class'),
            )
          : null,
      appBar: AppBar(
        title: const Text('Class Routine Schedule'),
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
      body: Column(
        children: [
          // Department Status Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            color: Colors.white,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isStudentOrCr
                                ? Icons.lock_outline_rounded
                                : Icons.domain_rounded,
                            size: 16,
                            color: isStudentOrCr
                                ? const Color(0xFFEF4444)
                                : AppColors.primaryBlue,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isStudentOrCr
                                  ? 'Enrolled Department (Locked)'
                                  : 'Department Schedule',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isStudentOrCr
                                    ? const Color(0xFFEF4444)
                                    : AppColors.primaryBlue,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        departmentLabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      if (isStudentOrCr) ...[
                        const SizedBox(height: 2),
                        const Text(
                          'You can only view routines for your enrolled department and semester.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!isStudentOrCr) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryBlue.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Admin/Faculty',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.primaryBlue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const Divider(
            height: 1,
            color: Color(0xFFE2E8F0),
          ),

          // Department and Semester Filters
          if (!isStudentOrCr)
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 10,
              ),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: isSuperAdmin
                        ? _selectedDepartment
                        : _departmentDropdownValue(user.department),
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Filter by Department',
                      prefixIcon: Icon(Icons.domain),
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    items: [
                      if (isSuperAdmin)
                        const DropdownMenuItem<String>(
                          value: 'All',
                          child: Text('All Departments'),
                        ),
                      ..._departments.map((department) {
                        return DropdownMenuItem<String>(
                          value: department,
                          child: Text(department),
                        );
                      }),
                    ],
                    onChanged: isSuperAdmin
                        ? (value) {
                            setState(() {
                              _selectedDepartment = value ?? 'All';
                            });
                          }
                        : null,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedSemester,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Filter by Semester',
                      prefixIcon: Icon(Icons.school_outlined),
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    items: [
                      const DropdownMenuItem<String>(
                        value: 'All',
                        child: Text('All Semesters'),
                      ),
                      ..._semesters.map((semester) {
                        return DropdownMenuItem<String>(
                          value: semester,
                          child: Text(semester),
                        );
                      }),
                    ],
                    onChanged: (value) {
                      setState(() {
                        _selectedSemester = value ?? 'All';
                      });
                    },
                  ),
                ],
              ),
            ),

          // Day Filter Tabs
          Container(
            height: 48,
            color: Colors.white,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 6,
              ),
              scrollDirection: Axis.horizontal,
              itemCount: _days.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final day = _days[index];
                final isSelected = day == _selectedDay;

                return ChoiceChip(
                  label: Text(day),
                  selected: isSelected,
                  selectedColor: AppColors.primaryBlue,
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.white : const Color(0xFF475569),
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    fontSize: 13,
                  ),
                  backgroundColor: const Color(0xFFF1F5F9),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: isSelected
                          ? AppColors.primaryBlue
                          : Colors.transparent,
                    ),
                  ),
                  onSelected: (selected) {
                    if (selected) {
                      setState(() {
                        _selectedDay = day;
                      });
                    }
                  },
                );
              },
            ),
          ),

          const Divider(
            height: 1,
            color: Color(0xFFE2E8F0),
          ),

          // Routine List
          Expanded(
            child: displayedRoutines.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.event_busy_outlined,
                            size: 64,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No scheduled classes for $_selectedDay',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Check other filters or consult department coordinator.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: displayedRoutines.length,
                    itemBuilder: (context, index) {
                      return _buildChronologicalClassCard(
                        displayedRoutines[index],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildChronologicalClassCard(RoutineItem item) {
    Color accentColor;

    switch (item.colorCategory.toLowerCase()) {
      case 'green':
        accentColor = const Color(0xFF10B981);
        break;
      case 'blue':
        accentColor = const Color(0xFF2563EB);
        break;
      case 'purple':
        accentColor = const Color(0xFF8B5CF6);
        break;
      case 'orange':
        accentColor = const Color(0xFFF59E0B);
        break;
      default:
        accentColor = const Color(0xFF0D9488);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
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
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.08),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accentColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    item.dayOfWeek.toUpperCase(),
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    normalizeCourseCode(item.courseCode),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: accentColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: accentColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.schedule,
                          size: 12,
                          color: accentColor,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            item.timeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accentColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_canManageRoutineItem(
                  Provider.of<AuthProvider>(context, listen: false).currentUser,
                  item,
                ))
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.more_vert,
                      size: 20,
                      color: accentColor,
                    ),
                    onSelected: (value) {
                      final user = Provider.of<AuthProvider>(
                        context,
                        listen: false,
                      ).currentUser;
                      if (user == null) return;
                      if (value == 'edit') {
                        _editRoutine(user, item);
                      } else if (value == 'delete') {
                        _deleteRoutine(user, item);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Edit routine'),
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
                            'Delete routine',
                            style: TextStyle(color: Colors.red),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // Course Details
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.courseName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.room_outlined,
                      size: 16,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${item.room} (${item.building})',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.person_outline_rounded,
                      size: 16,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Instructor: ${item.teacher}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      constraints: const BoxConstraints(
                        maxWidth: 90,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.section,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
