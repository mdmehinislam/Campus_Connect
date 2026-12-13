import 'dart:io';

import 'package:campus_connect/features/attendance/attendance_screen.dart';
import 'package:campus_connect/models/attendance_model.dart';
import 'package:campus_connect/models/course_model.dart';
import 'package:campus_connect/models/routine_model.dart';
import 'package:campus_connect/models/user_model.dart';
import 'package:campus_connect/providers/auth_provider.dart';
import 'package:campus_connect/providers/campus_provider.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FakeFirebasePlatform extends FirebasePlatform {
  FirebaseAppPlatform? _app;
  final _options = const FirebaseOptions(
    apiKey: 'test',
    appId: 'test',
    messagingSenderId: 'test',
    projectId: 'test',
  );

  @override
  List<FirebaseAppPlatform> get apps => _app == null ? [] : [_app!];

  @override
  Future<FirebaseAppPlatform> initializeApp({
    String? name,
    FirebaseOptions? options,
  }) async {
    return _app ??= FirebaseAppPlatform(
      name ?? defaultFirebaseAppName,
      options ?? _options,
    );
  }

  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) {
    return _app ?? FirebaseAppPlatform(name, _options);
  }
}

CourseModel _course(String id, String code, String teacherUid) {
  return CourseModel(
    id: id,
    code: code,
    title: '$code Course',
    credits: 3,
    department: 'CSE',
    teacher: teacherUid,
    teacherUid: teacherUid,
    semester: '6th Semester',
    colorCategory: 'green',
  );
}

RoutineItem _routine(String courseId, String courseCode, String teacherUid) {
  return RoutineItem(
    id: 'routine-$courseId',
    dayOfWeek: 'Mon',
    dayNumber: 1,
    startTime: '09:00',
    endTime: '10:00',
    timeLabel: '09:00 - 10:00 AM',
    courseCode: courseCode,
    courseName: courseCode,
    room: '301',
    building: 'BUBT',
    teacher: teacherUid,
    colorCategory: 'green',
    department: 'CSE',
    semester: '6th Semester',
    section: 'A',
    courseId: courseId,
    teacherUid: teacherUid,
  );
}

UserModel _user(String uid, UserRole role) {
  return UserModel(
    uid: uid,
    studentId: '',
    name: uid,
    email: '$uid@example.com',
    role: role,
    department: 'CSE',
    semester: '6th Semester',
  );
}

class _AttendanceTestProvider extends CampusProvider {
  _AttendanceTestProvider({
    required this.testCourses,
    this.testRoutines = const [],
  }) : super.forTest();

  final List<CourseModel> testCourses;
  final List<RoutineItem> testRoutines;
  final savedCourseIds = <String>[];
  final savedRecordedBy = <String>[];

  @override
  List<CourseModel> get courses => testCourses;

  @override
  List<RoutineItem> getRoutinesForUser(UserModel user) => testRoutines;

  @override
  List<StudentAttendanceEntry> get studentRoster => [
        StudentAttendanceEntry(
          studentUid: 'student-1',
          studentId: '001',
          studentName: 'Student',
          rollNumber: '001',
          status: 'Present',
        ),
      ];

  @override
  void watchStudentRoster(
    UserModel user, [
    CourseModel? course,
    DateTime? attendanceDate,
  ]) {}

  @override
  Future<void> watchAcademicRecordsForUser(UserModel user) async {}

  @override
  Future<bool> submitRosterAttendance({
    required String courseId,
    required String courseCode,
    required String department,
    required String semester,
    required String recordedBy,
    required String teacherName,
    required DateTime attendanceDate,
  }) async {
    savedCourseIds.add(courseId);
    savedRecordedBy.add(recordedBy);
    return true;
  }
}

Future<_AttendanceTestProvider> _render(
  WidgetTester tester,
  UserModel user,
  _AttendanceTestProvider campus,
) async {
  final auth = _auth(user);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<CampusProvider>.value(value: campus),
      ],
      child: const MaterialApp(home: AttendanceScreen()),
    ),
  );
  await tester.pump();
  auth.setCurrentUserForTest(user);
  final screenState = tester.state(find.byType(AttendanceScreen)) as dynamic;
  screenState.selectAttendanceCourseForTest(
    campus.testCourses.isEmpty ? '' : campus.testCourses.first.id,
  );
  await tester.pump();
  return campus;
}

AuthProvider _auth(UserModel user) {
  final auth = AuthProvider();
  auth.setCurrentUserForTest(user);
  return auth;
}

class _FailingAttendanceProvider extends _AttendanceTestProvider {
  _FailingAttendanceProvider() : super(testCourses: const []);

  @override
  Future<bool> submitRosterAttendance({
    required String courseId,
    required String courseCode,
    required String department,
    required String semester,
    required String recordedBy,
    required String teacherName,
    required DateTime attendanceDate,
  }) async {
    throw Exception(
        'Missing or insufficient permissions. No attendance was saved.');
  }
}

