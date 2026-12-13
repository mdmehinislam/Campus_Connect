import 'package:campus_connect/features/dashboard/teacher_dashboard.dart';
import 'package:campus_connect/models/course_model.dart';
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

class _QuietCampusProvider extends CampusProvider {
  _QuietCampusProvider() : super.forTest();

  @override
  void watchStudentRoster(UserModel user,
      [CourseModel? course, DateTime? attendanceDate]) {}

  @override
  Future<void> watchAcademicRecordsForUser(UserModel user) async {}
}

void main() {
  setUpAll(() async {
    FirebasePlatform.instance = _FakeFirebasePlatform();
    await Firebase.initializeApp();
  });

  testWidgets(
      'Rendered Teacher Dashboard printed shortcut grids stay clean + responsive at tested widths',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;

    for (final width in [320.0, 360.0, 390.0, 412.0, 800.0]) {
      tester.view.physicalSize = Size(width, 1000);

      final auth = AuthProvider();
      final campus = _QuietCampusProvider();
      addTearDown(auth.dispose);
      addTearDown(campus.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<CampusProvider>.value(value: campus),
          ],
          child: const MaterialApp(home: TeacherDashboard()),
        ),
      );
      await tester.pump();
      auth.setCurrentUserForTest(UserModel(
        uid: 'teacher-1',
        studentId: '',
        name: 'Teacher',
        email: 'teacher@example.com',
        role: UserRole.teacher,
        department: 'CSE',
        semester: '6th Semester',
      ));
      await tester.pump();

      for (final removed in ['Results', 'Pending Results']) {
        expect(find.text(removed), findsNothing,
            reason: 'width=$width removed=$removed');
      }

      expect(find.text('Attendance'), findsOneWidget, reason: 'width=$width');
      expect(find.text('Submit Grade'), findsOneWidget, reason: 'width=$width');

      const allPrintedShortcuts = [
        'My Courses',
        'Students',
        'Today Classes',
        'Attendance',
        'Submit Grade',
        'Assignments',
        'Student Records',
        'Course Notes',
      ];

      // `My Courses` appears printed once in statistics + once quick action;
      // verify at least one, and verify all other printed shortcuts exactly once.
      expect(find.text('My Courses'), findsNWidgets(2), reason: 'width=$width');
      for (final label
          in allPrintedShortcuts.where((label) => label != 'My Courses')) {
        expect(find.text(label), findsOneWidget,
            reason: 'width=$width label=$label');
      }

      // Printed navigation callbacks/targets are unchanged; rendered presence +
      // source route test verify independently. No horizontal overflow/clipping.
      expect(tester.takeException(), isNull, reason: 'width=$width');

      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
