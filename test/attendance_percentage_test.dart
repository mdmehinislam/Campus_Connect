import 'dart:io';

import 'package:campus_connect/features/attendance/attendance_screen.dart';
import 'package:campus_connect/models/attendance_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row({
  String studentUid = 'uid-1',
  String studentId = '001',
  String status = 'Present',
  bool? isPresent,
  bool? isCancelled,
  String date = '2026-12-13',
}) {
  return {
    'studentUid': studentUid,
    'studentId': studentId,
    'attendanceStatus': status,
    'isPresent': isPresent ?? (status == 'Present'),
    if (isCancelled != null) 'isCancelled': isCancelled,
    'date': date,
  };
}

void main() {
  group('shared attendance calculation', () {
    test('Present and Late count as attended; Absent does not', () {
      final stats = attendanceStatsForRows([
        _row(status: 'Present'),
        _row(status: 'Late'),
        _row(status: 'Absent', isPresent: false),
      ]);

      expect(stats.heldClasses, 3);
      expect(stats.attendedClasses, 2);
      expect(stats.percentage, closeTo(66.666, 0.01));
    });

    test('Cancelled classes are excluded from held classes', () {
      final stats = attendanceStatsForRows([
        _row(status: 'Present'),
        _row(status: 'Cancelled', isCancelled: true),
        _row(status: 'Present', isCancelled: true),
      ]);

      expect(stats.heldClasses, 1);
      expect(stats.attendedClasses, 1);
      expect(stats.percentage, 100);
    });

    test('Unrecorded classes are excluded but legacy isPresent records count',
        () {
      final unrecorded = attendanceStatsForRows([
        {
          'studentUid': 'uid-1',
          'studentId': '001',
          'date': '2026-12-13',
        },
      ]);
      expect(unrecorded.heldClasses, 0);
      expect(unrecorded.hasHistory, isFalse);

      final legacy = attendanceStatsForRows([
        {
          'studentUid': 'uid-1',
          'studentId': '001',
          'isPresent': true,
          'date': '2026-12-13',
        },
      ]);
      expect(legacy.heldClasses, 1);
      expect(legacy.attendedClasses, 1);
      expect(legacy.percentage, 100);
    });

    test('No valid history has no fabricated percentage', () {
      final stats = attendanceStatsForRows(const []);
      expect(stats.heldClasses, 0);
      expect(stats.attendedClasses, 0);
      expect(stats.hasHistory, isFalse);
      expect(stats.percentage, 0);
    });

    test('Different students and courses produce independent percentages', () {
      final studentA = attendanceStatsForRows([
        _row(studentUid: 'a', status: 'Present'),
        _row(studentUid: 'a', status: 'Present'),
      ]);
      final studentB = attendanceStatsForRows([
        _row(studentUid: 'b', status: 'Present'),
        _row(studentUid: 'b', status: 'Absent'),
      ]);

      expect(studentA.percentage, 100);
      expect(studentB.percentage, 50);
      expect(studentA.percentage, isNot(studentB.percentage));
    });
  });

  group('course association', () {
    final rows = <Map<String, dynamic>>[
      _row(studentUid: 'a', status: 'Present')
        ..['courseId'] = 'c1'
        ..['courseCode'] = 'CSE 341'
        ..['department'] = 'CSE'
        ..['semester'] = '6th Semester',
      _row(studentUid: 'b', status: 'Absent', isPresent: false)
        ..['courseId'] = 'c1'
        ..['courseCode'] = 'CSE 341'
        ..['department'] = 'CSE'
        ..['semester'] = '6th Semester',
      _row(studentUid: 'a', status: 'Present')
        ..['courseId'] = 'c2'
        ..['courseCode'] = 'CSE 341'
        ..['department'] = 'CSE'
        ..['semester'] = '6th Semester',
      // Legacy, unambiguously associated by code + department + semester.
      _row(studentUid: 'a', status: 'Late')
        ..['courseId'] = ''
        ..['courseCode'] = 'CSE 341'
        ..['department'] = 'BSc in CSE'
        ..['semester'] = '6th Semester',
      // Ambiguous legacy rows: wrong semester/code must be excluded.
      _row(studentUid: 'a', status: 'Present')
        ..['courseId'] = ''
        ..['courseCode'] = 'CSE 341'
        ..['department'] = 'CSE'
        ..['semester'] = '5th Semester',
      _row(studentUid: 'a', status: 'Present')
        ..['courseId'] = ''
        ..['courseCode'] = 'EEE 101'
        ..['department'] = 'EEE'
        ..['semester'] = '6th Semester',
    ];

    bool departmentMatches(String first, String second) {
      final a = first.trim().toLowerCase();
      final b = second.trim().toLowerCase();
      return a == b ||
          (['cse', 'bsc in cse'].contains(a) &&
              ['cse', 'bsc in cse'].contains(b));
    }

    test('only the selected course rows are kept', () {
      final courseOne = attendanceRowsForCourse(
        rows,
        courseId: 'c1',
        courseCode: 'CSE 341',
        department: 'CSE',
        semester: '6th Semester',
        departmentMatches: departmentMatches,
      );

      expect(courseOne, hasLength(3));
      expect(
          courseOne
              .every((row) => row['courseId'] == 'c1' || row['courseId'] == ''),
          isTrue);
      expect(courseOne.any((row) => row['courseId'] == 'c2'), isFalse);
      expect(
          courseOne.any((row) => row['semester'] == '5th Semester'), isFalse);
    });

    test('different students keep independent percentages', () {
      final courseOne = attendanceRowsForCourse(
        rows,
        courseId: 'c1',
        courseCode: 'CSE 341',
        department: 'CSE',
        semester: '6th Semester',
        departmentMatches: departmentMatches,
      );

      final studentA = attendanceStatsForRows(
        courseOne.where((row) => attendanceRowMatchesStudent(
              row,
              studentUid: 'a',
              studentId: '',
            )),
      );
      final studentB = attendanceStatsForRows(
        courseOne.where((row) => attendanceRowMatchesStudent(
              row,
              studentUid: 'b',
              studentId: '',
            )),
      );

      expect(studentA.heldClasses, 2);
      expect(studentA.attendedClasses, 2); // Present + Late
      expect(studentA.percentage, 100);
      expect(studentB.heldClasses, 1);
      expect(studentB.attendedClasses, 0); // Absent
      expect(studentB.percentage, 0);
    });

    test('a mismatched courseId is never rescued by a matching code', () {
      final otherCourse = attendanceRowsForCourse(
        [
          _row(studentUid: 'a')
            ..['courseId'] = 'other'
            ..['courseCode'] = 'CSE 341'
            ..['department'] = 'CSE'
            ..['semester'] = '6th Semester',
        ],
        courseId: 'c1',
        courseCode: 'CSE 341',
        department: 'CSE',
        semester: '6th Semester',
      );

      expect(otherCourse, isEmpty);
    });
  });

  group('student identity mapping', () {
    test('UID is authoritative when both sides have it', () {
      expect(
        attendanceRowMatchesStudent(
          _row(studentUid: 'uid-1', studentId: '999'),
          studentUid: 'uid-1',
          studentId: '001',
        ),
        isTrue,
      );
    });

    test('a different UID is not matched by a reused student ID', () {
      expect(
        attendanceRowMatchesStudent(
          _row(studentUid: 'uid-2', studentId: '001'),
          studentUid: 'uid-1',
          studentId: '001',
        ),
        isFalse,
      );
    });

    test('legacy rows without UID fall back to student ID', () {
      expect(
        attendanceRowMatchesStudent(
          _row(studentUid: '', studentId: '001'),
          studentUid: 'uid-1',
          studentId: '001',
        ),
        isTrue,
      );
      expect(
        attendanceRowMatchesStudent(
          _row(studentUid: '', studentId: '002'),
          studentUid: 'uid-1',
          studentId: '001',
        ),
        isFalse,
      );
    });
  });

  group('teacher attendance card', () {
    testWidgets('shows the course percentage beside the student',
        (tester) async {
      final state = const AttendanceScreen().createState() as dynamic;
      final card = state.buildStudentCardForTest(
        student: StudentAttendanceEntry(
          studentUid: 'uid-1',
          studentId: '001',
          studentName: 'Student A',
          rollNumber: '001',
        ),
        percentage: 85.0,
      );

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: card)),
      );

      expect(find.text('Student A'), findsOneWidget);
      expect(find.text('85.0%'), findsOneWidget);
      expect(find.text('Attendance'), findsOneWidget);
      expect(find.text('--'), findsNothing);
    });

    testWidgets('shows an empty state when no valid history exists',
        (tester) async {
      final state = const AttendanceScreen().createState() as dynamic;
      final card = state.buildStudentCardForTest(
        student: StudentAttendanceEntry(
          studentUid: 'uid-1',
          studentId: '001',
          studentName: 'Student A',
          rollNumber: '001',
        ),
        percentage: null,
      );

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: card)),
      );

      expect(find.text('--'), findsOneWidget);
      expect(find.text('No records'), findsOneWidget);
      expect(find.text('0.0%'), findsNothing);
    });

    testWidgets('two students display different percentages', (tester) async {
      final state = const AttendanceScreen().createState() as dynamic;
      final cardA = state.buildStudentCardForTest(
        student: StudentAttendanceEntry(
          studentUid: 'uid-a',
          studentId: '001',
          studentName: 'Student A',
          rollNumber: '001',
        ),
        percentage: 85.0,
      );
      final cardB = state.buildStudentCardForTest(
        student: StudentAttendanceEntry(
          studentUid: 'uid-b',
          studentId: '002',
          studentName: 'Student B',
          rollNumber: '002',
        ),
        percentage: 72.5,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(children: [cardA, cardB]),
          ),
        ),
      );

      expect(find.text('85.0%'), findsOneWidget);
      expect(find.text('72.5%'), findsOneWidget);
    });
  });

  test('both screens use the shared stats helper', () {
    final source =
        File('lib/providers/campus_provider.dart').readAsStringSync();
    expect(RegExp('attendanceStatsForRows').allMatches(source), hasLength(2));
  });
}
