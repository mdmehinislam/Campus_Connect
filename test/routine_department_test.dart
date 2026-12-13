import 'package:campus_connect/features/routine/routine_screen.dart';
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

RoutineItem _routine(
  String id,
  String courseCode,
  String department,
  String semester,
  String day,
) {
  return RoutineItem(
    id: id,
    dayOfWeek: day,
    dayNumber: 1,
    startTime: '09:00',
    endTime: '10:00',
    timeLabel: '09:00 - 10:00 AM',
    courseCode: courseCode,
    courseName: '$courseCode Course',
    room: '301',
    building: 'Building 2',
    teacher: 'Teacher',
    colorCategory: 'green',
    department: department,
    semester: semester,
    section: 'A',
  );
}

UserModel _user(String department, {String semester = '6th Semester'}) {
  return UserModel(
    uid: 'student-1',
    studentId: 'student-1',
    name: 'Student',
    email: 'student@example.com',
    role: UserRole.student,
    department: department,
    semester: semester,
  );
}

void main() {
  setUpAll(() async {
    FirebasePlatform.instance = _FakeFirebasePlatform();
    await Firebase.initializeApp();
  });

  test(
      'CampusProvider BSc in CSE and CSE share only matching department + semester routines',
      () {
    final campus = CampusProvider.forTest();
    addTearDown(campus.dispose);

    final sharedMonday =
        _routine('cse-mon', 'CSE-101', 'CSE', '6th Semester', 'Mon');
    final sharedTuesday =
        _routine('cse-tue', 'CSE-341', 'CSE', '6th Semester', 'Tue');
    final routines = [
      sharedMonday,
      sharedTuesday,
      _routine('eee', 'EEE-101', 'EEE', '6th Semester', 'Mon'),
      _routine('bb1', 'BBA-101', 'BBA', '6th Semester', 'Mon'),
      _routine('civil', 'CE-101', 'Civil', '6th Semester', 'Mon'),
      _routine('textile', 'TE-101', 'Textile', '6th Semester', 'Mon'),
      _routine('llb', 'LLB-101', 'LLB', '6th Semester', 'Mon'),
      _routine('english', 'ENG-101', 'English', '6th Semester', 'Mon'),
      _routine('wrong-sem', 'CSE-450', 'CSE', '4th Semester', 'Mon'),
    ];
    campus.seedRoutinesForTest(routines);

    for (final department in ['BSc in CSE', 'CSE']) {
      final visible = campus.getRoutinesForUser(_user(department));
      expect(
          visible.map((item) => item.id), containsAll(['cse-mon', 'cse-tue']),
          reason: department);
      expect(visible.map((item) => item.id), isNot(contains('eee')),
          reason: department);
      expect(visible.map((item) => item.id), isNot(contains('bb1')),
          reason: department);
      expect(visible.map((item) => item.id), isNot(contains('civil')),
          reason: department);
      expect(visible.map((item) => item.id), isNot(contains('textile')),
          reason: department);
      expect(visible.map((item) => item.id), isNot(contains('llb')),
          reason: department);
      expect(visible.map((item) => item.id), isNot(contains('english')),
          reason: department);
      expect(visible.map((item) => item.id), isNot(contains('wrong-sem')),
          reason: department);
      expect(visible, hasLength(2), reason: department);
    }

    for (final otherDepartment in [
      'EEE',
      'BBA',
      'Civil',
      'Textile',
      'LLB',
      'English'
    ]) {
      final visible = campus.getRoutinesForUser(_user(otherDepartment));
      expect(visible.where((item) => item.department == 'CSE'), isEmpty,
          reason: otherDepartment);
    }

    expect(
      campus
          .getRoutinesForUser(_user('BSc in CSE', semester: '4th Semester'))
          .map((item) => item.id),
      ['wrong-sem'],
    );
    expect(
        campus
            .getRoutinesForUser(_user('BSc in CSE', semester: '5th Semester')),
        isEmpty);

    final emptyCampus = CampusProvider.forTest();
    addTearDown(emptyCampus.dispose);
    emptyCampus.seedRoutinesForTest([]);
    expect(emptyCampus.getRoutinesForUser(_user('BSc in CSE')), isEmpty);
  });

  testWidgets(
      'Student Routine renders shared CSE routines; All and weekday filters remain independent; empty is correct',
      (tester) async {
    final auth = AuthProvider();
    final campus = CampusProvider();
    addTearDown(auth.dispose);
    addTearDown(campus.dispose);

    campus.seedRoutinesForTest([
      _routine('cse-mon', 'CSE-101', 'CSE', '6th Semester', 'Mon'),
      _routine('cse-tue', 'CSE-341', 'CSE', '6th Semester', 'Tue'),
      _routine('wrong-dep', 'EEE-101', 'EEE', '6th Semester', 'Mon'),
      _routine('wrong-sem', 'CSE-450', 'CSE', '4th Semester', 'Mon'),
    ]);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<CampusProvider>.value(value: campus),
        ],
        child: const MaterialApp(home: RoutineScreen()),
      ),
    );
    await tester.pump();
    auth.setCurrentUserForTest(_user('BSc in CSE'));
    await tester.pump();

    expect(find.text('BSc in CSE · 6th Semester'), findsOneWidget);
    expect(find.text('CSE-101'), findsOneWidget);
    expect(find.text('CSE-341'), findsOneWidget);
    expect(find.text('EEE-101'), findsNothing);
    expect(find.text('CSE-450'), findsNothing);
    expect(find.text('No scheduled classes for All'), findsNothing);

    await tester.tap(find.text('Tue'));
    await tester.pump();
    expect(find.text('CSE-101'), findsNothing);
    expect(find.text('CSE-341'), findsOneWidget);
    expect(find.text('No scheduled classes for Tue'), findsNothing);

    await tester.tap(find.text('All'));
    await tester.pump();
    expect(find.text('CSE-101'), findsOneWidget);
    expect(find.text('CSE-341'), findsOneWidget);
    expect(tester.takeException(), isNull);

    campus.seedRoutinesForTest([]);
    await tester.pump();
    expect(find.text('No scheduled classes for All'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
