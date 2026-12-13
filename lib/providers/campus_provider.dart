import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/user_model.dart';
import '../models/course_model.dart';
import '../models/routine_model.dart';
import '../models/attendance_model.dart';
import '../models/result_model.dart';
import '../models/component_mark_model.dart';
import '../models/notice_model.dart';
import '../models/note_model.dart';
import '../models/community_model.dart';
import '../core/constants/app_constants.dart';
import '../core/services/firestore_service.dart';
import '../core/services/grade_api_service.dart';
import '../models/course_enrollment_model.dart';

/// Splits course IDs into Firestore `whereIn`-sized chunks.
///
/// Firestore limits `whereIn` to 30 values. Chunking instead of truncating
/// keeps every assigned course in the query.
List<List<String>> chunkCourseIds(
  Iterable<String> courseIds, {
  int size = 30,
}) {
  if (size <= 0) {
    throw ArgumentError.value(size, 'size', 'Must be positive.');
  }

  final values = courseIds
      .map((id) => id.trim())
      .where((id) => id.isNotEmpty)
      .toSet()
      .toList()
    ..sort();

  final chunks = <List<String>>[];
  for (var start = 0; start < values.length; start += size) {
    final end = start + size < values.length ? start + size : values.length;
    chunks.add(values.sublist(start, end));
  }
  return chunks;
}

class CampusProvider extends ChangeNotifier {
  @visibleForTesting
  CampusProvider.forTest();

  @visibleForTesting
  void seedAcademicResultsForTest({
    List<SemesterResult> results = const [],
    List<PublishedComponentMark> componentMarks = const [],
  }) {
    _results = results;
    _componentMarks = componentMarks;
    notifyListeners();
  }

  @visibleForTesting
  void setAcademicUserKeyForTest(String key) {
    _academicUserKey = key;
  }

  @visibleForTesting
  void seedRoutinesForTest(List<RoutineItem> routines) {
    _allRoutines = List<RoutineItem>.from(routines);
    notifyListeners();
  }

  @visibleForTesting
  void seedNoticesForTest(List<NoticeModel> notices) {
    _notices = List<NoticeModel>.from(notices);
    notifyListeners();
  }

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  List<CourseModel> _courses = [];
  List<RoutineItem> _allRoutines = [];
  List<NoticeModel> _notices = [];
  final List<NoteModel> _notes = [];
  List<CourseAttendance> _attendance = [];
  List<SemesterResult> _results = [];
  List<PublishedComponentMark> _componentMarks = [];

  // Community
  List<CommunityPost> _communityPosts = [];
  List<CommunityPost> _generalCommunityPosts = [];
  List<CommunityPost> _departmentCommunityPosts = [];

  // Firestore subscriptions
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _coursesSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _routinesSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _noticesSubscription;
  StreamSubscription<User?>? _authStateSubscription;

  final List<StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
      _communitySubscriptions = [];

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _attendanceSubscription;

  final List<StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
      _attendanceChunkSubscriptions = [];

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _resultsSubscription;

  final List<StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
      _resultsChunkSubscriptions = [];

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _componentMarksSubscription;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _rosterSubscription;

  String? _academicUserKey;
  String? _rosterUserKey;
  String? _communityUserKey;
  final List<StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
      _rosterCourseSubscriptions = [];

  final Map<String, List<StudentAttendanceEntry>> _approvedRosterByCourse = {};

  List<StudentAttendanceEntry> _studentRoster = [];

  // Per-student attendance percentage for the currently selected roster.
  final Map<String, double?> _rosterAttendancePercentages = {};

  final bool _isLoading = false;

  // Getters
  List<CourseModel> get courses => _courses;
  List<NoticeModel> get notices => _notices;
  List<NoteModel> get notes => _notes;
  List<CourseAttendance> get attendance => _attendance;
  List<SemesterResult> get results => _results;
  List<PublishedComponentMark> get componentMarks => _componentMarks;
  List<CommunityPost> get communityPosts => _communityPosts;
  List<StudentAttendanceEntry> get studentRoster => _studentRoster;

  double? getRosterAttendancePercentage(StudentAttendanceEntry student) {
    final key =
        student.studentUid.isNotEmpty ? student.studentUid : student.studentId;
    return _rosterAttendancePercentages[key];
  }

  bool get isLoading => _isLoading;

