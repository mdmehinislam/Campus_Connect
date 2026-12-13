import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../../models/user_model.dart';
import '../../models/course_model.dart';
import '../../models/routine_model.dart';
import '../../models/attendance_model.dart';
import '../../models/result_model.dart';
import '../../models/notice_model.dart';

/// Whether [rows] already contain an attendance submission for exactly this
/// teacher, course and calendar date. Rows for other teachers/courses/dates do
/// not block a new submission.
bool hasAttendanceDuplicate(
  Iterable<Map<String, dynamic>> rows, {
  required String recordedBy,
  required String courseId,
  required String date,
}) {
  return rows.any((row) {
    return (row['recordedBy'] ?? '').toString() == recordedBy &&
        (row['courseId'] ?? '').toString() == courseId &&
        (row['date'] ?? '').toString() == date;
  });
}

Map<String, dynamic> _firestoreStringValue(String value) => {
      'stringValue': value,
    };

String _attendanceDocumentId({
  required String courseCode,
  required String date,
  required String studentId,
}) {
  return '${courseCode}_${date}_$studentId'
      .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
}

/// Builds the atomic `documents:commit` writes for an attendance save.
///
/// Exposed for regression tests so the persisted `courseId` and the rest of
/// the document shape can be verified without network access.
@visibleForTesting
List<Map<String, dynamic>> buildAttendanceCommitWrites({
  required List<StudentAttendanceEntry> entries,
  required List<String> documentIds,
  required String documentsRoot,
  required String courseId,
  required String courseCode,
  required String department,
  required String semester,
  required String date,
  required String recordedBy,
  required String teacherName,
}) {
  if (entries.length != documentIds.length) {
    throw ArgumentError(
      'Attendance entries and document IDs must have the same length.',
    );
  }

  const collectionName = 'attendance';
  final writes = <Map<String, dynamic>>[];

  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    final documentId = documentIds[i];

    writes.add({
      'update': {
        'name': '$documentsRoot/$collectionName/$documentId',
        'fields': <String, dynamic>{
          'courseId': _firestoreStringValue(courseId),
          'courseCode': _firestoreStringValue(courseCode),
          'courseName': _firestoreStringValue(courseCode),
          'department': _firestoreStringValue(department),
          'semester': _firestoreStringValue(semester),
          'date': _firestoreStringValue(date),
          'studentUid': _firestoreStringValue(entry.studentUid),
          'studentId': _firestoreStringValue(entry.studentId),
          'studentName': _firestoreStringValue(entry.studentName),
          'rollNumber': _firestoreStringValue(entry.rollNumber),
          'photoUrl': _firestoreStringValue(entry.photoUrl),
          'attendanceStatus': _firestoreStringValue(entry.status),
          'isPresent': {'booleanValue': entry.isPresent},
          'isCancelled': {'booleanValue': entry.isCancelled},
          'recordedBy': _firestoreStringValue(recordedBy),
          'teacherName': _firestoreStringValue(teacherName),
          // `timestamp` is supplied by `updateTransforms`, not a REST
          // `FieldValue` sentinel. Keep no placeholder inside `fields`.
        },
      },
      'currentDocument': {'exists': false},
      'updateTransforms': [
        {
          'fieldPath': 'timestamp',
          'setToServerValue': 'REQUEST_TIME',
        },
      ],
    });
  }

  return writes;
}

bool _isRetryableAuthFailure(http.Response response) {
  if (response.statusCode == 401) return true;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return false;
    final error = decoded['error'];
    if (error is! Map) return false;
    return (error['status'] ?? '').toString() == 'UNAUTHENTICATED';
  } catch (_) {
    return false;
  }
}