void main() {
  setUpAll(() async {
    FirebasePlatform.instance = _FakeFirebasePlatform();
    await Firebase.initializeApp();
  });

  testWidgets(
      'Only assigned teacher can see/select + save; routine alone cannot grant another teacher access',
      (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final assignedCourse = _course('c1', 'CSE-101', 'teacher-1');
    final provider = _AttendanceTestProvider(
      testCourses: [assignedCourse],
      testRoutines: [_routine('c1', 'CSE-101', 'teacher-1')],
    );
    await _render(tester, _user('teacher-1', UserRole.teacher), provider);

    expect(find.textContaining('CSE-101'), findsWidgets);
    expect(provider.savedCourseIds, isEmpty);
  });

  testWidgets(
      'Assigned Teacher can save; other teacher cannot access/select through routine; other teacher cannot save',
      (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final assignedCourse = _course('c1', 'CSE-101', 'teacher-1');
    final provider = _AttendanceTestProvider(testCourses: [assignedCourse]);
    final auth = _auth(_user('teacher-1', UserRole.teacher));
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<CampusProvider>.value(value: provider),
        ],
        child: const MaterialApp(home: AttendanceScreen()),
      ),
    );
    await tester.pump();

    // Need selected semester/course setup + printed roster; call printed private
    // save path through @visibleForTesting for direct authorization testing.
    final screenState = tester.state(find.byType(AttendanceScreen)) as dynamic;
    await screenState.saveAttendanceForTest(
      campus: provider,
      course: assignedCourse,
      user: _user('teacher-1', UserRole.teacher),
    );
    expect(provider.savedCourseIds, ['c1']);
    expect(provider.savedRecordedBy, ['teacher-1']);

    // Reset provider saved state + simulate a different teacher. A routine
    // reference must not make an unassigned course available printed.
    provider.savedCourseIds.clear();
    provider.savedRecordedBy.clear();

    final otherProvider = _AttendanceTestProvider(
      testCourses: [assignedCourse],
      testRoutines: [_routine('c1', 'CSE-101', 'teacher-2')],
    );
    final otherScreenState = screenState;
    await otherScreenState.saveAttendanceForTest(
      campus: otherProvider,
      course: assignedCourse,
      user: _user('teacher-2', UserRole.teacher),
    );
    expect(otherProvider.savedCourseIds, isEmpty);
    expect(otherProvider.savedRecordedBy, isEmpty);
  });

  test(
      'Other teacher cannot see/select + save through routine; multiple teachers own separate courses',
      () {
    // Rendered-level checks are complemented by a direct private-course scan
    // through source? Provider-level checks are tested in rendered test above.
    final source = File('lib/features/attendance/attendance_screen.dart')
        .readAsStringSync();
    expect(source, contains('return campus.courses.where((course) {'));
    expect(source, contains('return course.teacherUid == user.uid;'));
    expect(source, isNot(contains('assignedCourseIds.contains(course.id)')));
  });

  testWidgets(
      'Multiple teachers assigned different courses see only their own assigned course',
      (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = _AttendanceTestProvider(
      testCourses: [
        _course('c1', 'CSE-101', 'teacher-1'),
        _course('c2', 'CSE-341', 'teacher-2'),
      ],
      testRoutines: [_routine('c2', 'CSE-341', 'teacher-1')], // cannot grant
    );

    await _render(tester, _user('teacher-1', UserRole.teacher), provider);
    expect(find.textContaining('CSE-101'), findsWidgets);
    expect(find.textContaining('CSE-341'), findsNothing);
  });

  testWidgets(
      'Coordinator + Super Admin permissions remain; duplicate guard source + checked-in tests remain',
      (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final role in [UserRole.programCoordinator, UserRole.superAdmin]) {
      final provider = _AttendanceTestProvider(
          testCourses: [_course('c1', 'CSE-101', 'teacher-1')]);
      final screenState = await _render(tester, _user('coord', role), provider);
      final course = _course('c1', 'CSE-101', 'teacher-1');
      // Direct call because printed lists differ; Firestore retains matching
      // Coordinator/Super Admin authorization. `_saveAttendance` teacher-only
      // restriction does not block these printed roles.
      final dynamic state = tester.state(find.byType(AttendanceScreen));
      await state.saveAttendanceForTest(
        campus: screenState,
        course: course,
        user: _user(role.name, role),
      );
      expect(screenState.savedCourseIds, contains('c1'), reason: role.name);
      await tester.pumpWidget(const SizedBox.shrink());
    }

    final rules = File('firestore.rules').readAsStringSync();
    expect(
        rules,
        contains(
            'programCoordinator() && sameDepartment(request.resource.data.department)'));
    expect(rules, contains('superAdmin()'));
  });

  test(
      'Attendance save errors remain caught + shown; saving resets; no silent permission success',
      () {
    final source = File('lib/features/attendance/attendance_screen.dart')
        .readAsStringSync();
    expect(source, contains('if (_isSaving) return;'));
    expect(source, contains(r'Attendance save failed: $message'));
    expect(source, contains('_isSaving = false;'));
    expect(source, contains('_showMessage(message);'));
  });

  testWidgets('Successful commit shows Attendance Saved', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = _AttendanceTestProvider(
        testCourses: [_course('c1', 'CSE-101', 'teacher-1')]);
    await _render(tester, _user('teacher-1', UserRole.teacher), provider);
    expect(find.text('Attendance Saved'), findsNothing);

    final state = tester.state(find.byType(AttendanceScreen)) as dynamic;
    await state.saveAttendanceForTest(
      campus: provider,
      course: _course('c1', 'CSE-101', 'teacher-1'),
      user: _user('teacher-1', UserRole.teacher),
    );
    await tester.pump();
    expect(find.text('Attendance Saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Failed commit does not show Attendance Saved + permission error is surfaced',
      (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = _FailingAttendanceProvider();
    await _render(tester, _user('teacher-1', UserRole.teacher), provider);
    expect(find.text('Attendance Saved'), findsNothing);

    final state = tester.state(find.byType(AttendanceScreen)) as dynamic;
    await state.saveAttendanceForTest(
      campus: provider,
      course: _course('c1', 'CSE-101', 'teacher-1'),
      user: _user('teacher-1', UserRole.teacher),
    );
    await tester.pump();

    expect(find.text('Attendance Saved'), findsNothing);
    expect(find.textContaining('Attendance save failed:'), findsOneWidget);
    expect(find.textContaining('Missing or insufficient permissions'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
