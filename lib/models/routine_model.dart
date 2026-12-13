class RoutineModel {
  final String id;
  final String dayOfWeek;
  final int dayNumber;
  final String startTime;
  final String endTime;
  final String timeLabel;
  final String courseCode;
  final String courseName;
  final String room;
  final String building;
  final String teacher;
  final String colorCategory;
  final String courseId;
  final String teacherUid;

  RoutineModel({
    required this.id,
    required this.dayOfWeek,
    required this.dayNumber,
    required this.startTime,
    required this.endTime,
    required this.timeLabel,
    required this.courseCode,
    required this.courseName,
    required this.room,
    required this.building,
    required this.teacher,
    required this.colorCategory,
    this.courseId = '',
    this.teacherUid = '',
  });

  factory RoutineModel.fromMap(Map<String, dynamic> map, String id) {
    return RoutineModel(
      id: id,
      dayOfWeek: map['dayOfWeek'] ?? 'Mon',
      dayNumber: map['dayNumber'] ?? 12,
      startTime: map['startTime'] ?? '09:00',
      endTime: map['endTime'] ?? '10:00',
      timeLabel: map['timeLabel'] ?? '09:00 - 10:00 AM',
      courseCode: map['courseCode'] ?? '',
      courseName: map['courseName'] ?? '',
      room: map['room'] ?? '',
      building: map['building'] ?? 'BUBT',
      teacher: map['teacher'] ?? '',
      colorCategory: map['colorCategory'] ?? 'green',
      courseId: map['courseId'] ?? '',
      teacherUid: map['teacherUid'] ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'dayOfWeek': dayOfWeek,
      'dayNumber': dayNumber,
      'startTime': startTime,
      'endTime': endTime,
      'timeLabel': timeLabel,
      'courseCode': courseCode,
      'courseName': courseName,
      'room': room,
      'building': building,
      'teacher': teacher,
      'colorCategory': colorCategory,
      'courseId': courseId,
      'teacherUid': teacherUid,
    };
  }
}

/// Routine model used by CampusProvider and current routine screens.
class RoutineItem {
  final String id;
  final String dayOfWeek;
  final int dayNumber;
  final String startTime;
  final String endTime;
  final String timeLabel;
  final String courseCode;
  final String courseName;
  final String room;
  final String building;
  final String teacher;
  final String colorCategory;
  final String department;
  final String semester;
  final String section;
  final String courseId;
  final String teacherUid;

  RoutineItem({
    required this.id,
    required this.dayOfWeek,
    required this.dayNumber,
    required this.startTime,
    required this.endTime,
    required this.timeLabel,
    required this.courseCode,
    required this.courseName,
    required this.room,
    required this.building,
    required this.teacher,
    required this.colorCategory,
    required this.department,
    required this.semester,
    required this.section,
    this.courseId = '',
    this.teacherUid = '',
  });

  int dayOfWeekIndex() {
    const days = {
      'mon': 1,
      'monday': 1,
      'tue': 2,
      'tues': 2,
      'tuesday': 2,
      'wed': 3,
      'wednesday': 3,
      'thu': 4,
      'thur': 4,
      'thurs': 4,
      'thursday': 4,
      'fri': 5,
      'friday': 5,
      'sat': 6,
      'saturday': 6,
      'sun': 7,
      'sunday': 7,
    };

    return days[dayOfWeek.trim().toLowerCase()] ?? 8;
  }

  int startMinutesFromMidnight() {
    final value = startTime.trim().toUpperCase();

    final match = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)?$').firstMatch(value);

    if (match == null) return 0;

    var hour = int.tryParse(match.group(1)!) ?? 0;
    final minute = int.tryParse(match.group(2)!) ?? 0;
    final period = match.group(3);

    if (period == 'AM' && hour == 12) {
      hour = 0;
    } else if (period == 'PM' && hour != 12) {
      hour += 12;
    }

    return hour * 60 + minute;
  }

  Map<String, dynamic> toMap() => {
        'dayOfWeek': dayOfWeek,
        'dayNumber': dayNumber,
        'startTime': startTime,
        'endTime': endTime,
        'timeLabel': timeLabel,
        'courseCode': courseCode,
        'courseName': courseName,
        'room': room,
        'building': building,
        'teacher': teacher,
        'colorCategory': colorCategory,
        'department': department,
        'semester': semester,
        'section': section,
        'courseId': courseId,
        'teacherUid': teacherUid,
      };
}