String _attendanceCommitErrorMessage(http.Response response) {
  var serverMessage = '';
  var serverStatus = '';
  dynamic details;

  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map) {
        serverMessage = (error['message'] ?? '').toString().trim();
        serverStatus = (error['status'] ?? '').toString().trim();
        details = error['details'];
      }
    }
  } catch (_) {
    // Non-JSON HTTP error: retain status + any safe raw body below.
  }

  if (serverMessage.isEmpty) {
    final rawBody = response.body.trim();
    serverMessage = rawBody.isEmpty
        ? 'No Firestore error detail was returned.'
        : rawBody.substring(0, rawBody.length.clamp(0, 1200));
  }

  final lowerMessage = serverMessage.toLowerCase();
  final alreadyExists = response.statusCode == 409 ||
      serverStatus == 'ALREADY_EXISTS' ||
      lowerMessage.contains('already exists') ||
      lowerMessage.contains('currentdocument.exists') ||
      (serverStatus == 'FAILED_PRECONDITION' &&
          (lowerMessage.contains('stored version') ||
              lowerMessage.contains('required base version') ||
              lowerMessage.contains('document already')));

  if (alreadyExists) {
    return 'Attendance has already been saved for this course/date. No attendance was saved.';
  }

  if (response.statusCode == 401 || serverStatus == 'UNAUTHENTICATED') {
    return 'Authentication expired or invalid. Please sign in again. No attendance was saved.';
  }

  if (response.statusCode == 403 || serverStatus == 'PERMISSION_DENIED') {
    return 'Missing or insufficient permissions. No attendance was saved. $serverMessage';
  }

  final status =
      serverStatus.isEmpty ? 'HTTP ${response.statusCode}' : serverStatus;
  final detailSuffix = details == null
      ? ''
      : ' Details: ${jsonEncode(details).substring(0, jsonEncode(details).length.clamp(0, 1200))}';
  return 'Attendance commit failed ($status, HTTP ${response.statusCode}): '
      '$serverMessage$detailSuffix No attendance was saved.';
}

class FirestoreService {
  static final FirestoreService _instance = FirestoreService._internal();
  factory FirestoreService() => _instance;
  FirestoreService._internal();

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  final http.Client _httpClient = http.Client();

  Future<http.Response> _postAttendanceCommit(
    Uri uri,
    String requestBody, {
    required bool forceRefresh,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      throw Exception('Please sign in again. No attendance was saved.');
    }

    String? idToken;
    try {
      idToken = await currentUser.getIdToken(forceRefresh);
    } on FirebaseAuthException catch (error) {
      throw Exception(
        'Could not verify Firebase session. No attendance was saved. ${error.message}',
      );
    } catch (error) {
      throw Exception(
        'Could not refresh Firebase session. No attendance was saved. $error',
      );
    }

    if (idToken == null || idToken.trim().isEmpty) {
      throw Exception(
        'Could not verify Firebase session. No attendance was saved.',
      );
    }

    try {
      return await _httpClient.post(
        uri,
        headers: {
          'Authorization': 'Bearer $idToken',
          'Content-Type': 'application/json',
        },
        body: requestBody,
      );
    } on http.ClientException catch (error) {
      final suffix = error.uri == null ? '' : ' (${error.uri})';
      throw Exception(
        'Could not reach Firestore attendance commit$suffix. '
        'No attendance was saved. ${error.message}',
      );
    } catch (error) {
      throw Exception(
        'Attendance commit request failed. No attendance was saved. $error',
      );
    }
  }

