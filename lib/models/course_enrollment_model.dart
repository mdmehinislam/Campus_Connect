import 'package:cloud_firestore/cloud_firestore.dart';

class CourseEnrollmentModel {
  final String id;
  final String courseId;
  final String courseCode;
  final String courseTitle;
  final String studentUid;
  final String studentId;
  final String studentName;
  final String department;
  final String semester;
  final String status;
  final String reviewedBy;
  final DateTime? requestedAt;
  final DateTime? reviewedAt;

  CourseEnrollmentModel({
    required this.id,
    required this.courseId,
    required this.courseCode,
    required this.courseTitle,
    required this.studentUid,
    required this.studentId,
    required this.studentName,
    required this.department,
    required this.semester,
    this.status = 'pending',
    this.reviewedBy = '',
    this.requestedAt,
    this.reviewedAt,
  });

  factory CourseEnrollmentModel.fromMap(
    Map<String, dynamic> map,
    String id,
  ) {
    DateTime? parseDate(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    return CourseEnrollmentModel(
      id: id,
      courseId: (map['courseId'] ?? '').toString(),
      courseCode: (map['courseCode'] ?? '').toString(),
      courseTitle: (map['courseTitle'] ?? '').toString(),
      studentUid: (map['studentUid'] ?? '').toString(),
      studentId: (map['studentId'] ?? '').toString(),
      studentName: (map['studentName'] ?? '').toString(),
      department: (map['department'] ?? '').toString(),
      semester: (map['semester'] ?? '').toString(),
      status: (map['status'] ?? 'pending').toString(),
      reviewedBy: (map['reviewedBy'] ?? '').toString(),
      requestedAt: parseDate(map['requestedAt']),
      reviewedAt: parseDate(map['reviewedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'courseId': courseId,
      'courseCode': courseCode,
      'courseTitle': courseTitle,
      'studentUid': studentUid,
      'studentId': studentId,
      'studentName': studentName,
      'department': department,
      'semester': semester,
      'status': status,
      'reviewedBy': reviewedBy,
      'requestedAt': requestedAt,
      'reviewedAt': reviewedAt,
    };
  }
}
