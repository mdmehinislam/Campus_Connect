import 'dart:io';

import 'package:campus_connect/features/dashboard/admin_dashboard.dart';
import 'package:campus_connect/models/user_model.dart';
import 'package:campus_connect/providers/campus_provider.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

void main() {
  setUpAll(() async {
    FirebasePlatform.instance = _FakeFirebasePlatform();
    await Firebase.initializeApp();
  });

  testWidgets(
      'Coordinator printed Pending Results and Published Groups open separate Grade Management tabs',
      (tester) async {
    tester.view.physicalSize = const Size(320, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final campus = CampusProvider();
    addTearDown(campus.dispose);
    final user = UserModel(
      uid: 'coord-1',
      studentId: '',
      name: 'Coordinator',
      email: 'coordinator@example.com',
      role: UserRole.programCoordinator,
      department: 'BSc in CSE',
      semester: '1st Semester',
    );

    final dynamic dashboardState = const AdminDashboard().createState();
    final stats = dashboardState.buildAdminStatsForTest(campus, user) as Widget;
    final destinations = <Object?>[];

    await tester.pumpWidget(
      MaterialApp(
        routes: {
          '/grade_management': (context) {
            destinations.add(ModalRoute.of(context)?.settings.arguments);
            return const Scaffold(body: Text('Grade destination'));
          },
        },
        home: Scaffold(
          body: SingleChildScrollView(child: stats),
        ),
      ),
    );
    await tester.pump();

    Future<void> tapPrinted(String label, Object? expectedArgument) async {
      final labelFinder = find.text(label);
      expect(labelFinder, findsOneWidget);
      final navigator = Navigator.of(tester.element(labelFinder));
      await tester.tap(labelFinder);
      await tester.pumpAndSettle();
      expect(destinations, contains(expectedArgument));
      expect(destinations.last, expectedArgument);

      // Return and select the other independently printed card.
      navigator.pop();
      await tester.pumpAndSettle();
    }

    await tapPrinted('Pending Results', 'pending');
    await tapPrinted('Published Groups', 'publish');
    expect(tester.takeException(), isNull);
  });

  test(
      'Coordinator printed Grade Management opens Grade Management independently',
      () {
    final source =
        File('lib/features/dashboard/admin_dashboard.dart').readAsStringSync();
    final gradeManagementTitle = source.indexOf("title: 'Grade Management'");
    final gradeManagementStart =
        source.lastIndexOf('_buildOperationCard', gradeManagementTitle);
    final gradeManagementBlock = source.substring(
      gradeManagementStart,
      gradeManagementStart + 500,
    );

    expect(gradeManagementBlock, contains('_buildOperationCard'));
    expect(gradeManagementBlock,
        contains("Navigator.pushNamed(context, '/grade_management')"));
    expect(gradeManagementBlock, isNot(contains("arguments: 'pending'")));
    expect(gradeManagementBlock, isNot(contains("arguments: 'publish'")));
  });
}
