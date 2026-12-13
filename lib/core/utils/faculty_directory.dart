import '../../models/course_model.dart';

/// Builds the faculty options for the routine form from courses the current
/// user is already allowed to read.
///
/// CRs cannot list the `users` collection (the users read rule allows only the
/// caller's own profile, admins and teachers), but courses expose the assigned
/// teacher's Firebase UID and display name. Using courses keeps the form
/// working without widening any Firestore permission.
List<Map<String, String>> facultyDirectoryFromCourses(
  Iterable<CourseModel> courses,
) {
  final byUid = <String, Map<String, String>>{};

  for (final course in courses) {
    final uid = course.teacherUid.trim();
    if (uid.isEmpty) continue;

    final name = course.teacher.trim().isNotEmpty ? course.teacher.trim() : uid;
    final existing = byUid[uid];

    // Prefer a real display name over a UID fallback.
    if (existing == null || (existing['name'] == uid && name != uid)) {
      byUid[uid] = {
        'uid': uid,
        'name': name,
        'department': course.department,
      };
    }
  }

  final list = byUid.values.toList()
    ..sort(
      (a, b) => a['name']!.toLowerCase().compareTo(b['name']!.toLowerCase()),
    );
  return list;
}

/// CRs may only schedule a course together with its assigned teacher.
///
/// This mirrors the Firestore routines `courseIsAssignedToRoutine()` rule. It
/// does not grant any permission; it prevents a predictable denial and keeps
/// the one-teacher-per-course policy.
bool crCanScheduleCourse({
  required CourseModel course,
  required String teacherUid,
}) {
  final assigned = course.teacherUid.trim();
  return assigned.isNotEmpty && assigned == teacherUid.trim();
}
