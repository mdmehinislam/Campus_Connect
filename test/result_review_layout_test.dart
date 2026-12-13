import 'package:campus_connect/features/results/grade_management_screen.dart';
import 'package:campus_connect/models/user_model.dart';
import 'package:campus_connect/providers/auth_provider.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FakeFirebasePlatform extends FirebasePlatform {
  FirebaseAppPlatform? _app;
  FirebaseOptions get _options => const FirebaseOptions(
        apiKey: 'test-api-key',
        appId: 'test-app-id',
        messagingSenderId: 'test-sender',
        projectId: 'test-project',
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

void main() {
  setUpAll(() async {
    FirebasePlatform.instance = _FakeFirebasePlatform();
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'test-api-key',
        appId: 'test-app-id',
        messagingSenderId: 'test-sender',
        projectId: 'test-project',
      ),
    );
  });

  Future<AuthProvider> pumpAdmin(
    WidgetTester tester, {
    required UserRole role,
    required String tab,
    List<Map<String, dynamic>> results = const [],
    List<Map<String, dynamic>> pendingComponents = const [],
    double width = 320,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = AuthProvider();
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp(
          home: GradeManagementScreen(initialAdminTab: tab),
        ),
      ),
    );
    await tester.pump();
    auth.setCurrentUserForTest(UserModel(
      uid: 'admin-1',
      studentId: '',
      name: 'Admin',
      email: 'admin@example.com',
      role: role,
      department: 'BSc in CSE',
      semester: '1st Semester',
    ));

    final state = tester.state(find.byType(GradeManagementScreen)) as dynamic;
    state.seedAdminReviewForTest(
      results: results,
      pendingComponents: pendingComponents,
      tab: tab,
    );
    await tester.pump();
    return auth;
  }

  testWidgets(
      'Component Review Queue remains rendered and actions visible on narrow screens',
      (tester) async {
    await pumpAdmin(
      tester,
      role: UserRole.programCoordinator,
      tab: 'components',
      pendingComponents: [
        {
          'id': 'c1_assignment',
          'courseId': 'c1',
          'courseCode': 'CSE-341',
          'courseTitle': 'Software Engineering',
          'componentKey': 'assignment',
          'title': 'Assignment',
          'status': 'pending_review',
          'semester': '1st Semester',
          'department': 'BSc in CSE',
          'studentCount': 30,
          'version': 1,
          'maxMarks': 10,
        },
      ],
    );
    expect(find.text('Component Review Queue'), findsOneWidget);
    expect(find.text('View Students'), findsOneWidget);
    expect(find.text('Return'), findsOneWidget);
    expect(find.text('Approve'), findsOneWidget);

    for (final label in ['View Students', 'Return', 'Approve']) {
      final finder = find.text(label);
      expect(finder, findsOneWidget);
      expect(tester.getRect(finder).left, greaterThanOrEqualTo(0));
      expect(tester.getRect(finder).right, lessThanOrEqualTo(320));
      expect(tester.getRect(finder).top, greaterThanOrEqualTo(0));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Published Groups rendered separators are clean and narrow layout does not overflow',
      (tester) async {
    await pumpAdmin(
      tester,
      role: UserRole.superAdmin,
      tab: 'publish',
      results: [
        {
          'id': 'r1',
          'courseId': 'c1',
          'courseCode': 'CSE-341',
          'courseTitle': 'Software Engineering',
          'studentName': 'Student',
          'studentId': '1',
          'semester': '1st Semester',
          'percentage': 0,
          'letterGrade': 'F',
          'gradePoint': 0,
          'status': 'published',
        },
      ],
    );

    expect(find.text('Published Course Groups'), findsOneWidget);
    expect(find.textContaining('CSE-341 · Software Engineering'), findsWidgets);
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pump();
    expect(find.textContaining('0% · F (0)'), findsOneWidget);
    expect(find.textContaining('Â'), findsNothing);
    expect(find.textContaining('Â·'), findsNothing);
    expect(find.textContaining('\uFFFD'), findsNothing);

    // Check every rendered text widget, not only source strings.
    final rendered = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? '')
        .join('\n');
    expect(rendered, contains('CSE-341 · Software Engineering'));
    expect(rendered, isNot(contains('Â·')));
    expect(rendered, isNot(contains('Â')));
    expect(rendered, isNot(contains('\uFFFD')));
    expect(rendered, isNot(contains('A^')));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Migration card responsive layout preserves confirmation path without executing migration',
      (tester) async {
    await pumpAdmin(
      tester,
      role: UserRole.superAdmin,
      tab: 'all',
    );

    expect(find.text('Migrate Older Published Results'), findsOneWidget);
    expect(find.textContaining('Keeps existing published records visible'),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Migrate Older Published Results'));
    await tester.pump();
    expect(find.text('Migrate existing published results?'), findsOneWidget);
    expect(find.textContaining('No marks or grades will be changed.'),
        findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Migrate'), findsOneWidget);

    // Leave without confirming. No migration API call is made.
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
