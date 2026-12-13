import 'package:campus_connect/core/utils/department.dart';
import 'package:campus_connect/features/notices/notices_screen.dart';
import 'package:campus_connect/models/notice_model.dart';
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

NoticeModel _notice({
  required String title,
  required String department,
  required String audience,
  String creatorRole = 'CR',
}) {
  return NoticeModel(
    id: 'notice-$title',
    title: title,
    department: department,
    date: '01 Jan',
    category: 'Academic',
    content: 'Content',
    author: 'Author',
    creatorUid: 'creator-1',
    creatorRole: creatorRole,
    audience: audience,
  );
}

bool _visible(
  UserRole role,
  String userDepartment,
  NoticeModel notice,
) {
  return canUserSeeNotice(
    userRole: role,
    userDepartment: userDepartment,
    notice: notice,
  );
}

void main() {
  group('normalizeDepartment', () {
    test('CSE and BSc in CSE are equivalent regardless of case/whitespace', () {
      expect(normalizeDepartment('CSE'), 'cse');
      expect(normalizeDepartment('cse'), 'cse');
      expect(normalizeDepartment(' BSc in CSE '), 'cse');
      expect(normalizeDepartment('bsc   in   cse'), 'cse');
      expect(isSameDepartment('CSE', 'BSc in CSE'), isTrue);
      expect(isSameDepartment('BSc in CSE', 'CSE'), isTrue);
    });

    test('other departments stay distinct and are not aliased', () {
      expect(normalizeDepartment('EEE'), 'eee');
      expect(normalizeDepartment('BBA'), 'bba');
      expect(normalizeDepartment('Civil'), 'civil');
      expect(normalizeDepartment('Textile'), 'textile');
      expect(normalizeDepartment('LLB'), 'llb');
      expect(normalizeDepartment('English'), 'english');

      expect(isSameDepartment('CSE', 'EEE'), isFalse);
      expect(isSameDepartment('BSc in CSE', 'BBA'), isFalse);
      expect(isSameDepartment('Civil', 'Textile'), isFalse);
      expect(isSameDepartment('LLB', 'English'), isFalse);
    });

    test('All is a scope, not a department', () {
      expect(normalizeDepartment('All'), 'all');
      expect(isSameDepartment('All', 'CSE'), isFalse);
      expect(isSameDepartment('CSE', 'All'), isFalse);
    });
  });

  group('canUserSeeNotice department equivalence', () {
    test('1. CR notice under CSE visible to BSc in CSE student', () {
      final notice = _notice(
        title: 'CR CSE',
        department: 'CSE',
        audience: 'students_cr',
      );
      expect(_visible(UserRole.student, 'BSc in CSE', notice), isTrue);
    });

    test('2. CR notice under BSc in CSE visible to CSE student', () {
      final notice = _notice(
        title: 'CR BSc',
        department: 'BSc in CSE',
        audience: 'students_cr',
      );
      expect(_visible(UserRole.student, 'CSE', notice), isTrue);
    });

    test('3. Teacher notice under CSE visible to BSc in CSE student', () {
      final notice = _notice(
        title: 'Teacher CSE',
        department: 'CSE',
        audience: 'students_cr_teachers',
        creatorRole: 'Teacher',
      );
      expect(_visible(UserRole.student, 'BSc in CSE', notice), isTrue);
    });

    test('4. Teacher notice under BSc in CSE visible to CSE student', () {
      final notice = _notice(
        title: 'Teacher BSc',
        department: 'BSc in CSE',
        audience: 'students_cr_teachers',
        creatorRole: 'Teacher',
      );
      expect(_visible(UserRole.student, 'CSE', notice), isTrue);
    });

    test('5. Students from other departments cannot see these notices', () {
      final crNotice = _notice(
        title: 'CR',
        department: 'CSE',
        audience: 'students_cr',
      );
      final teacherNotice = _notice(
        title: 'Teacher',
        department: 'BSc in CSE',
        audience: 'students_cr_teachers',
        creatorRole: 'Teacher',
      );

      for (final department in [
        'EEE',
        'BBA',
        'Civil',
        'Textile',
        'LLB',
        'English'
      ]) {
        expect(_visible(UserRole.student, department, crNotice), isFalse,
            reason: department);
        expect(_visible(UserRole.student, department, teacherNotice), isFalse,
            reason: department);
      }
    });

    test('6. CR notice remains invisible to Teachers', () {
      final notice = _notice(
        title: 'CR',
        department: 'CSE',
        audience: 'students_cr',
      );
      expect(_visible(UserRole.teacher, 'CSE', notice), isFalse);
      expect(_visible(UserRole.teacher, 'BSc in CSE', notice), isFalse);
    });

    test('7. Teacher notice visible to Students, CRs and Teachers', () {
      final notice = _notice(
        title: 'Teacher',
        department: 'CSE',
        audience: 'students_cr_teachers',
        creatorRole: 'Teacher',
      );
      expect(_visible(UserRole.student, 'BSc in CSE', notice), isTrue);
      expect(_visible(UserRole.cr, 'CSE', notice), isTrue);
      expect(_visible(UserRole.teacher, 'BSc in CSE', notice), isTrue);
    });

    test(
        '8. Coordinator/Super Admin and admin-only audience restrictions unchanged',
        () {
      final everyone = _notice(
        title: 'Everyone',
        department: 'CSE',
        audience: 'everyone',
        creatorRole: 'Super Admin',
      );
      final teachersAdmins = _notice(
        title: 'Teachers Admins',
        department: 'CSE',
        audience: 'teachers_admins',
        creatorRole: 'Program Coordinator',
      );
      final crOnly = _notice(
        title: 'CR only',
        department: 'CSE',
        audience: 'students_cr',
      );
      final teacherOnly = _notice(
        title: 'Teacher audience',
        department: 'CSE',
        audience: 'students_cr_teachers',
      );

      for (final adminRole in [
        UserRole.programCoordinator,
        UserRole.superAdmin
      ]) {
        expect(_visible(adminRole, 'CSE', everyone), isTrue);
        expect(_visible(adminRole, 'CSE', teachersAdmins), isTrue);
        expect(_visible(adminRole, 'CSE', crOnly), isFalse);
        expect(_visible(adminRole, 'CSE', teacherOnly), isFalse);
      }

      for (final role in [UserRole.student, UserRole.cr]) {
        expect(_visible(role, 'CSE', teachersAdmins), isFalse);
      }

      expect(_visible(UserRole.teacher, 'CSE', teachersAdmins), isTrue);
      expect(_visible(UserRole.teacher, 'CSE', everyone), isTrue);
    });

    test('9. All department behavior remains unchanged', () {
      final allNotice = _notice(
        title: 'All',
        department: 'All',
        audience: 'students_cr_teachers',
      );

      expect(_visible(UserRole.student, 'EEE', allNotice), isTrue);
      expect(_visible(UserRole.student, 'BSc in CSE', allNotice), isTrue);
      expect(_visible(UserRole.teacher, 'BBA', allNotice), isTrue);

      // Super Admin bypasses the department check, not the audience policy.
      final crOnly = _notice(
        title: 'CR only',
        department: 'CSE',
        audience: 'students_cr',
      );
      expect(_visible(UserRole.superAdmin, 'All Departments', crOnly), isFalse);
      final allEveryone = _notice(
        title: 'All everyone',
        department: 'All',
        audience: 'everyone',
      );
      expect(
          _visible(UserRole.superAdmin, 'All Departments', allEveryone), isTrue);
    });
  });

  testWidgets(
      'Student notices screen shows equivalent-department notices at 390px',
      (tester) async {
    FirebasePlatform.instance = _FakeFirebasePlatform();
    await Firebase.initializeApp();

    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = AuthProvider();
    final campus = CampusProvider.forTest();
    addTearDown(auth.dispose);
    addTearDown(campus.dispose);

    campus.seedNoticesForTest([
      _notice(
          title: 'CR under CSE', department: 'CSE', audience: 'students_cr'),
      _notice(
        title: 'Teacher under BSc',
        department: 'BSc in CSE',
        audience: 'students_cr_teachers',
        creatorRole: 'Teacher',
      ),
      _notice(
          title: 'Other department', department: 'EEE', audience: 'everyone'),
    ]);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<CampusProvider>.value(value: campus),
        ],
        child: const MaterialApp(home: NoticesScreen()),
      ),
    );
    await tester.pump();
    auth.setCurrentUserForTest(UserModel(
      uid: 'student-1',
      studentId: '001',
      name: 'Student',
      email: 'student@example.com',
      role: UserRole.student,
      department: 'BSc in CSE',
      semester: '6th Semester',
    ));
    await tester.pump();

    expect(find.text('CR under CSE'), findsOneWidget);
    expect(find.text('Teacher under BSc'), findsOneWidget);
    expect(find.text('Other department'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
