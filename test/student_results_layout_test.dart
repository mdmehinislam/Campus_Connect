import 'package:campus_connect/features/results/results_screen.dart';
import 'package:campus_connect/models/component_mark_model.dart';
import 'package:campus_connect/models/result_model.dart';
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

PublishedComponentMark _component(String key, {double marks = 1}) {
  return PublishedComponentMark(
    courseId: 'course-1',
    courseCode: 'CSE-341',
    courseTitle: 'Software Engineering',
    semester: '1st Semester',
    componentKey: key,
    title: PublishedComponentMark.componentTitles[key] ?? key,
    marks: marks,
    maxMarks: PublishedComponentMark.componentMaxMarks[key] ?? 0,
    markStatus: 'present',
    version: 1,
  );
}

void main() {
  setUpAll(() async {
    FirebasePlatform.instance = _FakeFirebasePlatform();
    await Firebase.initializeApp();
  });

  Future<CampusProvider> pumpResults(
    WidgetTester tester, {
    double width = 320,
    List<SemesterResult> results = const [],
    List<PublishedComponentMark> componentMarks = const [],
  }) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = AuthProvider();
    final campus = CampusProvider();
    addTearDown(auth.dispose);
    addTearDown(campus.dispose);

    final testUser = UserModel(
      uid: 'student-1',
      studentId: '001',
      name: 'Student',
      email: 'student@example.com',
      role: UserRole.student,
      department: 'BSc in CSE',
      semester: '1st Semester',
      cgpa: 3.5,
    );
    campus.setAcademicUserKeyForTest(
      '${testUser.uid}_${testUser.role.name}_${testUser.studentId}_${testUser.department}_${testUser.semester}',
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<CampusProvider>.value(value: campus),
        ],
        child: const MaterialApp(home: ResultsScreen()),
      ),
    );
    await tester.pump();
    auth.setCurrentUserForTest(testUser);
    await tester.pump();

    campus.seedAcademicResultsForTest(
      results: results,
      componentMarks: componentMarks,
    );
    await tester.pump();
    return campus;
  }

  testWidgets(
      'Student Academic Results retains CGPA SGPA Course-wise; duplicate Published Component Marks removed',
      (tester) async {
    final grade = CourseGrade(
      courseCode: 'CSE-341',
      courseTitle: 'Software Engineering',
      credits: 3,
      letterGrade: 'A',
      gradePoint: 3.75,
      status: 'published',
      attendanceScore: 5,
      midtermScore: 24,
      finalExamScore: 32,
      assignmentScore: 8,
      classTestScore: 8,
      presentationScore: 4,
      totalMarks: 81,
      percentage: 81,
    );

    await pumpResults(
      tester,
      results: [
        SemesterResult(semester: '1st Semester', grades: [grade]),
      ],
      componentMarks:
          PublishedComponentMark.orderedKeys.map(_component).toList(),
    );

    expect(find.text('Cumulative GPA (CGPA)'), findsOneWidget); // CGPA
    expect(find.textContaining('SGPA:'), findsOneWidget); // SGPA
    expect(find.text('Course-wise Grades'), findsOneWidget);
    expect(find.text('Published Component Marks'), findsNothing);
    expect(find.text('CSE-341'), findsWidgets); // course code
    expect(find.text('Software Engineering'), findsOneWidget); // course name
    expect(find.text('A (3.75)'), findsOneWidget); // course grade

    for (final component in [
      'CT',
      'Midterm',
      'Assignment',
      'Attendance',
      'Presentation',
      'Final',
    ]) {
      expect(find.text(component), findsOneWidget, reason: component);
    }

    // Preserve existing printed Course-wise order, not rearrange printed marks.
    const orderedComponents = [
      'Attendance',
      'Midterm',
      'Final',
      'Assignment',
      'CT',
      'Presentation',
    ];
    final renderedTexts = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? '')
        .toList();
    final componentPositions = [
      for (final component in orderedComponents)
        renderedTexts.indexOf(component),
    ];
    expect(componentPositions, everyElement(greaterThanOrEqualTo(0)));
    expect(componentPositions, orderedEquals([...componentPositions]..sort()));

    // Preserve information + Score Breakdown within the existing course card.
    expect(find.text('3 Credits'), findsOneWidget);
    expect(find.textContaining('Score:'), findsOneWidget);
    expect(find.text('Score Breakdown'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'All six components remain printed; Pending components never display as zero',
      (tester) async {
    await pumpResults(
      tester,
      componentMarks: [
        _component('ct', marks: 0), // explicitly published zero remains 0/10
        _component('final', marks: 30),
      ],
    );

    for (final component in PublishedComponentMark.orderedKeys) {
      final title =
          PublishedComponentMark.componentTitles[component] ?? component;
      expect(find.text(title), findsOneWidget, reason: title);
    }

    // Four absent components + one unpublished source component? CT + Final are
    // published; all other four print Pending / max. No absent mark prints 0.
    expect(find.text('0/10'), findsOneWidget); // explicitly published CT zero
    expect(find.text('30/40'), findsOneWidget);
    expect(find.textContaining('Pending / '), findsNWidgets(4));

    final rendered = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? '')
        .join('\n');
    expect(rendered, contains('Pending / '));
    // Only explicitly published CT is 0/10. No pending `0/...` values.
    expect(RegExp(r'Pending /').allMatches(rendered).length, 4);
    expect(rendered, isNot(contains('0/5')));
    expect(rendered, contains('0/10')); // legitimate explicitly published zero
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Score Breakdown uses two equal expanding columns and three equal-spaced rows at narrow/mobile widths',
      (tester) async {
    for (final width in [320.0, 360.0, 390.0, 412.0]) {
      await pumpResults(
        tester,
        width: width,
        componentMarks:
            PublishedComponentMark.orderedKeys.map(_component).toList(),
      );

      final scrollable = find
          .descendant(
            of: find.byType(SingleChildScrollView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Score Breakdown'),
        200,
        scrollable: scrollable,
      );
      await tester.pump();

      const componentPadding = EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 9,
      );
      final componentContainers = tester
          .widgetList<Container>(find.byType(Container))
          .where((container) => container.padding == componentPadding)
          .toList();
      expect(componentContainers, hasLength(6), reason: 'width=$width');

      final rects = [
        for (final container in componentContainers)
          tester.getRect(find.byWidget(container)),
      ];
      const spacing = 8.0;
      final areaLeft = rects.first.left;
      final areaRight = rects[1].right;
      final availableInnerWidth = areaRight - areaLeft;
      final expectedColumnWidth = (availableInnerWidth - spacing) / 2;

      for (var row = 0; row < 3; row++) {
        final left = rects[row * 2];
        final right = rects[row * 2 + 1];

        expect(left.left, areaLeft, reason: 'width=$width row=$row');
        expect(right.right, areaRight, reason: 'width=$width row=$row');
        expect(left.width, right.width, reason: 'width=$width row=$row');
        expect(left.width, expectedColumnWidth,
            reason: 'width=$width row=$row');
        expect(right.left - left.right, spacing,
            reason: 'width=$width row=$row');

        if (row < 2) {
          final nextLeftTop = rects[(row + 1) * 2].top;
          final nextRightTop = rects[(row + 1) * 2 + 1].top;
          final nextTop =
              nextLeftTop < nextRightTop ? nextLeftTop : nextRightTop;
          final rowBottom =
              left.bottom > right.bottom ? left.bottom : right.bottom;
          expect(nextTop - rowBottom, spacing, reason: 'width=$width row=$row');
        }
      }

      // Together both columns + column spacing consume all remaining width;
      // no unused area remains on the right. No large blank right-side region.
      expect(rects[1].right, rects[0].left + expectedColumnWidth * 2 + spacing);
      expect(tester.takeException(), isNull, reason: 'width=$width');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
      'Course-wise card uses available width with equal horizontal insets at narrow/mobile widths',
      (tester) async {
    for (final width in [320.0, 360.0, 390.0, 412.0, 800.0]) {
      await pumpResults(
        tester,
        width: width,
        componentMarks:
            PublishedComponentMark.orderedKeys.map(_component).toList(),
      );

      await tester.scrollUntilVisible(
        find.text('Score Breakdown'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(SingleChildScrollView).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();

      final courseCard = tester
          .widgetList<Container>(find.byType(Container))
          .firstWhere((container) =>
              container.padding == const EdgeInsets.all(16) &&
              container.margin == const EdgeInsets.only(bottom: 12));
      final rect = tester.getRect(find.byWidget(courseCard));
      expect(rect.left, 16, reason: 'width=$width');
      expect(rect.right, width - 16, reason: 'width=$width');
      expect(rect.width, width - 32, reason: 'width=$width');
      expect(tester.takeException(), isNull, reason: 'width=$width');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
      'Equal outer padding + stretched sections + consistent gaps at narrow/mobile widths; no horizontal overflow',
      (tester) async {
    for (final width in [320.0, 360.0, 390.0, 412.0, 800.0]) {
      await pumpResults(
        tester,
        width: width,
        componentMarks:
            PublishedComponentMark.orderedKeys.map(_component).toList(),
      );

      final scrollView = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView).first,
      );
      final resolvedPadding = scrollView.padding!.resolve(TextDirection.ltr);
      expect(resolvedPadding.left, resolvedPadding.right,
          reason: 'width=$width');
      expect(resolvedPadding.left, 16, reason: 'width=$width');
      expect(resolvedPadding.right, 16, reason: 'width=$width');

      final column = scrollView.child as Column;
      expect(column.crossAxisAlignment, CrossAxisAlignment.stretch);

      // Verify actual rendered alignment, not only padding constants.
      final cgpaContainer = tester
          .widgetList<Container>(find.byType(Container))
          .firstWhere(
              (container) => container.padding == const EdgeInsets.all(22));
      final cgpaRect = tester.getRect(find.byWidget(cgpaContainer));
      expect(cgpaRect.left, resolvedPadding.left, reason: 'CGPA width=$width');
      expect(cgpaRect.right, width - resolvedPadding.right,
          reason: 'CGPA width=$width');
      expect(
          cgpaRect.width, width - resolvedPadding.left - resolvedPadding.right);
      expect(tester.takeException(), isNull, reason: 'width=$width');

      // Rebuild at next width cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
