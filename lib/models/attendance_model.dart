class StudentAttendanceEntry {
  final String studentUid;
  final String studentId;
  final String studentName;
  final String rollNumber;
  final String photoUrl;

  /// Possible values: Unmarked, Present, Absent, Late
  String status;

  StudentAttendanceEntry({
    this.studentUid = '',
    required this.studentId,
    required this.studentName,
    required this.rollNumber,
    this.photoUrl = '',
    bool isPresent = false,
    String? status,
  }) : status = status ?? (isPresent ? 'Present' : 'Unmarked');

  /// Backward compatibility with existing code.
  bool get isPresent => status == 'Present';

  set isPresent(bool value) {
    status = value ? 'Present' : 'Absent';
  }

  /// True only after the teacher selects a status.
  bool get isMarked => status != 'Unmarked';

  /// Present and Late both count as attended.
  bool get isAttended => status == 'Present' || status == 'Late';

  /// Cancelled classes do not count as held sessions.
  bool get isCancelled => status == 'Cancelled';

  factory StudentAttendanceEntry.fromMap(Map<String, dynamic> map) {
    final savedStatus = (map['attendanceStatus'] ?? '').toString();

    const validStatuses = [
      'Unmarked',
      'Present',
      'Absent',
      'Late',
      'Cancelled',
    ];

    final resolvedStatus = validStatuses.contains(savedStatus)
        ? savedStatus
        : (map['isPresent'] == true ? 'Present' : 'Absent');

    return StudentAttendanceEntry(
      studentUid: (map['studentUid'] ?? '').toString(),
      studentId: (map['studentId'] ?? '').toString(),
      studentName: (map['studentName'] ?? 'Unknown').toString(),
      rollNumber: (map['rollNumber'] ?? '').toString(),
      photoUrl: (map['photoUrl'] ?? '').toString(),
      status: resolvedStatus,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'studentUid': studentUid,
      'studentId': studentId,
      'studentName': studentName,
      'rollNumber': rollNumber,
      'photoUrl': photoUrl,
      'attendanceStatus': status,
      'isPresent': isPresent,
    };
  }
}

/// Aggregate attendance for one student in one course.
///
/// This is the single calculation used by both the Student attendance cards
/// and the Teacher roster percentages:
///   (Present + Late) / held classes * 100
///
/// Cancelled and unrecorded rows are not held classes.
class AttendanceStats {
  final int heldClasses;
  final int attendedClasses;

  const AttendanceStats({
    required this.heldClasses,
    required this.attendedClasses,
  });

  double get percentage =>
      heldClasses == 0 ? 0 : attendedClasses * 100 / heldClasses;

  bool get hasHistory => heldClasses > 0;
}

/// Whether an attendance document counts as a held class.
bool isHeldAttendanceRow(Map<String, dynamic> row) {
  if (row['isCancelled'] == true) return false;

  final status = (row['attendanceStatus'] ?? '').toString().trim();

  if (status == 'Cancelled') return false;
  if (status == 'Present' || status == 'Absent' || status == 'Late') {
    return true;
  }

  // Legacy documents may have no status but do have an explicit isPresent
  // boolean. A missing boolean means the class was never recorded.
  return status.isEmpty && row['isPresent'] is bool;
}

/// Whether a held attendance document counts as attended.
bool isAttendedAttendanceRow(Map<String, dynamic> row) {
  final status = (row['attendanceStatus'] ?? '').toString().trim();
  if (status == 'Present' || status == 'Late') return true;
  return status.isEmpty && row['isPresent'] == true;
}

AttendanceStats attendanceStatsForRows(
  Iterable<Map<String, dynamic>> rows,
) {
  var heldClasses = 0;
  var attendedClasses = 0;

  for (final row in rows) {
    if (!isHeldAttendanceRow(row)) continue;
    heldClasses++;
    if (isAttendedAttendanceRow(row)) attendedClasses++;
  }

  return AttendanceStats(
    heldClasses: heldClasses,
    attendedClasses: attendedClasses,
  );
}

