import 'dart:io';

import 'package:campus_connect/widgets/teacher_curved_navigation_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Curved Teacher navigation renders all destinations + independently invokes callbacks at tested widths',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;

    const expectedDestinations = [
      'Home',
      'Routine',
      'Community',
      'Notices',
      'Profile'
    ];
    expect(
      TeacherCurvedNavigationBar.destinations.map((item) => item.$3).toList(),
      expectedDestinations,
    );

    for (final width in [320.0, 360.0, 390.0, 412.0, 800.0]) {
      tester.view.physicalSize = Size(width, 800);
      var selectedIndex = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: const SizedBox.expand(),
            bottomNavigationBar: SafeArea(
              top: false,
              child: StatefulBuilder(
                builder: (context, setState) {
                  return TeacherCurvedNavigationBar(
                    currentIndex: selectedIndex,
                    onTap: (index) {
                      setState(() => selectedIndex = index);
                    },
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      for (final label in expectedDestinations) {
        expect(find.text(label), findsOneWidget,
            reason: 'width=$width label=$label');
        final rect = tester.getRect(find.text(label));
        expect(rect.left, greaterThanOrEqualTo(0),
            reason: 'width=$width label=$label');
        expect(rect.right, lessThanOrEqualTo(width),
            reason: 'width=$width label=$label');
        expect(rect.top, greaterThanOrEqualTo(0));
      }

      for (var index = 0; index < expectedDestinations.length; index++) {
        await tester.tap(find.text(expectedDestinations[index]));
        await tester.pump(const Duration(milliseconds: 300));
        expect(selectedIndex, index, reason: 'width=$width index=$index');
      }

      expect(tester.takeException(), isNull, reason: 'width=$width');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  test(
      'Selected transition + curved painter + safe-area teacher-only scope preserved',
      () {
    final navSource = File('lib/widgets/teacher_curved_navigation_bar.dart')
        .readAsStringSync();
    final homeSource =
        File('lib/features/dashboard/home_screen.dart').readAsStringSync();

    expect(navSource, contains('Curves.easeOutCubic'));
    expect(navSource, contains('Duration(milliseconds: 260)'));
    expect(navSource, contains('AnimatedSlide'));
    expect(navSource, contains('AnimatedScale'));
    expect(navSource, contains('CustomPaint'));
    expect(navSource, contains('_CurvedNavigationPainter'));
    expect(navSource, contains('Clip.none'));

    expect(homeSource, contains('user.role == UserRole.teacher'));
    expect(homeSource, contains('TeacherCurvedNavigationBar'));
    expect(homeSource, contains('SafeArea('));
    expect(homeSource, contains('currentIndex: _currentIndex'));
    expect(homeSource, contains('_currentIndex = index'));
    expect(homeSource,
        contains(': LayoutBuilder(')); // unchanged shared navigation branch

    for (final role in ['student', 'cr', 'programCoordinator', 'superAdmin']) {
      expect(homeSource, contains('UserRole.$role'));
    }
  });
}
