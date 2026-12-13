import 'package:cloud_firestore/cloud_firestore.dart';

class CommunityPost {
  final String id;
  final String authorId;
  final String authorName;
  final String authorRole;
  final String authorDepartment;
  final String authorPhotoUrl;
  final String content;
  final String postType; // general | announcement
  final String timestamp;
  final DateTime createdAt;
  final List<String> tags;
  final List<String> likedBy;
  final int commentsCount;
  final String courseCode;
  final bool isPinned;

  const CommunityPost({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorRole,
    required this.authorDepartment,
    this.authorPhotoUrl = '',
    required this.content,
    required this.postType,
    required this.timestamp,
    required this.createdAt,
    required this.tags,
    this.likedBy = const [],
    this.commentsCount = 0,
    this.courseCode = '',
    this.isPinned = false,
  });

  bool get isAnnouncement => postType == 'announcement';

  int get likes => likedBy.length;

  bool isLikedBy(String uid) => likedBy.contains(uid);

  factory CommunityPost.fromMap(
    Map<String, dynamic> map,
    String id,
  ) {
    final rawDate = map['createdAt'];

    DateTime date;
    if (rawDate is Timestamp) {
      date = rawDate.toDate();
    } else if (rawDate is DateTime) {
      date = rawDate;
    } else {
      date = DateTime.now();
    }

    return CommunityPost(
      id: id,
      authorId: map['authorId'] ?? '',
      authorName: map['authorName'] ?? '',
      authorRole: map['authorRole'] ?? 'Student',
      authorDepartment: map['department'] ?? '',
      authorPhotoUrl: map['authorPhotoUrl']?.toString() ?? '',
      content: map['content'] ?? '',
      postType: map['postType'] ?? 'general',
      timestamp: _timeAgo(date),
      createdAt: date,
      tags: List<String>.from(map['tags'] ?? const []),
      likedBy: List<String>.from(map['likedBy'] ?? const []),
      commentsCount: (map['commentsCount'] as num?)?.toInt() ?? 0,
      courseCode: map['courseCode'] ?? '',
      isPinned: map['isPinned'] ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'authorId': authorId,
      'authorName': authorName,
      'authorRole': authorRole,
      'department': authorDepartment,
      'authorPhotoUrl': authorPhotoUrl,
      'content': content,
      'postType': postType,
      'createdAt': Timestamp.fromDate(createdAt),
      'tags': tags,
      'likedBy': likedBy,
      'commentsCount': commentsCount,
      'courseCode': courseCode,
      'isPinned': isPinned,
    };
  }

  static String _timeAgo(DateTime date) {
    final difference = DateTime.now().difference(date);

    if (difference.inMinutes < 1) return 'Just now';
    if (difference.inHours < 1) return '${difference.inMinutes}m ago';
    if (difference.inDays < 1) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';

    return '${date.day}/${date.month}/${date.year}';
  }
}
