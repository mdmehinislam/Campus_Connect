import 'dart:io';

import 'package:campus_connect/core/services/firestore_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('attendance duplicate is scoped to teacher, course, and date', () {
    const rows = [
      {
        'recordedBy': 'teacher-1',
        'courseId': 'course-1',
        'date': '2026-12-10',
      },
    ];

    bool duplicate({
      String recordedBy = 'teacher-1',
      String courseId = 'course-1',
      String date = '2026-12-10',
    }) {
      return hasAttendanceDuplicate(
        rows,
        recordedBy: recordedBy,
        courseId: courseId,
        date: date,
      );
    }

    expect(duplicate(), isTrue);
    expect(duplicate(courseId: 'course-1', date: '2026-12-10'), isTrue);
    expect(duplicate(recordedBy: 'teacher-2'), isFalse);
    expect(duplicate(courseId: 'course-2'), isFalse);
    expect(duplicate(date: '2026-12-11'), isFalse);
    expect(duplicate(courseId: 'course-2', date: '2026-12-11'), isFalse);
  });

  test(
      'attendance UI shows Attendance Saved and backend uses atomic duplicate guard',
      () {
    final screen = File('lib/features/attendance/attendance_screen.dart')
        .readAsStringSync();
    final service =
        File('lib/core/services/firestore_service.dart').readAsStringSync();

    expect(screen, contains("'Attendance Saved'"));
    expect(screen, contains('_alreadySavedForSelectedDate'));
    expect(screen, contains('if (_isSaving) return;'));

    expect(service, contains('hasAttendanceForCourseDate'));
    expect(service, contains('documents:commit'));
    expect(service, contains("'currentDocument': {'exists': false}"));
    expect(service, contains('Attendance has already been saved'));

    // The pre-check must not turn an older deployed read-rule denial into a
    // failed save; the atomic commit remains authoritative.
    expect(service, contains('on FirebaseException catch (error)'));
    expect(service, contains("error.code != 'permission-denied'"));
    expect(service, contains('Attendance duplicate pre-check skipped'));
  });
}
