import 'package:cloud_firestore/cloud_firestore.dart';

class NoticeModel {
  final String id;
  final String title;
  final String department;
  final String date;
  final String category;
  final String content;
  final bool isImportant;
  final String author;

  /// UID and role of the account that created the notice. Older notices may
  /// not have these fields, so they default to empty values.
  final String creatorUid;
  final String creatorRole;
  final String audience;

  /// Timestamps used for "Published" and "Updated" labels.
  final DateTime? createdAt;
  final DateTime? updatedAt;

  NoticeModel({
    required this.id,
    required this.title,
    required this.department,
    required this.date,
    required this.category,
    required this.content,
    this.isImportant = false,
    this.author = 'Office of Registrar',
    this.creatorUid = '',
    this.creatorRole = '',
    this.audience = '',
    this.createdAt,
    this.updatedAt,
  });

  factory NoticeModel.fromMap(Map<String, dynamic> map, String id) {
    DateTime? readDate(dynamic value) {
      if (value is DateTime) return value;
      if (value is Timestamp) return value.toDate();
      if (value is String && value.trim().isNotEmpty) {
        return DateTime.tryParse(value.trim());
      }
      return null;
    }

    return NoticeModel(
      id: id,
      title: (map['title'] ?? '').toString(),
      department: (map['department'] ?? '').toString(),
      date: (map['date'] ?? '').toString(),
      category: (map['category'] ?? 'Academic').toString(),
      content: (map['content'] ?? '').toString(),
      isImportant: map['isImportant'] == true,
      author: (map['author'] ?? 'Office of Registrar').toString(),
      creatorUid: (map['creatorUid'] ?? map['authorId'] ?? '').toString(),
      creatorRole: (map['creatorRole'] ?? '').toString(),
      audience: (map['audience'] ??
              _legacyAudience((map['creatorRole'] ?? '').toString()))
          .toString(),
      createdAt: readDate(map['createdAt']),
      updatedAt: readDate(map['updatedAt']),
    );
  }

  static String _legacyAudience(String role) {
    switch (role.trim().toLowerCase()) {
      case 'cr':
      case 'class representative (cr)':
        return 'students_cr';
      case 'teacher':
        return 'students_cr_teachers';
      case 'program coordinator':
      case 'department admin':
      case 'super admin':
        return 'everyone';
      default:
        return 'everyone';
    }
  }

  bool isOwnedBy(String uid) => creatorUid.isNotEmpty && creatorUid == uid;

  NoticeModel copyWith({
    String? title,
    String? department,
    String? date,
    String? category,
    String? content,
    bool? isImportant,
    String? author,
    String? creatorUid,
    String? creatorRole,
    String? audience,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return NoticeModel(
      id: id,
      title: title ?? this.title,
      department: department ?? this.department,
      date: date ?? this.date,
      category: category ?? this.category,
      content: content ?? this.content,
      isImportant: isImportant ?? this.isImportant,
      author: author ?? this.author,
      creatorUid: creatorUid ?? this.creatorUid,
      creatorRole: creatorRole ?? this.creatorRole,
      audience: audience ?? this.audience,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'department': department,
      'date': date,
      'category': category,
      'content': content,
      'isImportant': isImportant,
      'author': author,
      'creatorUid': creatorUid,
      'creatorRole': creatorRole,
      'audience': audience.isEmpty ? _legacyAudience(creatorRole) : audience
    };
  }
}

class AssignmentModel {
  final String id;
  final String courseCode;
  final String courseTitle;
  final String title;
  final String dueDate;
  final int totalMarks;
  final bool isSubmitted;
  final String? submittedDate;
  final int? marksObtained;
  final String? feedback;

  AssignmentModel({
    required this.id,
    required this.courseCode,
    required this.courseTitle,
    required this.title,
    required this.dueDate,
    required this.totalMarks,
    this.isSubmitted = false,
    this.submittedDate,
    this.marksObtained,
    this.feedback,
  });

  factory AssignmentModel.fromMap(Map<String, dynamic> map, String id) {
    return AssignmentModel(
      id: id,
      courseCode: map['courseCode'] ?? '',
      courseTitle: map['courseTitle'] ?? '',
      title: map['title'] ?? '',
      dueDate: map['dueDate'] ?? '',
      totalMarks: map['totalMarks'] ?? 20,
      isSubmitted: map['isSubmitted'] ?? false,
      submittedDate: map['submittedDate'],
      marksObtained: map['marksObtained'],
      feedback: map['feedback'],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'courseCode': courseCode,
      'courseTitle': courseTitle,
      'title': title,
      'dueDate': dueDate,
      'totalMarks': totalMarks,
      'isSubmitted': isSubmitted,
      'submittedDate': submittedDate,
      'marksObtained': marksObtained,
      'feedback': feedback,
    };
  }
}

class AttendanceRecordModel {
  final String courseCode;
  final String courseTitle;
  final int totalClasses;
  final int attendedClasses;
  final String teacherName;

  AttendanceRecordModel({
    required this.courseCode,
    required this.courseTitle,
    required this.totalClasses,
    required this.attendedClasses,
    required this.teacherName,
  });

  int get percentage =>
      totalClasses > 0 ? ((attendedClasses * 100) / totalClasses).round() : 0;
}

class PostModel {
  final String id;
  final String authorName;
  final String authorRole;
  final String timeAgo;
  final String content;
  final String category;
  final bool isLostAndFound;
  final String? itemStatus;
  final int likes;
  final int commentsCount;
  final bool isLikedByMe;

  PostModel({
    required this.id,
    required this.authorName,
    required this.authorRole,
    required this.timeAgo,
    required this.content,
    required this.category,
    this.isLostAndFound = false,
    this.itemStatus,
    this.likes = 0,
    this.commentsCount = 0,
    this.isLikedByMe = false,
  });
}