  // ==================== 1. USERS ====================
  Future<UserModel?> getUser(String uid) async {
    try {
      final doc = await _db.collection(AppConstants.colUsers).doc(uid).get();
      if (doc.exists && doc.data() != null) {
        return UserModel.fromMap(doc.data()!, doc.id);
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveUser(UserModel user) async {
    try {
      await _db
          .collection(AppConstants.colUsers)
          .doc(user.uid)
          .set(user.toMap(), SetOptions(merge: true));
    } catch (_) {}
  }

  // Super Admin reassigns student department and semester
  Future<bool> superAdminTransferStudent({
    required String targetUid,
    required String newDepartment,
    required String newSemester,
  }) async {
    try {
      await _db.collection(AppConstants.colUsers).doc(targetUid).update({
        'department': newDepartment,
        'semester': newSemester,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  // ==================== 2. DEPARTMENTS ====================
  Stream<List<String>> streamDepartments() {
    return _db.collection(AppConstants.colDepartments).snapshots().map((snap) {
      if (snap.docs.isEmpty) return AppConstants.departments;
      return snap.docs
          .map((d) => (d.data()['name'] ?? d.id).toString())
          .toList();
    });
  }

  // ==================== 3. COURSES ====================
  Stream<List<CourseModel>> streamCoursesByDepartment(String department) {
    return _db
        .collection(AppConstants.colCourses)
        .where('department', isEqualTo: department)
        .snapshots()
        .map((snap) {
      return snap.docs.map((d) {
        final data = d.data();
        return CourseModel(
          id: d.id,
          code: data['code'] ?? '',
          title: data['title'] ?? '',
          credits: data['credits'] ?? 3,
          department: data['department'] ?? department,
          teacher: data['teacher'] ?? '',
          semester: data['semester'] ?? '',
          colorCategory: data['colorCategory'] ?? 'blue',
          attendanceRate: data['attendanceRate'] ?? 0,
          letterGrade: data['letterGrade'] ?? 'Pending',
          syllabusSummary: data['syllabusSummary'] ?? '',
        );
      }).toList();
    });
  }

  // ==================== 4. COURSE ENROLLMENTS ====================
  Future<List<String>> getEnrolledCourseCodes(String studentId) async {
    try {
      final snap = await _db
          .collection(AppConstants.colCourseEnrollments)
          .where('studentId', isEqualTo: studentId)
          .get();
      return snap.docs
          .map((d) => (d.data()['courseCode'] ?? '').toString())
          .toList();
    } catch (_) {
      return [];
    }
  }

  // ==================== 5. CLASSES & ROUTINES ====================
  // Students only receive schedules for their enrolled department
  Stream<List<RoutineItem>> streamDepartmentRoutines(String department) {
    return _db
        .collection(AppConstants.colRoutines)
        .where('department', isEqualTo: department)
        .snapshots()
        .map((snap) {
      List<RoutineItem> items = snap.docs.map((d) {
        final data = d.data();
        return RoutineItem(
          id: d.id,
          dayOfWeek: data['dayOfWeek'] ?? 'Mon',
          dayNumber: data['dayNumber'] ?? 1,
          startTime: data['startTime'] ?? '09:00',
          endTime: data['endTime'] ?? '10:00',
          timeLabel: data['timeLabel'] ?? '09:00 - 10:00 AM',
          courseCode: data['courseCode'] ?? '',
          courseName: data['courseName'] ?? '',
          room: data['room'] ?? '',
          building: data['building'] ?? 'BUBT Campus',
          teacher: data['teacher'] ?? '',
          colorCategory: data['colorCategory'] ?? 'blue',
          department: data['department'] ?? department,
          semester: data['semester'] ?? '',
          section: data['section'] ?? 'Section A',
        );
      }).toList();

      // Chronological sort
      items.sort((a, b) {
        int day = a.dayOfWeekIndex().compareTo(b.dayOfWeekIndex());
        if (day != 0) return day;
        return a
            .startMinutesFromMidnight()
            .compareTo(b.startMinutesFromMidnight());
      });
      return items;
    });
  }

  // ==================== 6. ATTENDANCE ====================
  Future<bool> hasAttendanceForCourseDate({
    required String courseId,
    required String date,
    required String recordedBy,
  }) async {
    // Course ownership is the Firestore read authorization boundary for
    // Teachers. Query by courseId only (single-field index), then match the
    // teacher/date in memory.
    final snap = await _db
        .collection(AppConstants.colAttendance)
        .where('courseId', isEqualTo: courseId)
        .get();

    return hasAttendanceDuplicate(
      snap.docs.map((doc) => doc.data()),
      recordedBy: recordedBy,
      courseId: courseId,
      date: date,
    );
  }

  Future<void> recordCourseAttendance({
    required String courseId,
    required String courseCode,
    required String date,
    required String department,
    required String semester,
    required String recordedBy,
    required String teacherName,
    required List<StudentAttendanceEntry> entries,
  }) async {
    if (entries.isEmpty) {
      throw Exception(
        'No students are available in this class roster.',
      );
    }

    // Validate all students before writing anything.
    final unmarkedStudents = entries.where((entry) => !entry.isMarked).toList();

    if (unmarkedStudents.isNotEmpty) {
      throw Exception(
        'Please mark attendance for every student before saving.',
      );
    }

    // Reject an already-persisted submission for this teacher/course/date.
    // This pre-check is best-effort: during a rules rollout an older deployed
    // read rule may not allow the course-scoped query. The atomic
    // create-if-absent commit below is the authoritative duplicate guard, so a
    // read denial must not be reported as a failed attendance save.
    try {
      if (await hasAttendanceForCourseDate(
        courseId: courseId,
        date: date,
        recordedBy: recordedBy,
      )) {
        throw Exception(
          'Attendance has already been saved for this course on $date. It cannot be saved again.',
        );
      }
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      debugPrint(
        'Attendance duplicate pre-check skipped: ${error.code}',
      );
    }

    // Create every per-student document in one atomic Firestore `documents:commit`.
    // `currentDocument.exists=false` makes creation conditional on every target
    // document being absent. There is no read of a nonexistent marker document.
    final sortedEntries = [...entries]
      ..sort((a, b) => a.studentId.compareTo(b.studentId));

    final projectId = _db.app.options.projectId;
    if (projectId.trim().isEmpty) {
      throw Exception('Firebase project ID is not configured.');
    }

    final databaseRoot =
        'projects/${projectId.trim()}/databases/${_db.databaseId}';
    final documentsRoot = '$databaseRoot/documents';

    final documentIds = <String>[
      for (final entry in sortedEntries)
        _attendanceDocumentId(
          courseCode: courseCode,
          date: date,
          studentId: entry.studentId,
        ),
    ];

    if (documentIds.toSet().length != documentIds.length) {
      throw Exception(
        'Duplicate attendance document IDs in the class roster. No attendance was saved.',
      );
    }

    final writes = buildAttendanceCommitWrites(
      entries: sortedEntries,
      documentIds: documentIds,
      documentsRoot: documentsRoot,
      courseId: courseId,
      courseCode: courseCode,
      department: department,
      semester: semester,
      date: date,
      recordedBy: recordedBy,
      teacherName: teacherName,
    );

    final requestBody = jsonEncode({'writes': writes});
    final commitUri = Uri.https(
      'firestore.googleapis.com',
      '/v1/$databaseRoot/documents:commit',
    );

    var response = await _postAttendanceCommit(
      commitUri,
      requestBody,
      forceRefresh: false,
    );

    if (_isRetryableAuthFailure(response)) {
      // Firebase `getIdToken()` refreshes expired cached tokens; on an explicit
      // Firestore UNAUTHENTICATED/401 response, retry once with `forceRefresh`.
      response = await _postAttendanceCommit(
        commitUri,
        requestBody,
        forceRefresh: true,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_attendanceCommitErrorMessage(response));
    }
  }

  // ==================== 7. ASSIGNMENTS & 8. SUBMISSIONS ====================
  Stream<List<Map<String, dynamic>>> streamAssignments(String courseCode) {
    return _db
        .collection(AppConstants.colAssignments)
        .where('courseCode', isEqualTo: courseCode)
        .snapshots()
        .map(
            (snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList());
  }

  Future<void> submitAssignment({
    required String assignmentId,
    required String studentId,
    required String fileUrl,
  }) async {
    try {
      await _db.collection(AppConstants.colSubmissions).add({
        'assignmentId': assignmentId,
        'studentId': studentId,
        'fileUrl': fileUrl,
        'submittedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  // ==================== 9. RESULTS ====================
  Stream<List<SemesterResult>> streamStudentResults(String studentId) {
    return _db
        .collection(AppConstants.colResults)
        .where('studentId', isEqualTo: studentId)
        .where('status', isEqualTo: 'published')
        .snapshots()
        .map((snap) {
      return snap.docs.map((d) => SemesterResult.fromMap(d.data())).toList();
    });
  }

  // ==================== 10. NOTIFICATIONS ====================
  Stream<List<NoticeModel>> streamNotices(String department) {
    return _db
        .collection(AppConstants.colNotifications)
        .snapshots()
        .map((snap) {
      return snap.docs.map((d) {
        final data = d.data();
        return NoticeModel(
          id: d.id,
          title: data['title'] ?? '',
          department: data['department'] ?? 'All',
          date: data['date'] ?? 'Today',
          category: data['category'] ?? 'Academic',
          content: data['content'] ?? '',
          isImportant: data['isImportant'] ?? false,
          author: data['author'] ?? 'Office of Registrar',
        );
      }).toList();
    });
  }

  Future<void> publishNotice(NoticeModel notice) async {
    try {
      await _db.collection(AppConstants.colNotifications).add(notice.toMap());
    } catch (_) {}
  }
}