  CampusProvider() {
    _initFirestoreListeners();
    _authStateSubscription =
        FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user == null) {
        _noticesSubscription?.cancel();
        _noticesSubscription = null;
        _notices = [];
        notifyListeners();
      } else {
        _configureNoticeListener(user.uid);
      }
    });
  }

  String? _noticeListenerUid;

  Future<void> _configureNoticeListener(String uid) async {
    _noticeListenerUid = uid;

    try {
      final profile =
          await _db.collection(AppConstants.colUsers).doc(uid).get();

      if (_noticeListenerUid != uid) return;

      final role =
          (profile.data()?['role'] ?? '').toString().trim().toLowerCase();

      final isStudentOrCr = role == 'student' ||
          role == 'cr' ||
          role == 'class representative (cr)';

      final isTeacher = role == 'teacher';

      Query<Map<String, dynamic>> query =
          _db.collection(AppConstants.colNotifications);

      if (isStudentOrCr) {
        // Student + CR
        query = query.where(
          'audience',
          whereIn: const [
            'students_cr',
            'students_cr_teachers',
            'everyone',
          ],
        );
      } else if (isTeacher) {
        // Teacher
        query = query.where(
          'audience',
          whereIn: const [
            'students_cr_teachers',
            'everyone',
            'teachers_admins',
          ],
        );
      } else {
        // Program Coordinator + Department Admin + Super Admin
        query = query.where(
          'audience',
          whereIn: const [
            'everyone',
            'teachers_admins',
          ],
        );
      }

      // Super Admin keeps cross-department access. Every other role must
      // constrain the query to its own department (or the All scope), matching
      // the Firestore read rule. No semester filter is applied.
      if (role != 'super admin') {
        final userDepartment =
            (profile.data()?['department'] ?? '').toString().trim();
        final visibleDepartments = <String>{'All', 'all', 'ALL'};

        if (userDepartment.isNotEmpty) {
          if (['cse', 'bsc in cse'].contains(userDepartment.toLowerCase())) {
            visibleDepartments.addAll(
              const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'],
            );
          } else {
            visibleDepartments.add(userDepartment);
          }
        }

        query = query.where(
          'department',
          whereIn: visibleDepartments.toList(),
        );
      }

      await _noticesSubscription?.cancel();

      if (_noticeListenerUid != uid) return;

      _noticesSubscription = query.snapshots().listen(
        (snapshot) {
          _notices = snapshot.docs
              .map(
                (doc) => NoticeModel.fromMap(doc.data(), doc.id),
              )
              .toList()
            ..sort((a, b) {
              final aTime = a.createdAt?.millisecondsSinceEpoch ?? 0;
              final bTime = b.createdAt?.millisecondsSinceEpoch ?? 0;

              return bTime.compareTo(aTime);
            });

          notifyListeners();
        },
        onError: (error) {
          debugPrint('Notices listener error: $error');
        },
      );
    } catch (error) {
      debugPrint('Could not configure role-filtered notices: $error');

      _notices = [];
      notifyListeners();
    }
  }

  // ============================================================
  // HELPER METHODS
  // ============================================================

  int _toInt(dynamic value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  double _toDouble(dynamic value, {double fallback = 0}) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? fallback;
  }

  // ============================================================
  // FIRESTORE LISTENERS
  // ============================================================

  void _initFirestoreListeners() {
    try {
      // --------------------------------------------------------
      // COURSES
      // --------------------------------------------------------

      _coursesSubscription =
          _db.collection(AppConstants.colCourses).snapshots().listen(
        (snap) {
          debugPrint('COURSES SNAPSHOT: ${snap.docs.length} documents');

          for (final doc in snap.docs) {
            debugPrint('COURSE DATA: ${doc.id} => ${doc.data()}');
          }

          _courses = snap.docs.map((doc) {
            final data = doc.data();

            return CourseModel(
              id: doc.id,
              code: (data['code'] ?? '').toString(),
              title: (data['title'] ?? '').toString(),
              credits: _toInt(data['credits'], fallback: 3),
              department: (data['department'] ?? 'BSc in CSE').toString(),
              teacher: (data['teacher'] ?? '').toString(),
              teacherUid: (data['teacherUid'] ?? '').toString(),
              semester: (data['semester'] ?? '4th Semester').toString(),
              colorCategory: (data['colorCategory'] ?? 'blue').toString(),
              attendanceRate: _toInt(data['attendanceRate'], fallback: 0),
              letterGrade: (data['letterGrade'] ?? 'Pending').toString(),
              syllabusSummary: (data['syllabusSummary'] ?? '').toString(),
            );
          }).toList();

          notifyListeners();
        },
        onError: (error) {
          debugPrint('Courses listener error: $error');
        },
      );

      // --------------------------------------------------------
      // ROUTINES
      // --------------------------------------------------------

      _routinesSubscription =
          _db.collection(AppConstants.colRoutines).snapshots().listen(
        (snap) {
          _allRoutines = snap.docs.map((doc) {
            final data = doc.data();

            return RoutineItem(
              id: doc.id,
              dayOfWeek: (data['dayOfWeek'] ?? 'Mon').toString(),
              dayNumber: _toInt(data['dayNumber'], fallback: 1),
              startTime: (data['startTime'] ?? '09:00').toString(),
              endTime: (data['endTime'] ?? '10:30').toString(),
              timeLabel: (data['timeLabel'] ?? '09:00 - 10:30 AM').toString(),
              courseCode: (data['courseCode'] ?? '').toString(),
              courseName: (data['courseName'] ?? '').toString(),
              room: (data['room'] ?? '').toString(),
              building: (data['building'] ?? 'Building 2').toString(),
              teacher: (data['teacher'] ?? '').toString(),
              colorCategory: (data['colorCategory'] ?? 'blue').toString(),
              department: (data['department'] ?? 'BSc in CSE').toString(),
              semester: (data['semester'] ?? '4th Semester').toString(),
              section: (data['section'] ?? 'Section A').toString(),
              courseId: (data['courseId'] ?? '').toString(),
              teacherUid: (data['teacherUid'] ?? '').toString(),
            );
          }).toList();

          notifyListeners();
        },
        onError: (error) {
          debugPrint('Routines listener error: $error');
        },
      );

      // Notices are configured after Firebase authentication identifies the role.
    } catch (error) {
      debugPrint('Firestore listener initialization error: $error');
    }
  }
  // COURSE ENROLLMENT
  // ============================================================

  Future<void> requestCourseEnrollment({
    required UserModel student,
    required CourseModel course,
  }) async {
    if (student.role != UserRole.student && student.role != UserRole.cr) {
      throw Exception('Only students can request course enrollment.');
    }

    final studentDepartment = student.department.trim().toLowerCase();

    final courseDepartment = course.department.trim().toLowerCase();

    final sameDepartment = (studentDepartment == 'cse' ||
                studentDepartment == 'bsc in cse') &&
            (courseDepartment == 'cse' || courseDepartment == 'bsc in cse') ||
        studentDepartment == courseDepartment;

    final sameSemester = student.semester.trim().toLowerCase() ==
        course.semester.trim().toLowerCase();

    if (!sameDepartment || !sameSemester) {
      throw Exception(
        'You can only request courses from your own department and semester.',
      );
    }

    final enrollmentId = '${course.id}_${student.uid}'.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '_',
    );

    final enrollmentRef =
        _db.collection(AppConstants.colCourseEnrollments).doc(enrollmentId);

    await _db.runTransaction((transaction) async {
      final existing = await transaction.get(enrollmentRef);

      if (existing.exists) {
        final status = existing.data()?['status'];

        if (status == 'pending') {
          throw Exception('Your enrollment request is already pending.');
        }

        if (status == 'approved') {
          throw Exception('You are already enrolled in this course.');
        }
      }

      final enrollment = CourseEnrollmentModel(
        id: enrollmentId,
        courseId: course.id,
        courseCode: course.code,
        courseTitle: course.title,
        studentUid: student.uid,
        studentId: student.studentId,
        studentName: student.name,
        department: student.department,
        semester: student.semester,
        status: 'pending',
      );

      transaction.set(enrollmentRef, {
        ...enrollment.toMap(),
        'photoUrl': student.photoUrl,
        'requestedAt': FieldValue.serverTimestamp(),
        'reviewedAt': null,
        'reviewedBy': '',
      });
    });

    notifyListeners();
  }

  Future<void> reviewCourseEnrollment({
    required String enrollmentId,
    required String status,
    required String reviewedBy,
  }) async {
    if (status != 'approved' && status != 'rejected') {
      throw Exception('Invalid enrollment decision.');
    }

    if (reviewedBy.trim().isEmpty) {
      throw Exception('Reviewer UID is required.');
    }

    await _db
        .collection(AppConstants.colCourseEnrollments)
        .doc(enrollmentId)
        .update({
      'status': status,
      'reviewedBy': reviewedBy,
      'reviewedAt': FieldValue.serverTimestamp(),
    });

    notifyListeners();
  }

  // ============================================================
  // LIVE ACADEMIC RECORDS
  // ============================================================

  Future<void> watchAcademicRecordsForUser(UserModel user) async {
    final key =
        '${user.uid}_${user.role.name}_${user.studentId}_${user.department}_${user.semester}';

    if (_academicUserKey == key) return;

    _academicUserKey = key;

    _attendance = [];
    _results = [];
    _componentMarks = [];

    _attendanceSubscription?.cancel();
    _resultsSubscription?.cancel();
    _componentMarksSubscription?.cancel();

    for (final subscription in _attendanceChunkSubscriptions) {
      subscription.cancel();
    }
    _attendanceChunkSubscriptions.clear();

    for (final subscription in _resultsChunkSubscriptions) {
      subscription.cancel();
    }
    _resultsChunkSubscriptions.clear();

    notifyListeners();

    Set<String> teacherCourseIds = {};
    Set<String> teacherCourseCodes = {};
    List<List<String>> teacherCourseIdChunks = const [];
    if (user.role == UserRole.teacher) {
      try {
        final assignedCourses = await _db
            .collection(AppConstants.colCourses)
            .where('teacherUid', isEqualTo: user.uid)
            .get();
        if (_academicUserKey != key) return;
        teacherCourseIds = assignedCourses.docs.map((doc) => doc.id).toSet();
        teacherCourseCodes = assignedCourses.docs
            .map((doc) => (doc.data()['code'] ?? '').toString().toUpperCase())
            .where((code) => code.isNotEmpty)
            .toSet();
      } catch (error) {
        debugPrint('Could not load teacher assigned courses: $error');
        return;
      }
      if (teacherCourseIds.isEmpty) {
        _attendance = [];
        _results = [];
        notifyListeners();
        return;
      }
      teacherCourseIdChunks = chunkCourseIds(teacherCourseIds);
    }

    // ----------------------------------------------------------
    // ATTENDANCE QUERY
    // ----------------------------------------------------------

    void applyAttendanceRows(Iterable<Map<String, dynamic>> rows) {
      final grouped = <String, List<Map<String, dynamic>>>{};

      for (final data in rows) {
        final code = (data['courseCode'] ?? '').toString();
        if (user.role == UserRole.teacher &&
            !teacherCourseCodes.contains(code.toUpperCase())) {
          continue;
        }

        if (code.isNotEmpty) {
          grouped.putIfAbsent(code, () => []).add(data);
        }
      }

      _attendance = grouped.entries.map((entry) {
        final rows = entry.value;

        final history = rows.map((row) {
          final savedStatus = (row['attendanceStatus'] ?? '').toString();
          final status = savedStatus == 'Present' ||
                  savedStatus == 'Late' ||
                  savedStatus == 'Cancelled'
              ? savedStatus
              : (row['isPresent'] == true ? 'Present' : 'Absent');
          return AttendanceDayEntry(
            date: (row['date'] ?? '').toString(),
            status: status,
            topic: (row['topic'] ?? '').toString(),
          );
        }).toList()
          ..sort((a, b) => b.date.compareTo(a.date));

        final stats = attendanceStatsForRows(rows);

        final routineTeacher = getRoutinesForUser(user)
            .where((routine) =>
                routine.courseCode.trim().toUpperCase() ==
                entry.key.trim().toUpperCase())
            .map((routine) => routine.teacher.trim())
            .firstWhere(
              (name) => name.isNotEmpty,
              orElse: () => '',
            );
        final savedTeacher =
            (rows.first['teacherName'] ?? '').toString().trim();

        return CourseAttendance(
          courseCode: entry.key,
          courseName: (rows.first['courseName'] ?? entry.key).toString(),
          totalClasses: stats.heldClasses,
          attendedClasses: stats.attendedClasses,
          teacherName: savedTeacher.isNotEmpty ? savedTeacher : routineTeacher,
          history: history,
        );
      }).toList()
        ..sort((a, b) => a.courseCode.compareTo(b.courseCode));

      notifyListeners();
    }

    if (user.role == UserRole.teacher) {
      // Merge one snapshot per <=30-course chunk, keyed by document ID so a
      // record cannot be duplicated when chunks are combined.
      final attendanceByChunk = <int, Map<String, Map<String, dynamic>>>{};

      for (var chunkIndex = 0;
          chunkIndex < teacherCourseIdChunks.length;
          chunkIndex++) {
        final chunk = teacherCourseIdChunks[chunkIndex];
        final chunkQuery = _db
            .collection(AppConstants.colAttendance)
            .where('courseId', whereIn: chunk);

        final subscription = chunkQuery.snapshots().listen(
          (snapshot) {
            if (_academicUserKey != key) return;
            attendanceByChunk[chunkIndex] = {
              for (final doc in snapshot.docs) doc.id: doc.data(),
            };
            applyAttendanceRows(
              attendanceByChunk.values.expand((rows) => rows.values),
            );
          },
          onError: (error) {
            debugPrint('Attendance stream error: $error');
          },
        );

        _attendanceChunkSubscriptions.add(subscription);
      }
    } else {
      Query<Map<String, dynamic>> attendanceQuery =
          _db.collection(AppConstants.colAttendance);

      if (user.role == UserRole.student || user.role == UserRole.cr) {
        attendanceQuery =
            attendanceQuery.where('studentId', isEqualTo: user.studentId);
      } else if (user.role == UserRole.programCoordinator) {
        final isCse = ['cse', 'bsc in cse'].contains(
          user.department.trim().toLowerCase(),
        );
        attendanceQuery = isCse
            ? attendanceQuery.where('department',
                whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
            : attendanceQuery.where('department', isEqualTo: user.department);
      }

      _attendanceSubscription = attendanceQuery.snapshots().listen(
        (snapshot) {
          applyAttendanceRows(snapshot.docs.map((doc) => doc.data()));
        },
        onError: (error) {
          debugPrint('Attendance stream error: $error');
        },
      );
    }

    // ----------------------------------------------------------
    // RESULTS
    // ----------------------------------------------------------
    // Student/CR published final results are loaded via the authenticated
    // Worker API (UID-authoritative). This avoids a direct Firestore
    // results query that is not query-provable under current rules.
    // Teacher/Coordinator results keep the existing Firestore stream.
    if (user.role == UserRole.student || user.role == UserRole.cr) {
      _resultsSubscription?.cancel();
      _resultsSubscription = null;
      final results = await _loadPublishedResults(user.uid,
          fallbackSemester: user.semester);
      if (_academicUserKey != key) return;
      _results = results;
      notifyListeners();
    } else if (user.role == UserRole.teacher) {
      // Merge one snapshot per <=30-course chunk, keyed by document ID so a
      // record cannot be duplicated when chunks are combined.
      final resultsByChunk = <int, Map<String, Map<String, dynamic>>>{};
      var resultsErrored = false;

      void applyResultsRows(Iterable<Map<String, dynamic>> rows) {
        final grouped = <String, List<Map<String, dynamic>>>{};

        for (final data in rows) {
          final semester = (data['semester'] ?? user.semester).toString();
          grouped.putIfAbsent(semester, () => []).add(data);
        }

        _results = _groupResultsBySemester(grouped);
        notifyListeners();
      }

      for (var chunkIndex = 0;
          chunkIndex < teacherCourseIdChunks.length;
          chunkIndex++) {
        final chunk = teacherCourseIdChunks[chunkIndex];
        final chunkQuery = _db
            .collection(AppConstants.colResults)
            .where('courseId', whereIn: chunk);

        final subscription = chunkQuery.snapshots().listen(
          (snapshot) {
            if (_academicUserKey != key || resultsErrored) return;
            resultsByChunk[chunkIndex] = {
              for (final doc in snapshot.docs) doc.id: doc.data(),
            };
            applyResultsRows(
              resultsByChunk.values.expand((rows) => rows.values),
            );
          },
          onError: (error) {
            if (_academicUserKey != key) return;
            debugPrint('Results stream error: $error');
            resultsErrored = true;
            _results = [];
            notifyListeners();
          },
        );

        _resultsChunkSubscriptions.add(subscription);
      }
    } else {
      Query<Map<String, dynamic>> resultsQuery =
          _db.collection(AppConstants.colResults);

      if (user.role == UserRole.programCoordinator) {
        final isCse = ['cse', 'bsc in cse'].contains(
          user.department.trim().toLowerCase(),
        );
        resultsQuery = isCse
            ? resultsQuery.where('department',
                whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
            : resultsQuery.where('department', isEqualTo: user.department);
      }

      _resultsSubscription = resultsQuery.snapshots().listen((snapshot) {
        final grouped = <String, List<Map<String, dynamic>>>{};

        for (final doc in snapshot.docs) {
          final data = doc.data();
          final semester = (data['semester'] ?? user.semester).toString();

          grouped.putIfAbsent(semester, () => []).add(data);
        }

        _results = _groupResultsBySemester(grouped);
        notifyListeners();
      }, onError: (error) {
        if (_academicUserKey != key) return;
        debugPrint('Results stream error: $error');
        _results = [];
        notifyListeners();
      });
    }

    // ----------------------------------------------------------
    // PUBLISHED COMPONENT MARKS (students see each component as soon
    // as it is published, even while the overall result is pending).
    // The authenticated Worker endpoint is authoritative for the
    // student's own published marks; it resolves identity by Firebase UID.
    // ----------------------------------------------------------

    if (user.role == UserRole.student || user.role == UserRole.cr) {
      final marks = await _loadPublishedComponentMarks(user.uid);
      if (_academicUserKey != key) return;
      _componentMarks = marks;
      notifyListeners();
    }
  }

  List<SemesterResult> _groupResultsBySemester(
    Map<String, List<Map<String, dynamic>>> grouped,
  ) {
    return grouped.entries.map((entry) {
      final rows = entry.value;
      final grades = rows
          .map(
            (row) => CourseGrade.fromMap({
              ...row,
              // Preserve null/missing component scores so the UI can show
              // "Pending" instead of fabricating zeros.
              'courseCode': (row['courseCode'] ?? '').toString(),
              'courseTitle': (row['courseTitle'] ?? '').toString(),
              'credits': _toInt(row['credits']),
              'letterGrade': (row['letterGrade'] ?? '').toString(),
              'gradePoint': _toDouble(row['gradePoint']),
              'status': (row['status'] ?? '').toString(),
            }),
          )
          .toList();

      return SemesterResult(
        semester: entry.key,
        grades: grades,
      );
    }).toList()
      ..sort(
        (a, b) => _semesterSortValue(b.semester)
            .compareTo(_semesterSortValue(a.semester)),
      );
  }

  @visibleForTesting
  static List<SemesterResult> groupPublishedResultMaps(
    List<Map<String, dynamic>> rows, {
    required String fallbackSemester,
  }) {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final semester = (row['semester'] ?? fallbackSemester).toString();
      grouped.putIfAbsent(semester, () => []).add(row);
    }
    // Reuse the same mapping/sorting rules as the provider.
    int semesterSortValue(String semester) {
      final match = RegExp(r'\d+').firstMatch(semester);
      return int.tryParse(match?.group(0) ?? '') ?? 0;
    }

    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0;
    }

    int toInt(dynamic value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    return grouped.entries.map((entry) {
      final grades = entry.value
          .map(
            (row) => CourseGrade.fromMap({
              ...row,
              'courseCode': (row['courseCode'] ?? '').toString(),
              'courseTitle': (row['courseTitle'] ?? '').toString(),
              'credits': toInt(row['credits']),
              'letterGrade': (row['letterGrade'] ?? '').toString(),
              'gradePoint': toDouble(row['gradePoint']),
              'status': (row['status'] ?? '').toString(),
            }),
          )
          .toList();
      return SemesterResult(semester: entry.key, grades: grades);
    }).toList()
      ..sort(
        (a, b) => semesterSortValue(b.semester)
            .compareTo(semesterSortValue(a.semester)),
      );
  }

  Future<List<SemesterResult>> _loadPublishedResults(
    String studentUid, {
    required String fallbackSemester,
  }) async {
    if (studentUid.trim().isEmpty) return const <SemesterResult>[];

    try {
      final rows = await GradeApiService().getMyPublishedResults();
      return groupPublishedResultMaps(rows, fallbackSemester: fallbackSemester);
    } catch (error) {
      debugPrint('Published results failed: $error');
      // Clear stale results on failure so the UI does not present outdated
      // or another user's data as current.
      return const <SemesterResult>[];
    }
  }

  Future<List<PublishedComponentMark>> _loadPublishedComponentMarks(
    String studentUid,
  ) async {
    if (studentUid.trim().isEmpty) return const <PublishedComponentMark>[];

    try {
      final components = await GradeApiService().getMyPublishedComponents();
      return components
          .map(
            (component) => PublishedComponentMark.fromMap(
              Map<String, dynamic>.from(component),
            ),
          )
          .where((mark) => mark.componentKey.isNotEmpty)
          .toList()
        ..sort((a, b) {
          final byCourse = a.courseCode.compareTo(b.courseCode);
          if (byCourse != 0) return byCourse;
          final aIndex =
              PublishedComponentMark.orderedKeys.indexOf(a.componentKey);
          final bIndex =
              PublishedComponentMark.orderedKeys.indexOf(b.componentKey);
          return aIndex.compareTo(bIndex);
        });
    } catch (error) {
      debugPrint('Published component marks failed: $error');
      // Clear stale marks on failure so the UI does not present outdated
      // component data as current.
      return const <PublishedComponentMark>[];
    }
  }

  int _semesterSortValue(String semester) {
    final match = RegExp(r'\d+').firstMatch(semester);
    return int.tryParse(match?.group(0) ?? '') ?? 0;
  }

  // ============================================================
  // STUDENT ROSTER / ATTENDANCE ACCESS
  // ============================================================

  bool _isTeacherAssignedToCourse(UserModel user, CourseModel course) {
    if (user.role != UserRole.teacher) return false;

    // One course section has exactly one assigned teacher. Routine assignment
    // alone cannot grant attendance access.
    return course.teacherUid == user.uid;
  }

  void watchStudentRoster(
    UserModel user, [
    CourseModel? course,
    DateTime? attendanceDate,
  ]) {
    final selectedDate = attendanceDate ?? DateTime.now();

    final dateKey = '${selectedDate.year.toString().padLeft(4, '0')}-'
        '${selectedDate.month.toString().padLeft(2, '0')}-'
        '${selectedDate.day.toString().padLeft(2, '0')}';

    final key = course == null
        ? '${user.uid}_${user.role.name}_all_courses_$dateKey'
        : '${user.uid}_${course.id}_${user.role.name}_$dateKey';

    if (_rosterUserKey == key) return;

    _rosterUserKey = key;

    _rosterSubscription?.cancel();
    _rosterSubscription = null;

    for (final subscription in _rosterCourseSubscriptions) {
      subscription.cancel();
    }

    _rosterCourseSubscriptions.clear();
    _approvedRosterByCourse.clear();
    _rosterAttendancePercentages.clear();
    _studentRoster = [];

    notifyListeners();

    final canManageAttendance = user.role == UserRole.teacher ||
        user.role == UserRole.programCoordinator ||
        user.role == UserRole.superAdmin;

    if (!canManageAttendance) return;

    if (user.role == UserRole.teacher && course != null) {
      if (!_isTeacherAssignedToCourse(user, course)) {
        debugPrint(
          'Blocked attendance roster: course is not assigned to teacher.',
        );
        return;
      }
    }

    if (course == null) {
      Query<Map<String, dynamic>> courseQuery =
          _db.collection(AppConstants.colCourses);

      if (user.role == UserRole.teacher) {
        courseQuery = courseQuery.where('teacherUid', isEqualTo: user.uid);
      } else if (user.role == UserRole.programCoordinator) {
        final isCse = ['cse', 'bsc in cse'].contains(
          user.department.trim().toLowerCase(),
        );
        courseQuery = isCse
            ? courseQuery.where('department',
                whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
            : courseQuery.where('department', isEqualTo: user.department);
      } else if (user.role != UserRole.superAdmin) {
        return;
      }

      // Listen to the course assignments themselves. This includes courses
      // assigned directly through teacherUid even when no routine exists yet.
      _rosterSubscription = courseQuery.snapshots().listen(
        (snapshot) {
          final courseIds = snapshot.docs
              .map((doc) => doc.id)
              .where((id) => id.trim().isNotEmpty)
              .toSet();
          _listenToApprovedEnrollments(courseIds, selectedDate);
        },
        onError: (error) {
          debugPrint('Student roster course query error: $error');
        },
      );
      return;
    }

    if (user.role == UserRole.programCoordinator) {
      final adminDepartment = user.department.trim().toLowerCase();
      final courseDepartment = course.department.trim().toLowerCase();
      final isCse = ['cse', 'bsc in cse'].contains(adminDepartment);
      final matchesDepartment = isCse
          ? ['cse', 'bsc in cse'].contains(courseDepartment)
          : adminDepartment == courseDepartment;
      if (!matchesDepartment) {
        debugPrint(
          'Blocked attendance roster: course is outside admin department.',
        );
        return;
      }
    }

    _listenToApprovedEnrollments({course.id}, selectedDate);
  }

  Future<List<Map<String, dynamic>>> _loadCourseAttendanceRows(
    CourseModel course,
  ) async {
    QuerySnapshot<Map<String, dynamic>>? snapshot;

    // Primary path (Phase 1 rules): course ownership is the read boundary.
    try {
      snapshot = await _db
          .collection(AppConstants.colAttendance)
          .where('courseId', isEqualTo: course.id)
          .get();
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') {
        debugPrint('Course attendance lookup failed: ${error.code}');
        return [];
      }
      debugPrint(
        'Course-scoped attendance read denied; trying department fallback.',
      );
    } catch (error) {
      debugPrint('Course attendance lookup failed: $error');
      return [];
    }

    // Fallback for the currently deployed pre-Phase-1 rules (or any ruleset
    // that authorizes a Teacher by department). Legacy rows are accepted only
    // when their course association is unambiguous.
    if (snapshot == null) {
      final courseDepartment = course.department.trim();
      if (courseDepartment.isEmpty) return [];

      final isCse =
          ['cse', 'bsc in cse'].contains(courseDepartment.toLowerCase());
      try {
        snapshot = await (isCse
                ? _db.collection(AppConstants.colAttendance).where(
                    'department',
                    whereIn: const [
                      'CSE',
                      'BSc in CSE',
                      'cse',
                      'bsc in cse',
                    ],
                  )
                : _db
                    .collection(AppConstants.colAttendance)
                    .where('department', isEqualTo: courseDepartment))
            .get();
      } on FirebaseException catch (error) {
        debugPrint('Department attendance fallback denied: ${error.code}');
        return [];
      } catch (error) {
        debugPrint('Department attendance fallback failed: $error');
        return [];
      }
    }

    return attendanceRowsForCourse(
      snapshot.docs.map((doc) => doc.data()),
      courseId: course.id,
      courseCode: course.code,
      department: course.department,
      semester: course.semester,
      departmentMatches: _sameDepartment,
    );
  }

  Future<List<StudentAttendanceEntry>> _buildCourseRoster({
    required String courseId,
    required QuerySnapshot<Map<String, dynamic>> enrollmentSnapshot,
    required DateTime attendanceDate,
  }) async {
    CourseModel? course;

    for (final item in _courses) {
      if (item.id == courseId) {
        course = item;
        break;
      }
    }

    if (course == null) {
      try {
        final courseDoc =
            await _db.collection(AppConstants.colCourses).doc(courseId).get();
        if (courseDoc.exists) {
          final data = courseDoc.data() ?? <String, dynamic>{};
          course = CourseModel(
            id: courseDoc.id,
            code: (data['code'] ?? '').toString(),
            title: (data['title'] ?? '').toString(),
            credits: _toInt(data['credits'], fallback: 3),
            department: (data['department'] ?? '').toString(),
            teacher: (data['teacher'] ?? '').toString(),
            teacherUid: (data['teacherUid'] ?? '').toString(),
            semester: (data['semester'] ?? '').toString(),
            colorCategory: (data['colorCategory'] ?? 'blue').toString(),
            attendanceRate: _toInt(data['attendanceRate'], fallback: 0),
            letterGrade: (data['letterGrade'] ?? 'Pending').toString(),
            syllabusSummary: (data['syllabusSummary'] ?? '').toString(),
          );
        }
      } catch (error) {
        debugPrint('Roster course lookup failed for $courseId: $error');
      }
    }

    if (course == null) {
      debugPrint('Roster course not found: $courseId');
      return [];
    }

    final selectedDateKey = '${attendanceDate.year.toString().padLeft(4, '0')}-'
        '${attendanceDate.month.toString().padLeft(2, '0')}-'
        '${attendanceDate.day.toString().padLeft(2, '0')}';

    final courseRows = await _loadCourseAttendanceRows(course);

    // Older enrollment documents may not contain photoUrl. Resolve the
    // student's current profile photo as a backward-compatible fallback.
    final photoByUid = <String, String>{};
    final missingPhotoUids = enrollmentSnapshot.docs
        .where(
            (doc) => (doc.data()['photoUrl'] ?? '').toString().trim().isEmpty)
        .map((doc) => (doc.data()['studentUid'] ?? '').toString().trim())
        .where((uid) => uid.isNotEmpty)
        .toSet();
    await Future.wait(missingPhotoUids.map((uid) async {
      try {
        final profile =
            await _db.collection(AppConstants.colUsers).doc(uid).get();
        final photo = (profile.data()?['photoUrl'] ?? '').toString().trim();
        if (photo.isNotEmpty) photoByUid[uid] = photo;
      } catch (error) {
        debugPrint('Could not resolve profile photo for $uid: $error');
      }
    }));

    final students = <StudentAttendanceEntry>[];

    for (final enrollmentDoc in enrollmentSnapshot.docs) {
      final data = enrollmentDoc.data();

      final uid = (data['studentUid'] ?? '').toString().trim();
      final studentId = (data['studentId'] ?? '').toString().trim();

      final name = (data['studentName'] ?? 'Unknown').toString();
      final enrollmentPhoto = (data['photoUrl'] ?? '').toString().trim();
      final photoUrl = enrollmentPhoto.isNotEmpty
          ? enrollmentPhoto
          : (photoByUid[uid] ?? '');

      final studentRows = courseRows
          .where(
            (row) => attendanceRowMatchesStudent(
              row,
              studentUid: uid,
              studentId: studentId,
            ),
          )
          .toList();

      final stats = attendanceStatsForRows(studentRows);

      final percentageKey = uid.isNotEmpty ? uid : studentId;

      if (percentageKey.isNotEmpty) {
        if (stats.hasHistory) {
          _rosterAttendancePercentages[percentageKey] = stats.percentage;
        } else {
          _rosterAttendancePercentages.remove(percentageKey);
        }
      }

      var selectedStatus = 'Unmarked';
      for (final row in studentRows) {
        final rowDate = (row['date'] ?? '').toString().trim();
        if (rowDate != selectedDateKey) continue;

        final savedStatus = (row['attendanceStatus'] ?? '').toString().trim();
        const validStatuses = ['Present', 'Absent', 'Late', 'Cancelled'];
        selectedStatus = validStatuses.contains(savedStatus)
            ? savedStatus
            : (row['isPresent'] == true ? 'Present' : 'Absent');
      }

      students.add(
        StudentAttendanceEntry(
          studentUid: uid,
          studentId: studentId,
          studentName: name,
          rollNumber: studentId,
          photoUrl: photoUrl,
          status: selectedStatus,
        ),
      );
    }

    students.sort((a, b) => a.rollNumber.compareTo(b.rollNumber));

    return students;
  }

  void _listenToApprovedEnrollments(
    Set<String> courseIds,
    DateTime attendanceDate,
  ) {
    for (final subscription in _rosterCourseSubscriptions) {
      subscription.cancel();
    }

    _rosterCourseSubscriptions.clear();
    _approvedRosterByCourse.clear();
    _rosterAttendancePercentages.clear();
    _studentRoster = [];

    notifyListeners();

    if (courseIds.isEmpty) return;

    for (final courseId in courseIds) {
      final subscription = _db
          .collection(AppConstants.colCourseEnrollments)
          .where('courseId', isEqualTo: courseId)
          .where('status', isEqualTo: 'approved')
          .snapshots()
          .listen(
        (snapshot) async {
          try {
            final courseStudents = await _buildCourseRoster(
              courseId: courseId,
              enrollmentSnapshot: snapshot,
              attendanceDate: attendanceDate,
            );

            _approvedRosterByCourse[courseId] = courseStudents;

            final uniqueStudents = <String, StudentAttendanceEntry>{};

            for (final students in _approvedRosterByCourse.values) {
              for (final student in students) {
                final key = student.studentUid.isNotEmpty
                    ? student.studentUid
                    : student.studentId;

                if (key.isNotEmpty) {
                  uniqueStudents[key] = student;
                }
              }
            }

            _studentRoster = uniqueStudents.values.toList()
              ..sort((a, b) => a.rollNumber.compareTo(b.rollNumber));

            notifyListeners();
          } catch (error) {
            debugPrint('Build approved roster error for $courseId: $error');
          }
        },
        onError: (error) {
          debugPrint('Approved enrollment error for $courseId: $error');
        },
      );

      _rosterCourseSubscriptions.add(subscription);
    }
  }

  // ============================================================
  // COMMUNITY: REAL-TIME FEED
  // ============================================================

  void watchCommunityForUser(UserModel user) {
    final userKey = '${user.uid}_${user.department}';

    if (_communityUserKey == userKey) return;

    _communityUserKey = userKey;

    for (final subscription in _communitySubscriptions) {
      subscription.cancel();
    }

    _communitySubscriptions.clear();

    _generalCommunityPosts = [];
    _departmentCommunityPosts = [];
    _communityPosts = [];

    notifyListeners();

    final collection = _db.collection(AppConstants.colCommunity);

    // General posts: all logged-in users.
    final generalSubscription =
        collection.where('postType', isEqualTo: 'general').snapshots().listen(
      (snapshot) {
        _generalCommunityPosts = snapshot.docs
            .map((doc) => CommunityPost.fromMap(doc.data(), doc.id))
            .toList();

        _mergeCommunityPosts();
      },
      onError: (error) {
        debugPrint('General community listener error: $error');
      },
    );

    // Department announcements: own department only.
    final departmentSubscription = collection
        .where('postType', isEqualTo: 'announcement')
        .where('department', isEqualTo: user.department)
        .snapshots()
        .listen(
      (snapshot) {
        _departmentCommunityPosts = snapshot.docs
            .map((doc) => CommunityPost.fromMap(doc.data(), doc.id))
            .toList();

        _mergeCommunityPosts();
      },
      onError: (error) {
        debugPrint('Department community listener error: $error');
      },
    );

    _communitySubscriptions.add(generalSubscription);
    _communitySubscriptions.add(departmentSubscription);
  }

  void _mergeCommunityPosts() {
    final combined = [
      ..._generalCommunityPosts,
      ..._departmentCommunityPosts,
    ];

    combined.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }

      return b.createdAt.compareTo(a.createdAt);
    });

    _communityPosts = combined;

    notifyListeners();
  }

  // ============================================================
  // COMMUNITY: CREATE POST
  // ============================================================

  Future<void> addCommunityPost({
    required String authorId,
    required String authorName,
    required String authorRole,
    required String authorDepartment,
    String authorPhotoUrl = '',
    required String content,
    required List<String> tags,
    bool isAnnouncement = false,
    String courseCode = '',
  }) async {
    final now = DateTime.now();

    final post = CommunityPost(
      id: '',
      authorId: authorId,
      authorName: authorName,
      authorRole: authorRole,
      authorDepartment: authorDepartment,
      authorPhotoUrl: authorPhotoUrl,
      content: content,
      postType: isAnnouncement ? 'announcement' : 'general',
      timestamp: 'Just now',
      createdAt: now,
      tags: tags,
      courseCode: courseCode,
    );

    await _db.collection(AppConstants.colCommunity).add(post.toMap());
  }

  // ============================================================
  // COMMUNITY: LIKE / UNLIKE
  // ============================================================

  Future<void> toggleCommunityLike({
    required String postId,
    required String userId,
  }) async {
    final ref = _db.collection(AppConstants.colCommunity).doc(postId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);

      if (!snapshot.exists) {
        throw Exception('Post not found.');
      }

      final data = snapshot.data()!;
      final likedBy = List<String>.from(data['likedBy'] ?? []);

      if (likedBy.contains(userId)) {
        transaction.update(ref, {
          'likedBy': FieldValue.arrayRemove([userId]),
        });
      } else {
        transaction.update(ref, {
          'likedBy': FieldValue.arrayUnion([userId]),
        });
      }
    });
  }

  // ============================================================
  // COMMUNITY: EDIT POST
  // ============================================================

  Future<void> editCommunityPost({
    required String postId,
    required String content,
    required List<String> tags,
  }) async {
    await _db.collection(AppConstants.colCommunity).doc(postId).update({
      'content': content,
      'tags': tags,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ============================================================
  // COMMUNITY: DELETE POST
  // ============================================================

  Future<void> deleteCommunityPost(String postId) async {
    await _db.collection(AppConstants.colCommunity).doc(postId).delete();
  }

  // ============================================================
  // COMMUNITY: COMMENTS
  // ============================================================

  Future<void> addCommunityComment({
    required String postId,
    required String userId,
    required String userName,
    required String userRole,
    String authorPhotoUrl = '',
    required String content,
  }) async {
    final postRef = _db.collection(AppConstants.colCommunity).doc(postId);
    final commentRef = postRef.collection('comments').doc();

    final batch = _db.batch();

    batch.set(commentRef, {
      'authorId': userId,
      'authorName': userName,
      'authorRole': userRole,
      'authorPhotoUrl': authorPhotoUrl,
      'content': content,
      'createdAt': FieldValue.serverTimestamp(),
    });

    batch.update(postRef, {
      'commentsCount': FieldValue.increment(1),
    });

    await batch.commit();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> communityCommentsStream(
    String postId,
  ) {
    return _db
        .collection(AppConstants.colCommunity)
        .doc(postId)
        .collection('comments')
        .orderBy('createdAt')
        .snapshots();
  }

  // ============================================================
  // ROUTINES
  // ============================================================

  /// Every routine in the institution. Used for room/teacher/class conflict
  /// detection before a class is scheduled.
  List<RoutineItem> get allRoutines =>
      List<RoutineItem>.unmodifiable(_allRoutines);

  List<RoutineItem> getRoutinesForUser(UserModel user) {
    final isStudentOrCr =
        user.role == UserRole.student || user.role == UserRole.cr;

    List<RoutineItem> filtered;

    if (isStudentOrCr) {
      filtered = _allRoutines
          .where(
            (routine) =>
                _sameDepartment(routine.department, user.department) &&
                routine.semester.trim().toLowerCase() ==
                    user.semester.trim().toLowerCase(),
          )
          .toList();
    } else if (user.role == UserRole.teacher) {
      filtered = _allRoutines
          .where(
            (routine) => routine.teacherUid == user.uid,
          )
          .toList();
    } else if (user.role == UserRole.programCoordinator) {
      filtered = _allRoutines
          .where(
            (routine) =>
                routine.department.trim().toLowerCase() ==
                user.department.trim().toLowerCase(),
          )
          .toList();
    } else {
      filtered = List<RoutineItem>.from(_allRoutines);
    }

    filtered.sort((a, b) {
      final dayCompare = a.dayOfWeekIndex().compareTo(b.dayOfWeekIndex());

      if (dayCompare != 0) return dayCompare;

      return a
          .startMinutesFromMidnight()
          .compareTo(b.startMinutesFromMidnight());
    });

    return filtered;
  }

  // ============================================================
  // NOTES
  // ============================================================

  Future<void> addNote({
    required String title,
    required String courseCode,
    required String uploaderName,
    required String uploaderRole,
    required String department,
    required String semester,
    required String fileType,
    required String fileSize,
  }) async {
    final note = NoteModel(
      id: 'note_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      courseCode: courseCode,
      uploaderName: uploaderName,
      uploaderRole: uploaderRole,
      uploadDate: 'Today',
      fileType: fileType,
      fileSize: fileSize,
      department: department,
      semester: semester,
      downloadCount: 1,
      commentCount: 0,
    );

    _notes.insert(0, note);
    notifyListeners();

    try {
      await _db.collection(AppConstants.colNotes).add(note.toMap());
    } catch (error) {
      debugPrint('Add note error: $error');
    }
  }

  // ============================================================
  // REFRESH NOTICES
  // ============================================================

  Future<void> refreshNotices() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await _configureNoticeListener(uid);
  }

  // ============================================================
  // NOTICES: ADD
  // ============================================================

  Future<void> addNotice({
    required String title,
    required String department,
    required String category,
    required String content,
    required bool isImportant,
    required String author,
    required String creatorUid,
    required String creatorRole,
    String? audience,
  }) async {
    final now = DateTime.now();
    final normalizedRole = creatorRole.trim().toLowerCase();
    final notice = NoticeModel(
      id: 'n_${now.millisecondsSinceEpoch}',
      title: title,
      department: department,
      date: _formatNoticeDate(now),
      category: category,
      content: content,
      isImportant: isImportant,
      author: author,
      creatorUid: creatorUid,
      creatorRole: creatorRole.trim().toLowerCase() == 'cr' ||
              creatorRole.trim().toLowerCase() == 'class representative (cr)'
          ? 'CR'
          : creatorRole,
      audience: normalizedRole == 'cr' ||
              normalizedRole == 'class representative (cr)'
          ? 'students_cr'
          : normalizedRole == 'teacher'
              ? 'students_cr_teachers'
              : audience ?? 'everyone',
      createdAt: now,
    );

    await _db.collection(AppConstants.colNotifications).add({
      ...notice.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateNotice({
    required String noticeId,
    required String title,
    required String category,
    required String content,
    required bool isImportant,
  }) async {
    await _db.collection(AppConstants.colNotifications).doc(noticeId).update({
      'title': title,
      'category': category,
      'content': content,
      'isImportant': isImportant,
      'date': _formatNoticeDate(DateTime.now()),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteNotice(String noticeId) async {
    await _db.collection(AppConstants.colNotifications).doc(noticeId).delete();
  }

  String _formatNoticeDate(DateTime value) {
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
    return '${value.day.toString().padLeft(2, '0')} '
        '${months[value.month - 1]} ${value.year}';
  }

  // ============================================================
  // BULK ENROLLMENT APPROVAL
  // ============================================================

  /// Approves multiple pending enrollment requests in batches. Each request
  /// is validated against the reviewer's department/semester scope before any
  /// write. Firestore batches are capped at 500 operations; larger selections
  /// are committed in chunks. Returns the identities that failed so the UI can
  /// report partial failures.
  Future<BulkEnrollmentResult> bulkApproveEnrollments({
    required UserModel reviewer,
    required List<String> enrollmentIds,
  }) async {
    if (reviewer.role != UserRole.programCoordinator &&
        reviewer.role != UserRole.superAdmin) {
      throw Exception('Only administrators can approve enrollments.');
    }
    if (enrollmentIds.isEmpty) {
      return const BulkEnrollmentResult(approved: 0, failed: {});
    }

    final uniqueIds = enrollmentIds.toSet().toList();
    final failed = <String, String>{};
    var approved = 0;

    for (var index = 0; index < uniqueIds.length; index += 400) {
      final chunk = uniqueIds.skip(index).take(400).toList();
      final batch = _db.batch();
      var operations = 0;

      for (final id in chunk) {
        try {
          final ref = _db.collection(AppConstants.colCourseEnrollments).doc(id);
          final snapshot = await ref.get();
          final data = snapshot.data();

          if (!snapshot.exists || data == null) {
            failed[id] = 'Enrollment request not found.';
            continue;
          }
          if (data['status'] != 'pending') {
            failed[id] = 'Request is already ${data['status']}.';
            continue;
          }

          final department = (data['department'] ?? '').toString();
          final semester = (data['semester'] ?? '').toString();
          final courseId = (data['courseId'] ?? '').toString();

          if (reviewer.role == UserRole.programCoordinator &&
              !_sameDepartment(reviewer.department, department)) {
            failed[id] = 'Outside your department.';
            continue;
          }
          if (semester.trim().isEmpty) {
            failed[id] = 'Missing semester.';
            continue;
          }
          if (courseId.trim().isEmpty) {
            failed[id] = 'Missing course reference.';
            continue;
          }

          final courseSnapshot =
              await _db.collection(AppConstants.colCourses).doc(courseId).get();
          final course = courseSnapshot.data();
          if (!courseSnapshot.exists || course == null) {
            failed[id] = 'The course no longer exists.';
            continue;
          }
          if (!_sameDepartment(
            (course['department'] ?? '').toString(),
            department,
          )) {
            failed[id] = 'Course department does not match the request.';
            continue;
          }
          if ((course['semester'] ?? '').toString() != semester) {
            failed[id] = 'Course semester does not match the request.';
            continue;
          }

          batch.update(ref, {
            'status': 'approved',
            'reviewedBy': reviewer.uid,
            'reviewedAt': FieldValue.serverTimestamp(),
          });
          operations++;
        } catch (error) {
          failed[id] = error.toString();
        }
      }

      if (operations > 0) {
        try {
          await batch.commit();
          approved += operations;
        } catch (error) {
          // A batch failure must not discard the remaining chunks; report the
          // affected requests so the caller can retry them individually.
          for (final id in chunk) {
            failed.putIfAbsent(id, () => error.toString());
          }
        }
      }
    }

    notifyListeners();
    return BulkEnrollmentResult(approved: approved, failed: failed);
  }

  bool _sameDepartment(String first, String second) {
    String normalize(String value) {
      final cleaned =
          value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (cleaned == 'cse' || cleaned == 'bscincse') return 'cse';
      return cleaned;
    }

    return normalize(first) == normalize(second);
  }

  // ============================================================
  // IN-APP NOTIFICATIONS (idempotent)
  // ============================================================

  /// Creates a single notification document for [recipientUid]. The caller
  /// supplies a deterministic [key] so repeated or failed submissions cannot
  /// create duplicates.
  Future<void> createUserNotification({
    required String recipientUid,
    required String key,
    required String title,
    required String body,
    String type = 'general',
    Map<String, dynamic> data = const {},
  }) async {
    if (recipientUid.trim().isEmpty) return;
    final safeKey = key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    await _db.collection('userNotifications').doc(safeKey).set({
      'recipientUid': recipientUid,
      'title': title,
      'body': body,
      'type': type,
      'data': data,
      'isRead': false,
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> notifyRoutineAssignment({
    required String teacherUid,
    required String routineId,
    required String courseName,
    required String courseCode,
    required String department,
    required String semester,
    required String timeLabel,
    required String room,
    required String day,
    String action = 'assigned',
  }) async {
    final normalizedAction = action.trim().toLowerCase();
    final verb = switch (normalizedAction) {
      'updated' => 'updated',
      'deleted' => 'deleted',
      _ => 'assigned',
    };
    final title = switch (verb) {
      'updated' => 'Class Routine Updated',
      'deleted' => 'Class Routine Removed',
      _ => 'New Class Routine Assigned',
    };

    await createUserNotification(
      recipientUid: teacherUid,
      // Include action so create/update/delete each produce one notification.
      key: 'routine_${verb}_${routineId}_$teacherUid',
      title: title,
      body: '$courseName ($courseCode) · $department · $semester\n'
          '$day, $timeLabel · Room $room',
      type: 'routine',
      data: {
        'routineId': routineId,
        'courseCode': courseCode,
        'action': verb,
      },
    );
  }

  // ============================================================
  // ATTENDANCE
  // ============================================================

  void setRosterAttendanceStatus(int index, String status) {
    const validStatuses = ['Unmarked', 'Present', 'Absent', 'Late'];
    if (index < 0 || index >= _studentRoster.length) return;
    if (!validStatuses.contains(status)) return;

    _studentRoster[index].status = status;
    notifyListeners();
  }

  // Kept for older widgets that still use the present/absent toggle.
  void toggleRosterAttendance(int index) {
    if (index < 0 || index >= _studentRoster.length) return;
    final current = _studentRoster[index].status;
    setRosterAttendanceStatus(
      index,
      current == 'Present' ? 'Absent' : 'Present',
    );
  }

  Future<bool> hasAttendanceForCourseDate({
    required String courseId,
    required String date,
    required String recordedBy,
  }) {
    return FirestoreService().hasAttendanceForCourseDate(
      courseId: courseId,
      date: date,
      recordedBy: recordedBy,
    );
  }

  Future<bool> submitRosterAttendance({
    required String courseId,
    required String courseCode,
    required String department,
    required String semester,
    required String recordedBy,
    required String teacherName,
    required DateTime attendanceDate,
  }) async {
    if (_studentRoster.isEmpty) {
      throw Exception('No approved students are available in this course.');
    }
    if (_studentRoster.any((student) => !student.isMarked)) {
      throw Exception('Please mark attendance for every student first.');
    }

    final formattedDate = '${attendanceDate.year.toString().padLeft(4, '0')}-'
        '${attendanceDate.month.toString().padLeft(2, '0')}-'
        '${attendanceDate.day.toString().padLeft(2, '0')}';

    await FirestoreService().recordCourseAttendance(
      courseId: courseId,
      courseCode: courseCode,
      date: formattedDate,
      department: department,
      semester: semester,
      recordedBy: recordedBy,
      teacherName: teacherName,
      entries: _studentRoster,
    );

    // Attendance is already safely stored in Firestore. A Worker failure must
    // not make the UI report that the attendance save itself failed, and must
    // not roll back the saved attendance. Surface the real sync error so the UI
    // can show an actionable message (403/409/etc.) instead of a generic
    // "connection failed" hint.
    try {
      await GradeApiService().syncAttendanceMarks(courseId);
      return true;
    } catch (error, stackTrace) {
      debugPrint('Attendance saved, but grade mark sync failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      final detail = error.toString().replaceFirst('Exception: ', '').trim();
      throw Exception(
        'Attendance saved, but grade management sync failed. $detail',
      );
    }
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    _coursesSubscription?.cancel();

    _routinesSubscription?.cancel();
    _noticesSubscription?.cancel();
    _authStateSubscription?.cancel();

    for (final subscription in _communitySubscriptions) {
      subscription.cancel();
    }

    _communitySubscriptions.clear();

    _attendanceSubscription?.cancel();
    _resultsSubscription?.cancel();
    _componentMarksSubscription?.cancel();
    _rosterSubscription?.cancel();

    for (final subscription in _attendanceChunkSubscriptions) {
      subscription.cancel();
    }
    _attendanceChunkSubscriptions.clear();

    for (final subscription in _resultsChunkSubscriptions) {
      subscription.cancel();
    }
    _resultsChunkSubscriptions.clear();

    for (final subscription in _rosterCourseSubscriptions) {
      subscription.cancel();
    }

    _rosterCourseSubscriptions.clear();

    super.dispose();
  }
}

/// Result returned by [CampusProvider.bulkApproveEnrollments].
class BulkEnrollmentResult {
  final int approved;
  final Map<String, String> failed;

  const BulkEnrollmentResult({
    required this.approved,
    required this.failed,
  });

  bool get hasFailures => failed.isNotEmpty;

  String get summary {
    if (!hasFailures) return '$approved request(s) approved.';
    return '$approved request(s) approved. '
        '${failed.length} request(s) could not be approved.';
  }
}
