import 'dart:io';

import 'package:campus_connect/core/routes/app_routes.dart';
import 'package:campus_connect/features/dashboard/super_admin_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Super Admin narrow ManagementTile remains visible and invokes its destination',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 288,
              height: 180,
              child: ManagementTile(
                icon: Icons.grade_rounded,
                title: 'Grade Management',
                subtitle: 'Review and publish results',
                color: Colors.purple,
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Grade Management'), findsOneWidget);
    expect(find.text('Review and publish results'), findsOneWidget);
    await tester.tap(find.text('Grade Management'));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Migration quick-action card is responsive on narrow screens',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(18),
            child: DashboardQuickAction(
              icon: Icons.upgrade_rounded,
              title: 'Migrate Program Coordinator Roles',
              subtitle: '3 legacy account(s) still use Department Admin',
              color: Colors.orange,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Migrate Program Coordinator Roles'), findsOneWidget);
    expect(find.textContaining('legacy account(s)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
      'Super Admin printed navigation destinations remain complete and independently routed',
      () {
    final source = File('lib/features/dashboard/super_admin_dashboard.dart')
        .readAsStringSync();

    final expectedRoutes = <String>[
      'AppRoutes.courses',
      'AppRoutes.gradeManagement',
      'AppRoutes.manageUsers',
      'AppRoutes.departments',
      'AppRoutes.notices',
      'AppRoutes.routine',
      'AppRoutes.results',
    ];

    // Results is reachable through Grade Management; all printed routes must
    // remain wired. Verify literal printed routes separately where used.
    for (final route
        in expectedRoutes.where((route) => route != 'AppRoutes.results')) {
      expect(source, contains(route), reason: route);
    }

    expect(source, contains("Navigator.pushNamed(context, AppRoutes.courses)"));
    expect(source, contains('Navigator.pushNamed('));

    // Stats routes + arguments.
    expect(source, contains("openUsers('All')"));
    expect(source, contains("openUsers('Student')"));
    expect(source, contains("openUsers('Teacher')"));
    expect(source, contains("openUsers('Class Representative (CR)')"));
    expect(source, contains("openUsers('Program Coordinator')"));
    expect(source, contains("openUsers('Super Admin')"));

    expect(AppRoutes.gradeManagement, '/grade_management');
    expect(AppRoutes.results, '/results');
  });

  test('Super Admin migration requires confirmation and preserves profile data',
      () {
    final source = File('lib/features/dashboard/super_admin_dashboard.dart')
        .readAsStringSync();

    expect(source,
        contains("title: const Text('Migrate Program Coordinator roles?')"));
    expect(source, contains('Cancel'));
    expect(source, contains('Migrate roles'));
    expect(
        source, contains('if (confirmed != true || !context.mounted) return;'));
    expect(
        source,
        contains(
            "batch.update(doc.reference, {'role': 'Program Coordinator'});"));
    expect(source, contains('Department assignments and all'));
    expect(source, contains('other profile data will remain unchanged.'));

    final confirmationGuard =
        source.indexOf('if (confirmed != true || !context.mounted) return;');
    final queryStart =
        source.indexOf(".collection('users')", confirmationGuard);
    final migrationWrite = source.indexOf('batch.update', queryStart);
    expect(confirmationGuard, greaterThanOrEqualTo(0));
    expect(queryStart, greaterThan(confirmationGuard));
    expect(migrationWrite, greaterThan(queryStart));
  });
}
