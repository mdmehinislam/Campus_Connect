/// A single published component mark. This is the read-only projection that
/// students are allowed to see; draft/review marks never reach this model.
class PublishedComponentMark {
  static const List<String> orderedKeys = [
    'attendance',
    'ct',
    'midterm',
    'final',
    'assignment',
    'presentation',
  ];

  /// Canonical display titles for the universal 100-mark structure.
  static const Map<String, String> componentTitles = {
    'attendance': 'Attendance',
    'ct': 'CT',
    'midterm': 'Midterm',
    'final': 'Final',
    'assignment': 'Assignment',
    'presentation': 'Presentation',
  };

  /// Canonical maxima; these mirror the Worker's COMPONENT_DEFINITIONS.
  static const Map<String, double> componentMaxMarks = {
    'attendance': 5,
    'ct': 10,
    'midterm': 30,
    'final': 40,
    'assignment': 10,
    'presentation': 5,
  };

  final String courseId;
  final String courseCode;
  final String courseTitle;
  final String semester;
  final String componentKey;
  final String title;
  final double marks;
  final double maxMarks;
  final String markStatus;
  final double? attendancePercent;
  final int version;

  const PublishedComponentMark({
    required this.courseId,
    required this.courseCode,
    required this.courseTitle,
    required this.semester,
    required this.componentKey,
    required this.title,
    required this.marks,
    required this.maxMarks,
    required this.markStatus,
    required this.version,
    this.attendancePercent,
  });

  bool get isAbsent => markStatus == 'absent';

  factory PublishedComponentMark.fromMap(Map<String, dynamic> map) {
    return PublishedComponentMark(
      courseId: (map['courseId'] ?? '').toString(),
      courseCode: (map['courseCode'] ?? '').toString(),
      courseTitle: (map['courseTitle'] ?? '').toString(),
      semester: (map['semester'] ?? '').toString(),
      componentKey: (map['componentKey'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      marks: _toDouble(map['marks']),
      maxMarks: _toDouble(map['maxMarks']),
      markStatus: (map['markStatus'] ?? 'present').toString(),
      version: (map['version'] as num?)?.toInt() ?? 0,
      attendancePercent: map['attendancePercent'] == null
          ? null
          : _toDouble(map['attendancePercent']),
    );
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }
}
