import 'package:cloud_firestore/cloud_firestore.dart';

class OfficeHoursModel {
  const OfficeHoursModel({
    required this.teacherUid,
    required this.teacherName,
    required this.department,
    required this.days,
    required this.time,
    required this.room,
    required this.isAvailable,
    this.courseIds = const [],
  });

  final String teacherUid;
  final String teacherName;
  final String department;
  final String days;
  final String time;
  final String room;
  final bool isAvailable;
  final List<String> courseIds;

  factory OfficeHoursModel.fromMap(Map<String, dynamic> data) {
    return OfficeHoursModel(
      teacherUid: (data['teacherUid'] ?? '').toString(),
      teacherName: (data['teacherName'] ?? 'Faculty').toString(),
      department: (data['department'] ?? '').toString(),
      days: (data['days'] ?? 'Mon & Wed').toString(),
      time: (data['time'] ?? '02:00 PM - 04:00 PM').toString(),
      room: (data['room'] ?? 'Faculty Room 302').toString(),
      isAvailable: data['isAvailable'] != false,
      courseIds: (data['courseIds'] as List? ?? [])
          .map((value) => value.toString())
          .toList(),
    );
  }

  Map<String, dynamic> toMap() => {
        'teacherUid': teacherUid,
        'teacherName': teacherName,
        'department': department,
        'days': days,
        'time': time,
        'room': room,
        'isAvailable': isAvailable,
        'courseIds': courseIds,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}
