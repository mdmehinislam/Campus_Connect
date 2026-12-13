import 'dart:io';

import 'package:campus_connect/core/utils/faculty_directory.dart';
import 'package:campus_connect/models/course_model.dart';
import 'package:flutter_test/flutter_test.dart';

CourseModel _course({
  required String id,
  required String code,
  String department = 'CSE',
  String semester = '6th Semester',
  String teacherUid = '',
  String teacher = '',
}) {
  return CourseModel(
    id: id,
    code: code,
    title: '$code Course',
    credits: 3,
    department: department,
    teacher: teacher,
    teacherUid: teacherUid,
    semester: semester,
    colorCategory: 'green',
  );
}

void main() {
  group('facultyDirectoryFromCourses', () {
    test('builds unique faculty from readable courses without a users query',
        () {
      final faculties = facultyDirectoryFromCourses([
        _course(
          id: 'c1',
          code: 'CSE 327',
          teacherUid: 'teacher-1',
          teacher: 'Teacher One',
        ),
        _course(
          id: 'c2',
          code: 'CSE 341',
          teacherUid: 'teacher-1',
          teacher: 'Teacher One',
        ),
        _course(
          id: 'c3',
          code: 'CSE 101',
          teacherUid: 'teacher-2',
          teacher: 'Teacher Two',
        ),
        _course(id: 'c4', code: 'CSE 200'), // no assigned teacher
      ]);

      expect(faculties, hasLength(2));
      expect(
        faculties.map((item) => item['uid']).toList(),
        ['teacher-1', 'teacher-2'],
      );
      expect(faculties.first['name'], 'Teacher One');
      expect(faculties.first['department'], 'CSE');
    });

    test(
        'uses the UID when the course has no display name and handles BSc in CSE',
        () {
      final faculties = facultyDirectoryFromCourses([
        _course(
          id: 'c1',
          code: 'CSE 327',
          department: 'BSc in CSE',
          teacherUid: 'teacher-1',
        ),
        _course(
          id: 'c2',
          code: 'CSE 341',
          department: 'CSE',
          teacherUid: 'teacher-1',
          teacher: 'Named Teacher',
        ),
      ]);

      expect(faculties, hasLength(1));
      expect(faculties.single['uid'], 'teacher-1');
      expect(faculties.single['name'], 'Named Teacher');
    });

    test('returns empty for no assigned teachers and no empty UID entries', () {
      expect(facultyDirectoryFromCourses(const []), isEmpty);
      expect(
        facultyDirectoryFromCourses([
          _course(id: 'c1', code: 'CSE 327'),
        ]),
        isEmpty,
      );
    });
  });

  group('crCanScheduleCourse', () {
    test('allows only the course assigned teacher', () {
      final course = _course(
        id: 'c1',
        code: 'CSE 327',
        teacherUid: 'teacher-1',
      );

      expect(
        crCanScheduleCourse(course: course, teacherUid: 'teacher-1'),
        isTrue,
      );
      expect(
        crCanScheduleCourse(course: course, teacherUid: 'teacher-2'),
        isFalse,
      );
    });

    test('rejects a course with no assigned teacher', () {
      final course = _course(id: 'c1', code: 'CSE 327');
      expect(
        crCanScheduleCourse(course: course, teacherUid: 'teacher-1'),
        isFalse,
      );
    });

    test('trims whitespace consistently', () {
      final course = _course(
        id: 'c1',
        code: 'CSE 327',
        teacherUid: ' teacher-1 ',
      );
      expect(
        crCanScheduleCourse(course: course, teacherUid: 'teacher-1 '),
        isTrue,
      );
    });
  });

  test(
      'routine form uses course-derived faculty for CRs and skips no-op course updates',
      () {
    final source =
        File('lib/features/routine/routine_screen.dart').readAsStringSync();

    expect(source, contains('if (isCr) {'));
    expect(
        source, contains('facultyDirectoryFromCourses(getAvailableCourses())'));
    expect(source, contains('crCanScheduleCourse('));
    expect(source, contains('if (assignedTeacherUid.isEmpty) {'));

    // The users directory read is still only in the non-CR branch.
    final usersQuery = source.indexOf("collection('users')");
    expect(usersQuery, greaterThan(0));
    expect(source.indexOf('if (isCr) {'), lessThan(usersQuery));
    expect(source.indexOf('facultyDirectoryFromCourses'), lessThan(usersQuery));
  });
}
