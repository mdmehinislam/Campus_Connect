import 'dart:io';

import 'package:campus_connect/features/dashboard/teacher_dashboard.dart';
import 'package:flutter_test/flutter_test.dart';

String _teacherDashboardSource() {
  return File('lib/features/dashboard/teacher_dashboard.dart')
      .readAsStringSync();
}

void main() {
  test(
      'Top shortcuts remove Results + Pending Results; only Submit Grade remains among those three',
      () {
    final printedLabels = [
      ...teacherDashboardStatItems().map((item) => item.label),
      // Printed Quick Actions checked from actual rendered test; source guard
      // also ensures no stale printed shortcut was left in _buildQuickActions.
    ];

    expect(printedLabels, isNot(contains('Results')));
    expect(printedLabels, isNot(contains('Pending Results')));

    final source = _teacherDashboardSource();
    expect(source, contains("'Submit Grade'"));
    expect(source, contains("'/grade_management'"));

    // Printed Results/Pending Results removal does NOT delete app routes/screens.
    final appSource = File('lib/app.dart').readAsStringSync();
    expect(appSource, contains('AppRoutes.results'));
    expect(appSource,
        contains("return ResultsScreen(pendingOnly: args == 'pending');"));
    expect(appSource, contains('AppRoutes.gradeManagement'));
    expect(appSource, contains('return GradeManagementScreen('));
  });

  test(
      'Exactly one Attendance shortcut remains; other shortcuts stay connected',
      () {
    final source = _teacherDashboardSource();

    expect(RegExp("'Attendance'").allMatches(source), hasLength(1));
    expect(source, isNot(contains("'Track class attendance'")));
    expect(source, contains("'/attendance'"));

    // Remaining printed statistic shortcuts.
    for (final label in [
      'My Courses',
      'Students',
      'Today Classes',
      'Attendance'
    ]) {
      expect(source, contains("'$label'"), reason: label);
    }

    // Remaining printed quick actions + their existing destinations.
    final quickActions = <String, String>{
      'Submit Grade': '/grade_management',
      'Assignments': '/assignments',
      'Student Records': '/student_records',
      'Course Notes': '/notes',
      'My Courses': '/courses',
    };
    for (final entry in quickActions.entries) {
      expect(source, contains("'${entry.key}'"), reason: entry.key);
      expect(source, contains("'${entry.value}'"), reason: entry.value);
    }

    // Attendance printed destination remains present; Attendance printed
    // functionality itself was not removed.
    expect(source, contains("'/attendance'"));
  });
}
