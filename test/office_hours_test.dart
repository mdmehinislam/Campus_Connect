import 'package:flutter_test/flutter_test.dart';
import 'package:campus_connect/models/office_hours_model.dart';

void main() {
  group('OfficeHoursModel', () {
    test('reads a persisted schedule and busy status', () {
      final model = OfficeHoursModel.fromMap({
        'teacherUid': 'teacher-1',
        'teacherName': 'Faculty Member',
        'department': 'BSc in CSE',
        'days': 'Sun & Tue',
        'time': '10:00 AM - 12:00 PM',
        'room': 'Room 302',
        'isAvailable': false,
        'courseIds': ['course-1', 'course-2'],
      });

      expect(model.teacherUid, 'teacher-1');
      expect(model.days, 'Sun & Tue');
      expect(model.isAvailable, isFalse);
      expect(model.courseIds, ['course-1', 'course-2']);
    });

    test('uses safe defaults for missing optional schedule fields', () {
      final model = OfficeHoursModel.fromMap({
        'teacherUid': 'teacher-2',
        'department': 'BSc in CSE',
      });

      expect(model.days, 'Mon & Wed');
      expect(model.time, '02:00 PM - 04:00 PM');
      expect(model.room, 'Faculty Room 302');
      expect(model.isAvailable, isTrue);
      expect(model.courseIds, isEmpty);
    });
  });
}
