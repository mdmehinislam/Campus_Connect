import 'package:campus_connect/core/services/firestore_service.dart';
import 'package:campus_connect/models/attendance_model.dart';
import 'package:campus_connect/providers/campus_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('chunkCourseIds', () {
    test('keeps every course ID when the list exceeds the whereIn limit', () {
      for (final count in [0, 1, 29, 30, 31, 60, 61, 95]) {
        final ids = List.generate(count, (index) => 'course-$index');
        final chunks = chunkCourseIds(ids);

        expect(
          chunks.expand((chunk) => chunk).toSet(),
          ids.toSet(),
          reason: 'count=$count',
        );
        expect(
          chunks.every((chunk) => chunk.length <= 30),
          isTrue,
          reason: 'count=$count',
        );

        final flattened = chunks.expand((chunk) => chunk).toList();
        expect(flattened.toSet().length, count, reason: 'count=$count');
      }

      expect(chunkCourseIds(List.generate(30, (i) => 'c$i')), hasLength(1));
      expect(chunkCourseIds(List.generate(31, (i) => 'c$i')), hasLength(2));
      expect(
        chunkCourseIds(List.generate(61, (i) => 'c$i'))
            .map((chunk) => chunk.length),
        [30, 30, 1],
      );
    });

    test('removes empty and duplicate IDs and handles zero courses safely', () {
      expect(chunkCourseIds(const []), isEmpty);
      expect(
        chunkCourseIds(['c1', '', '  ', 'c1', 'c2']),
        [
          ['c1', 'c2']
        ],
      );
    });
  });

  group('buildAttendanceCommitWrites', () {
    test(
        'writes the selected courseId and preserves the attendance document shape',
        () {
      final entries = [
        StudentAttendanceEntry(
          studentUid: 'uid-1',
          studentId: '001',
          studentName: 'Student One',
          rollNumber: '001',
          status: 'Present',
        ),
        StudentAttendanceEntry(
          studentUid: 'uid-2',
          studentId: '002',
          studentName: 'Student Two',
          rollNumber: '002',
          status: 'Late',
        ),
      ];

      final writes = buildAttendanceCommitWrites(
        entries: entries,
        documentIds: const ['CSE_327_2026-12-13_001', 'CSE_327_2026-12-13_002'],
        documentsRoot: 'projects/test-project/databases/(default)/documents',
        courseId: 'selected-course-327',
        courseCode: 'CSE 327',
        department: 'CSE',
        semester: '6th Semester',
        date: '2026-12-13',
        recordedBy: 'teacher-uid',
        teacherName: 'Teacher Name',
      );

      expect(writes, hasLength(2));

      for (var index = 0; index < writes.length; index++) {
        final write = writes[index];
        final update = write['update'] as Map<String, dynamic>;
        final fields = update['fields'] as Map<String, dynamic>;
        final entry = entries[index];

        expect(update['name'],
            contains('attendance/CSE_327_2026-12-13_00${index + 1}'));
        expect(fields['courseId'], {'stringValue': 'selected-course-327'});
        expect(fields['courseCode'], {'stringValue': 'CSE 327'});
        expect(fields['department'], {'stringValue': 'CSE'});
        expect(fields['semester'], {'stringValue': '6th Semester'});
        expect(fields['date'], {'stringValue': '2026-12-13'});
        expect(fields['studentUid'], {'stringValue': entry.studentUid});
        expect(fields['studentId'], {'stringValue': entry.studentId});
        expect(fields['attendanceStatus'], {'stringValue': entry.status});
        expect(fields['isPresent'], {'booleanValue': entry.isPresent});
        expect(fields['isCancelled'], {'booleanValue': entry.isCancelled});
        expect(fields['recordedBy'], {'stringValue': 'teacher-uid'});
        expect(fields['teacherName'], {'stringValue': 'Teacher Name'});
        expect(fields.containsKey('timestamp'), isFalse);

        expect(write['currentDocument'], {'exists': false});
        expect(write['updateTransforms'], [
          {
            'fieldPath': 'timestamp',
            'setToServerValue': 'REQUEST_TIME',
          }
        ]);
      }
    });

    test('rejects mismatched entries and document IDs', () {
      expect(
        () => buildAttendanceCommitWrites(
          entries: [
            StudentAttendanceEntry(
              studentUid: 'uid-1',
              studentId: '001',
              studentName: 'Student One',
              rollNumber: '001',
            ),
          ],
          documentIds: const [],
          documentsRoot: 'projects/test/databases/(default)/documents',
          courseId: 'course-1',
          courseCode: 'CSE 327',
          department: 'CSE',
          semester: '6th Semester',
          date: '2026-12-13',
          recordedBy: 'teacher-uid',
          teacherName: 'Teacher Name',
        ),
        throwsArgumentError,
      );
    });
  });
}