/// Keeps only rows that unambiguously belong to the selected course.
///
/// A non-empty `courseId` is authoritative: rows for another course are never
/// mixed in, even if their course code matches. Legacy rows without a
/// `courseId` are accepted only when course code, department and semester all
/// match the selected course.
List<Map<String, dynamic>> attendanceRowsForCourse(
  Iterable<Map<String, dynamic>> rows, {
  required String courseId,
  required String courseCode,
  required String department,
  required String semester,
  bool Function(String first, String second)? departmentMatches,
}) {
  final normalizedCourseCode = courseCode.trim().toUpperCase();
  final normalizedSemester = semester.trim().toLowerCase();
  final matchesDepartment = departmentMatches ??
      (first, second) =>
          first.trim().toLowerCase() == second.trim().toLowerCase();

  return rows.where((row) {
    final rowCourseId = (row['courseId'] ?? '').toString().trim();

    if (rowCourseId.isNotEmpty) {
      return rowCourseId == courseId.trim();
    }

    final rowCourseCode = (row['courseCode'] ?? '').toString().trim();
    final rowDepartment = (row['department'] ?? '').toString().trim();
    final rowSemester = (row['semester'] ?? '').toString().trim();

    return normalizedCourseCode.isNotEmpty &&
        rowCourseCode.toUpperCase() == normalizedCourseCode &&
        rowDepartment.isNotEmpty &&
        matchesDepartment(rowDepartment, department) &&
        rowSemester.isNotEmpty &&
        rowSemester.toLowerCase() == normalizedSemester;
  }).toList();
}

/// Matches an attendance row to an enrollment student.
///
/// Firebase Auth UID is authoritative when both sides have it. Student ID is
/// used only when the UID is unavailable, so an unrelated student with a
/// reused/incorrect ID cannot be matched to a different UID.
bool attendanceRowMatchesStudent(
  Map<String, dynamic> row, {
  required String studentUid,
  required String studentId,
}) {
  final rowUid = (row['studentUid'] ?? '').toString().trim();
  final rowId = (row['studentId'] ?? '').toString().trim();
  final uid = studentUid.trim();
  final id = studentId.trim();

  if (uid.isNotEmpty && rowUid.isNotEmpty) return rowUid == uid;
  if (rowUid.isNotEmpty) return false;
  return id.isNotEmpty && rowId == id;
}

class AttendanceDayEntry {
  final String date;
  final String status;
  final String topic;

  AttendanceDayEntry({
    required this.date,
    required this.status,
    required this.topic,
  });

  factory AttendanceDayEntry.fromMap(Map<String, dynamic> map) {
    return AttendanceDayEntry(
      date: (map['date'] ?? '').toString(),
      status: (map['status'] ?? '').toString(),
      topic: (map['topic'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'date': date,
      'status': status,
      'topic': topic,
    };
  }
}

class CourseAttendance {
  final String courseCode;
  final String courseName;
  final int totalClasses;
  final int attendedClasses;
  final String teacherName;
  final List<AttendanceDayEntry> history;

  CourseAttendance({
    required this.courseCode,
    required this.courseName,
    required this.totalClasses,
    required this.attendedClasses,
    required this.teacherName,
    this.history = const [],
  });

  double get percentage {
    if (totalClasses == 0) return 0;
    return (attendedClasses / totalClasses) * 100;
  }

  factory CourseAttendance.fromMap(Map<String, dynamic> map) {
    return CourseAttendance(
      courseCode: (map['courseCode'] ?? '').toString(),
      courseName: (map['courseName'] ?? '').toString(),
      totalClasses: (map['totalClasses'] ?? 0) as int,
      attendedClasses: (map['attendedClasses'] ?? 0) as int,
      teacherName: (map['teacherName'] ?? '').toString(),
      history: (map['history'] as List<dynamic>? ?? [])
          .map(
            (item) => AttendanceDayEntry.fromMap(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'courseCode': courseCode,
      'courseName': courseName,
      'totalClasses': totalClasses,
      'attendedClasses': attendedClasses,
      'teacherName': teacherName,
      'history': history.map((item) => item.toMap()).toList(),
    };
  }
}
