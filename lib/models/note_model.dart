enum NoteFileType {
  pdf,
  doc,
  docx,
  ppt,
  pptx,
  image,
  video,
}

extension NoteFileTypeExtension on NoteFileType {
  String get label {
    switch (this) {
      case NoteFileType.pdf:
        return 'PDF Document';
      case NoteFileType.doc:
        return 'Word Document';
      case NoteFileType.docx:
        return 'Word Document';
      case NoteFileType.ppt:
        return 'PowerPoint';
      case NoteFileType.pptx:
        return 'PowerPoint';
      case NoteFileType.image:
        return 'Image';
      case NoteFileType.video:
        return 'Video';
    }
  }

  static NoteFileType fromString(String? value) {
    final val = (value ?? '').toLowerCase().trim();

    if (val.contains('pdf')) return NoteFileType.pdf;
    if (val == 'doc' || val.endsWith('.doc')) {
      return NoteFileType.doc;
    }
    if (val.contains('docx')) return NoteFileType.docx;
    if (val == 'ppt' || val.endsWith('.ppt')) {
      return NoteFileType.ppt;
    }
    if (val.contains('pptx')) return NoteFileType.pptx;

    if ([
      'image',
      'png',
      'jpg',
      'jpeg',
      'webp',
    ].any((ext) => val.contains(ext))) {
      return NoteFileType.image;
    }

    if (val.contains('video') || val.contains('mp4')) {
      return NoteFileType.video;
    }

    return NoteFileType.pdf;
  }
}

class NoteComment {
  final String id;
  final String authorId;
  final String authorName;
  final String authorRole;
  final String text;
  final String timestamp;

  const NoteComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorRole,
    required this.text,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'authorId': authorId,
      'authorName': authorName,
      'authorRole': authorRole,
      'text': text,
      'timestamp': timestamp,
    };
  }

  factory NoteComment.fromMap(Map<String, dynamic> map) {
    return NoteComment(
      id: map['id']?.toString() ?? '',
      authorId: map['authorId']?.toString() ?? '',
      authorName: map['authorName']?.toString() ?? '',
      authorRole: map['authorRole']?.toString() ?? '',
      text: map['text']?.toString() ?? '',
      timestamp: map['timestamp']?.toString() ?? '',
    );
  }
}

class StudyNote {
  final String id;
  final String title;
  final String courseCode;
  final String courseTitle;
  final String department;
  final String semester;
  final String courseId;
  final String teacherUid;
  final NoteFileType fileType;
  final String fileName;
  final String fileSize;
  final String fileUrl;
  final String storagePath;
  final String uploadedBy;
  final String uploaderRole;
  final String uploaderId;
  final String uploadDate;
  final String description;
  final int downloadCount;
  final List<NoteComment> comments;

  const StudyNote({
    required this.id,
    required this.title,
    required this.courseCode,
    required this.courseTitle,
    required this.department,
    required this.fileType,
    required this.fileName,
    required this.fileSize,
    required this.uploadedBy,
    required this.uploaderRole,
    required this.uploaderId,
    required this.uploadDate,
    required this.description,
    this.semester = '',
    this.courseId = '',
    this.teacherUid = '',
    this.fileUrl = '',
    this.storagePath = '',
    this.downloadCount = 0,
    this.comments = const [],
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'courseCode': courseCode,
      'courseTitle': courseTitle,
      'department': department,
      'semester': semester,
      'courseId': courseId,
      'teacherUid': teacherUid,
      'fileType': fileType.name,
      'fileName': fileName,
      'fileSize': fileSize,
      'fileUrl': fileUrl,
      'storagePath': storagePath,
      'uploadedBy': uploadedBy,
      'uploaderRole': uploaderRole,
      'uploaderId': uploaderId,
      'uploadDate': uploadDate,
      'description': description,
      'downloadCount': downloadCount,
      'comments': comments.map((comment) => comment.toMap()).toList(),
    };
  }

  factory StudyNote.fromMap(Map<String, dynamic> map) {
    final rawComments = map['comments'] as List<dynamic>? ?? [];

    return StudyNote(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      courseCode: map['courseCode']?.toString() ?? '',
      courseTitle: map['courseTitle']?.toString() ?? '',
      department: map['department']?.toString() ?? '',
      semester: map['semester']?.toString() ?? '',
      courseId: map['courseId']?.toString() ?? '',
      teacherUid: map['teacherUid']?.toString() ?? '',
      fileType: NoteFileTypeExtension.fromString(
        map['fileType']?.toString(),
      ),
      fileName: map['fileName']?.toString() ?? '',
      fileSize: map['fileSize']?.toString() ?? '',
      fileUrl: map['fileUrl']?.toString() ?? '',
      storagePath: map['storagePath']?.toString() ?? '',
      uploadedBy: map['uploadedBy']?.toString() ?? '',
      uploaderRole: map['uploaderRole']?.toString() ?? '',
      uploaderId: map['uploaderId']?.toString() ?? '',
      uploadDate: map['uploadDate']?.toString() ?? '',
      description: map['description']?.toString() ?? '',
      downloadCount: (map['downloadCount'] as num?)?.toInt() ?? 0,
      comments: rawComments
          .whereType<Map>()
          .map(
            (comment) => NoteComment.fromMap(
              Map<String, dynamic>.from(comment),
            ),
          )
          .toList(),
    );
  }
}

/// Existing lightweight model used by CampusProvider.
/// Keep this model for compatibility with the existing demo data.
class NoteModel {
  final String id;
  final String title;
  final String courseCode;
  final String uploaderName;
  final String uploaderRole;
  final String uploadDate;
  final String fileType;
  final String fileSize;
  final String department;
  final String semester;
  final int downloadCount;
  final int commentCount;

  const NoteModel({
    required this.id,
    required this.title,
    required this.courseCode,
    required this.uploaderName,
    required this.uploaderRole,
    required this.uploadDate,
    required this.fileType,
    required this.fileSize,
    required this.department,
    required this.semester,
    this.downloadCount = 0,
    this.commentCount = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'courseCode': courseCode,
      'uploaderName': uploaderName,
      'uploaderRole': uploaderRole,
      'uploadDate': uploadDate,
      'fileType': fileType,
      'fileSize': fileSize,
      'department': department,
      'semester': semester,
      'downloadCount': downloadCount,
      'commentCount': commentCount,
    };
  }
}
