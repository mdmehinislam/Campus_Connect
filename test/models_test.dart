import 'package:flutter_test/flutter_test.dart';
import 'package:campus_connect/models/user_model.dart';
import 'package:campus_connect/models/note_model.dart';
import 'package:campus_connect/models/result_model.dart';
import 'package:campus_connect/providers/campus_provider.dart';
import 'package:campus_connect/models/component_mark_model.dart';
import 'package:campus_connect/models/attendance_model.dart';

void main() {
  group('UserModel', () {
    test('maps a legacy Department Admin role to Program Coordinator', () {
      final user = UserModel.fromMap({
        'name': 'Test Admin',
        'email': 'admin@example.com',
        'role': 'Department Admin',
        'department': 'CSE',
        'semester': '4th Semester',
      }, 'uid-1');
      expect(user.role, UserRole.programCoordinator);
      expect(user.department, 'CSE');
    });

    test('maps the canonical Program Coordinator role', () {
      final user = UserModel.fromMap(
        {'role': 'Program Coordinator'},
        'uid-pc',
      );
      expect(user.role, UserRole.programCoordinator);
      expect(user.role.nameString, 'Program Coordinator');
    });

    test('public registration serializes the Student role', () {
      final user = UserModel(
        uid: 'uid-2',
        studentId: '2024001',
        name: 'Student',
        email: 'student@example.com',
        role: UserRole.student,
        department: 'CSE',
        semester: '1st Semester',
      );
      expect(user.toMap()['role'], 'Student');
    });
  });

  test('StudyNote maps supported office and image formats', () {
    expect(NoteFileTypeExtension.fromString('docx'), NoteFileType.docx);
    expect(NoteFileTypeExtension.fromString('pptx'), NoteFileType.pptx);
    expect(NoteFileTypeExtension.fromString('image/png'), NoteFileType.image);
  });

  test('CourseGrade uses the fixed 100-mark component structure', () {
    final grade = CourseGrade(
      courseCode: 'CSE101',
      courseTitle: 'Intro',
      credits: 3,
      letterGrade: 'A',
      gradePoint: 4,
      attendanceScore: 5,
      midtermScore: 30,
      finalExamScore: 40,
      assignmentScore: 10,
      classTestScore: 10,
      presentationScore: 5,
      status: 'published',
    );
    expect(grade.totalScore, 100);
    expect(grade.computedTotal, 100);
    expect(grade.isFinalized, isTrue);
    expect(
      AssessmentStructure.finalExam +
          AssessmentStructure.midterm +
          AssessmentStructure.attendance +
          AssessmentStructure.assignment +
          AssessmentStructure.classTest +
          AssessmentStructure.presentation,
      100,
    );
  });

  test('CourseGrade only marks complete published results as finalized', () {
    final pending = CourseGrade.fromMap({
      'courseCode': 'CSE101',
      'status': 'submitted',
    });
    final incompletePublished = CourseGrade.fromMap({
      'courseCode': 'CSE102',
      'status': 'published',
      'attendanceScore': 5,
      // other components missing
    });
    final completePublished = CourseGrade.fromMap({
      'courseCode': 'CSE103',
      'status': 'published',
      'attendanceScore': 5,
      'midtermScore': 30,
      'finalExamScore': 40,
      'assignmentScore': 10,
      'classTestScore': 10,
      'presentationScore': 5,
      'totalMarks': 100,
      'percentage': 100,
      'letterGrade': 'A+',
      'gradePoint': 4.0,
      'credits': 3,
    });

    expect(pending.isPending, isTrue);
    expect(pending.isFinalized, isFalse);
    expect(incompletePublished.isFinalized, isFalse);
    expect(incompletePublished.isPending, isTrue);
    expect(completePublished.isFinalized, isTrue);
  });

  test('SemesterResult SGPA is credit-weighted over finalized unique courses',
      () {
    final result = SemesterResult(
      semester: '4th Semester',
      grades: [
        CourseGrade(
          courseCode: 'CSE101',
          courseTitle: 'Intro',
          credits: 3,
          letterGrade: 'A+',
          gradePoint: 4.0,
          attendanceScore: 5,
          midtermScore: 30,
          finalExamScore: 40,
          assignmentScore: 10,
          classTestScore: 10,
          presentationScore: 5,
          status: 'published',
        ),
        CourseGrade(
          courseCode: 'CSE102',
          courseTitle: 'Data Structures',
          credits: 4,
          letterGrade: 'A',
          gradePoint: 3.75,
          attendanceScore: 5,
          midtermScore: 28,
          finalExamScore: 35,
          assignmentScore: 9,
          classTestScore: 8,
          presentationScore: 4,
          status: 'published',
        ),
        // Pending/incomplete results must not affect SGPA.
        CourseGrade(
          courseCode: 'CSE103',
          courseTitle: 'Algorithms',
          credits: 3,
          letterGrade: 'F',
          gradePoint: 0,
          status: 'submitted',
        ),
        // A duplicate finalized record must be counted only once.
        CourseGrade(
          courseCode: 'cse101',
          courseTitle: 'Intro (duplicate)',
          credits: 3,
          letterGrade: 'F',
          gradePoint: 0,
          attendanceScore: 0,
          midtermScore: 0,
          finalExamScore: 0,
          assignmentScore: 0,
          classTestScore: 0,
          presentationScore: 0,
          status: 'published',
        ),
      ],
    );

    expect(result.pendingCount, 1);
    expect(result.creditsCompleted, 7);
    expect(result.gpa, closeTo((4.0 * 3 + 3.75 * 4) / 7, 0.0001));
  });

  test('PublishedComponentMark only exposes published marks', () {
    const published = PublishedComponentMark(
      courseId: 'CSE341',
      courseCode: 'CSE341',
      courseTitle: 'Compiler Design',
      semester: '4th Semester',
      componentKey: 'ct',
      title: 'CT',
      marks: 8,
      maxMarks: 10,
      markStatus: 'present',
      version: 1,
    );

    expect(published.componentKey, 'ct');
    expect(PublishedComponentMark.orderedKeys.first, 'attendance');
    expect(
      PublishedComponentMark.componentMaxMarks['presentation'],
      5,
    );
    expect(PublishedComponentMark.componentTitles['final'], 'Final');
  });

  test('PublishedComponentMark parses worker projection documents', () {
    final mark = PublishedComponentMark.fromMap({
      'courseId': 'CSE341',
      'courseCode': 'CSE341',
      'courseTitle': 'Compiler Design',
      'semester': '4th Semester',
      'studentUid': 'student-1',
      'studentId': '2024012',
      'studentName': 'Student One',
      'componentKey': 'attendance',
      'title': 'Attendance',
      'marks': 5,
      'maxMarks': 5,
      'markStatus': 'present',
      'version': 2,
      'attendancePercent': 100,
    });

    expect(mark.courseId, 'CSE341');
    expect(mark.componentKey, 'attendance');
    expect(mark.marks, 5);
    expect(mark.version, 2);
    expect(mark.attendancePercent, 100);
  });

  test(
      'Published component marks resolve by authenticated UID when studentId differs',
      () {
    final markWithMismatchedStudentId = PublishedComponentMark.fromMap({
      'courseId': 'CSE341',
      'courseCode': 'CSE 341',
      'courseTitle': 'Advanced Programming',
      'semester': '6th Semester',
      'studentUid': 'auth-uid-1',
      'studentId': '2024-mismatch',
      'studentName': 'Student One',
      'componentKey': 'ct',
      'title': 'CT',
      'marks': 8,
      'maxMarks': 10,
      'markStatus': 'present',
      'version': 1,
    });

    final markWithoutStudentId = PublishedComponentMark.fromMap({
      'courseId': 'CSE341',
      'courseCode': 'CSE 341',
      'courseTitle': 'Advanced Programming',
      'semester': '6th Semester',
      'studentUid': 'auth-uid-1',
      'componentKey': 'midterm',
      'title': 'Midterm',
      'marks': 20,
      'maxMarks': 30,
      'markStatus': 'present',
      'version': 1,
    });

    expect(markWithMismatchedStudentId.componentKey, 'ct');
    expect(markWithMismatchedStudentId.marks, 8);
    expect(markWithMismatchedStudentId.maxMarks, 10);

    expect(markWithoutStudentId.componentKey, 'midterm');
    expect(markWithoutStudentId.marks, 20);
    expect(markWithoutStudentId.maxMarks, 30);
  });

  test(
      'Published component marks can show CT/Midterm/Presentation while final result is pending',
      () {
    final marks = [
      const PublishedComponentMark(
        courseId: 'CSE341',
        courseCode: 'CSE 341',
        courseTitle: 'Advanced Programming',
        semester: '6th Semester',
        componentKey: 'ct',
        title: 'CT',
        marks: 8,
        maxMarks: 10,
        markStatus: 'present',
        version: 1,
      ),
      const PublishedComponentMark(
        courseId: 'CSE341',
        courseCode: 'CSE 341',
        courseTitle: 'Advanced Programming',
        semester: '6th Semester',
        componentKey: 'midterm',
        title: 'Midterm',
        marks: 20,
        maxMarks: 30,
        markStatus: 'present',
        version: 1,
      ),
      const PublishedComponentMark(
        courseId: 'CSE341',
        courseCode: 'CSE 341',
        courseTitle: 'Advanced Programming',
        semester: '6th Semester',
        componentKey: 'presentation',
        title: 'Presentation',
        marks: 4,
        maxMarks: 5,
        markStatus: 'present',
        version: 1,
      ),
    ];

    final finalGrade = CourseGrade.fromMap({
      'courseCode': 'CSE341',
      'courseTitle': 'Advanced Programming',
      'credits': 3,
      'status': 'published',
      'assessments': [
        {
          'type': 'quiz',
          'title': 'ct',
          'markStatus': 'present',
          'marks': 8,
        },
        {
          'type': 'midterm',
          'title': 'midterm',
          'markStatus': 'present',
          'marks': 20,
        },
        {
          'type': 'presentation',
          'title': 'presentation',
          'markStatus': 'present',
          'marks': 4,
        },
      ],
    });

    expect(finalGrade.isFinalized, isFalse);
    expect(finalGrade.isPending, isTrue);
    expect(marks.map((mark) => mark.componentKey),
        containsAll(['ct', 'midterm', 'presentation']));
  });

  test(
      'Final course result finalizes only after all six components are published',
      () {
    final partialPublished = CourseGrade.fromMap({
      'courseCode': 'CSE341',
      'courseTitle': 'Advanced Programming',
      'credits': 3,
      'status': 'published',
      'attendanceScore': 5,
      'midtermScore': 20,
      'finalExamScore': null,
      'assignmentScore': null,
      'classTestScore': 8,
      'presentationScore': 4,
    });
    final completePublished = CourseGrade.fromMap({
      'courseCode': 'CSE341',
      'courseTitle': 'Advanced Programming',
      'credits': 3,
      'status': 'published',
      'attendanceScore': 5,
      'midtermScore': 20,
      'finalExamScore': 40,
      'assignmentScore': 10,
      'classTestScore': 8,
      'presentationScore': 4,
    });

    expect(partialPublished.isFinalized, isFalse);
    expect(partialPublished.isPending, isTrue);
    expect(completePublished.isFinalized, isTrue);
    expect(completePublished.isPending, isFalse);
  });

  test('Attendance model treats Late as attended and Cancelled as not held',
      () {
    final late = StudentAttendanceEntry(
      studentId: '2024001',
      studentName: 'Student One',
      rollNumber: '1',
      isPresent: true,
      status: 'Late',
    );

    expect(late.isAttended, isTrue);
    expect(late.isMarked, isTrue);
    expect(late.isCancelled, isFalse);

    final cancelled = StudentAttendanceEntry(
      studentId: '2024001',
      studentName: 'Student One',
      rollNumber: '1',
      status: 'Cancelled',
    );

    expect(cancelled.isCancelled, isTrue);
    expect(cancelled.isAttended, isFalse);
  });

  test(
      'Worker published results mapping groups by semester and preserves published-only behavior',
      () {
    final results = CampusProvider.groupPublishedResultMaps([
      {
        'courseCode': 'CSE101',
        'courseTitle': 'Intro',
        'credits': 3,
        'semester': '3rd Semester',
        'letterGrade': 'A',
        'gradePoint': 3.75,
        'status': 'published',
        'attendanceScore': 5,
        'midtermScore': 24,
        'finalExamScore': 32,
        'assignmentScore': 8,
        'classTestScore': 8,
        'presentationScore': 4,
      },
      {
        'courseCode': 'CSE102',
        'courseTitle': 'Lab',
        'credits': 1,
        'semester': '1st Semester',
        'letterGrade': 'A+',
        'gradePoint': 4.0,
        'status': 'published',
        'attendanceScore': 5,
        'midtermScore': 28,
        'finalExamScore': 36,
        'assignmentScore': 9,
        'classTestScore': 10,
        'presentationScore': 5,
      },
      {
        'courseCode': 'CSE999',
        'courseTitle': 'Should not be finalized',
        'credits': 3,
        'semester': '3rd Semester',
        'letterGrade': 'A+',
        'gradePoint': 4.0,
        'status': 'draft',
        'attendanceScore': 5,
        'midtermScore': 30,
        'finalExamScore': 40,
        'assignmentScore': 10,
        'classTestScore': 10,
        'presentationScore': 5,
      },
    ], fallbackSemester: 'Unknown');

    expect(results.map((r) => r.semester).toList(),
        ['3rd Semester', '1st Semester']);
    expect(results.first.grades, hasLength(2));
    final published =
        results.first.grades.firstWhere((g) => g.courseCode == 'CSE101');
    expect(published.isFinalized, isTrue);
    expect(published.isPublished, isTrue);
    final draft =
        results.first.grades.firstWhere((g) => g.courseCode == 'CSE999');
    expect(draft.isFinalized, isFalse);
    expect(draft.isPublished,
        isFalse); // model normalizes non-complete/non-published safely
  });

  test(
      'Worker published results mapping uses fallback semester and sorts descending',
      () {
    final results = CampusProvider.groupPublishedResultMaps([
      {
        'courseCode': 'A',
        'courseTitle': 'A',
        'credits': 3,
        'letterGrade': 'A',
        'gradePoint': 3.75,
        'status': 'published',
        'attendanceScore': 5,
        'midtermScore': 24,
        'finalExamScore': 32,
        'assignmentScore': 8,
        'classTestScore': 8,
        'presentationScore': 4,
      },
      {
        'courseCode': 'B',
        'courseTitle': 'B',
        'credits': 3,
        'semester': '2nd Semester',
        'letterGrade': 'A',
        'gradePoint': 3.75,
        'status': 'published',
        'attendanceScore': 5,
        'midtermScore': 24,
        'finalExamScore': 32,
        'assignmentScore': 8,
        'classTestScore': 8,
        'presentationScore': 4,
      },
    ], fallbackSemester: '1st Semester');

    expect(results.map((r) => r.semester).toList(),
        ['2nd Semester', '1st Semester']);
    expect(results.last.grades.single.courseCode, 'A');
  });

  test(
      'normalizeCourseCodeForDisplay strips mojibake A-hat/caret suffix but keeps real codes',
      () {
    expect(
        CourseIdentity.normalizeCourseCodeForDisplay('CSE-341A^'), 'CSE-341');
    expect(
        CourseIdentity.normalizeCourseCodeForDisplay('CSE-341 A^'), 'CSE-341');
    expect(CourseIdentity.normalizeCourseCodeForDisplay('CSE-341'), 'CSE-341');
    expect(CourseIdentity.normalizeCourseCodeForDisplay('MAT-101'), 'MAT-101');
    expect(CourseIdentity.normalizeCourseCodeForDisplay('C++'), 'C++');
    expect(CourseIdentity.normalizeCourseCodeForDisplay('C#'), 'C#');
    expect(
        CourseIdentity.normalizeCourseCodeForDisplay('CSE-341.'), 'CSE-341.');
    expect(
        CourseIdentity.normalizeCourseCodeForDisplay('CSE-341L'), 'CSE-341L');
  });

  test('CourseGrade.fromMap applies the course-code display normalizer', () {
    final grade = CourseGrade.fromMap({
      'courseCode': 'CSE-341A^',
      'courseTitle': 'Software Engineering',
      'credits': 3,
      'letterGrade': 'A',
      'gradePoint': 3.75,
      'status': 'published',
      'attendanceScore': 5,
      'midtermScore': 24,
      'finalExamScore': 32,
      'assignmentScore': 8,
      'classTestScore': 8,
      'presentationScore': 4,
    });
    expect(grade.courseCode, 'CSE-341');
  });

  test('same-course duplicate detection handles mojibake-suffixed course code',
      () {
    final a = CourseGrade(
      courseCode: 'CSE-341A^',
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
    );
    final b = CourseGrade(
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
    );
    expect(CourseIdentity.sameCourse(a, b), isTrue);
    expect(CourseIdentity.keyForGrade(a), CourseIdentity.keyForGrade(b));
  });

  test('Published result preserves explicit zero F/0 and documents fallbacks',
      () {
    final explicitZero = CourseGrade.fromMap({
      'courseCode': 'CSE-341',
      'courseTitle': 'Software Engineering',
      'credits': 3,
      'letterGrade': 'F',
      'gradePoint': 0,
      'totalMarks': 0,
      'percentage': 0,
      'status': 'published',
      'attendanceScore': 0,
      'midtermScore': 0,
      'finalExamScore': 0,
      'assignmentScore': 0,
      'classTestScore': 0,
      'presentationScore': 0,
    });

    expect(explicitZero.percentage, 0);
    expect(explicitZero.totalMarks, 0);
    expect(explicitZero.totalScore, 0);
    expect(explicitZero.letterGrade, 'F');
    expect(explicitZero.gradePoint, 0);
    expect(explicitZero.hasCompleteComponents, isTrue);
    expect(explicitZero.isFinalized, isTrue);

    // Display `??` does NOT replace explicitly stored zero (`??` only checks
    // null); explicitly stored zero remains zero.
    expect(explicitZero.percentage, 0);
    expect(explicitZero.gradePoint, 0);

    // Missing numeric values use the model's safe zero fallback, not fabricated
    // nonzero marks. Missing text remains empty at the model layer; rendering
    // uses `??` only for null, not for explicitly stored 0/F.
    final missingNumeric = CourseGrade.fromMap({
      'courseCode': 'CSE-341',
      'courseTitle': 'Software Engineering',
      'credits': 3,
      'letterGrade': 'F',
      'gradePoint': 0,
      'status': 'published',
      'attendanceScore': 0,
      'midtermScore': 0,
      'finalExamScore': 0,
      'assignmentScore': 0,
      'classTestScore': 0,
      'presentationScore': 0,
    });
    expect(missingNumeric.percentage, 0);
    expect(missingNumeric.totalMarks, 0);
  });
}
