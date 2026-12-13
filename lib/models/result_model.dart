import '../core/utils/course_code.dart';

class CourseIdentity {
  static String normalizeCourseCodeForDisplay(String raw) =>
      normalizeCourseCode(raw);

  static String normalizeKey(String raw) {
    return normalizeCourseCodeForDisplay(raw).toUpperCase();
  }

  static String keyForGrade(CourseGrade grade) {
    final code = normalizeKey(grade.courseCode);
    if (code.isNotEmpty) return 'code:$code';
    final title =
        grade.courseTitle.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return 'title:$title';
  }

  static bool sameCourse(CourseGrade a, CourseGrade b) =>
      keyForGrade(a) == keyForGrade(b);
}

/// Fixed 100-mark assessment weights used across the app and Grade Worker.
///
/// Attendance 5 + Midterm 30 + Final 40 + Combined Assignments 10 + CT 10 + Presentation 5 = 100.
class GradeWeights {
  static const double finalExam = 40;
  static const double midterm = 30;
  static const double attendance = 5;
  static const double assignment = 10;
  static const double classTest = 10;
  static const double presentation = 5;

  static const double total = 100;

  static const List<String> orderedKeys = [
    'final',
    'midterm',
    'attendance',
    'assignment',
    'ct',
    'presentation',
  ];
}

// Backward-compatible alias used by older code/tests.
typedef AssessmentStructure = GradeWeights;

class CourseGrade {
  final String courseCode;
  final String courseTitle;
  final int credits;
  final String letterGrade;
  final double gradePoint;
  final double? attendanceScore;
  final double? midtermScore;
  final double? finalExamScore;
  final double? assignmentScore;
  final double? classTestScore;
  final double? presentationScore;
  final double totalMarks;
  final double percentage;
  final List<Map<String, dynamic>> assessments;

  /// Workflow status of the underlying result: draft/submitted/under_review/
  /// approved/published.
  final String status;

  CourseGrade({
    required String courseCode,
    required this.courseTitle,
    required this.credits,
    required this.letterGrade,
    required this.gradePoint,
    this.attendanceScore,
    this.midtermScore,
    this.finalExamScore,
    this.assignmentScore,
    this.classTestScore,
    this.presentationScore,
    this.totalMarks = 0,
    this.percentage = 0,
    this.assessments = const [],
    this.status = 'pending',
  }) : courseCode = normalizeCourseCode(courseCode);

  bool get hasCompleteComponents =>
      attendanceScore != null &&
      midtermScore != null &&
      finalExamScore != null &&
      assignmentScore != null &&
      classTestScore != null &&
      presentationScore != null;

  double get computedTotal =>
      (attendanceScore ?? 0) +
      (midtermScore ?? 0) +
      (finalExamScore ?? 0) +
      (assignmentScore ?? 0) +
      (classTestScore ?? 0) +
      (presentationScore ?? 0);

  double get totalScore =>
      hasCompleteComponents ? (totalMarks > 0 ? totalMarks : computedTotal) : 0;

  bool get isPublished => status == 'published';

  /// "Finalized" for the student means officially published/complete.
  bool get isFinalized => isPublished && hasCompleteComponents;

  bool get isPending => !isFinalized;

  static double? _numOrNull(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    final s = value.toString().trim();
    if (s.isEmpty) return null;
    return double.tryParse(s);
  }

  static double _num(dynamic value) => _numOrNull(value) ?? 0;

  factory CourseGrade.fromMap(Map<String, dynamic> map) {
    final rawStatus = (map['status'] ?? '').toString().toLowerCase();
    final assessments = (map['assessments'] as List? ?? [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();

    double? fromAssessment(String type, {String? title}) {
      for (final a in assessments) {
        final t = (a['type'] ?? '').toString().toLowerCase();
        final name = (a['title'] ?? '')
            .toString()
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]'), '');
        final status = (a['markStatus'] ?? '').toString().toLowerCase();
        final matches = t == type && (title == null || name == title);
        if (!matches) continue;
        if (status == 'incomplete') return null;
        // Missing numeric mark means not entered/synced yet.
        return _numOrNull(a['marks']);
      }
      return null;
    }

    bool hasComponentEvidence(String type, {String? title}) {
      for (final a in assessments) {
        final t = (a['type'] ?? '').toString().toLowerCase();
        final name = (a['title'] ?? '')
            .toString()
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]'), '');
        if (t == type && (title == null || name == title)) return true;
      }
      return false;
    }

    // Prefer explicit component fields; fall back to assessments.
    // For legacy docs with no assessments and no explicit component fields,
    // keep components null (unknown) rather than fabricating zeros.
    double? pick(String key, {String? altKey, String? type, String? title}) {
      final v = _numOrNull(map[key] ?? (altKey == null ? null : map[altKey]));
      if (v != null) return v;
      if (type != null && hasComponentEvidence(type, title: title)) {
        return fromAssessment(type, title: title);
      }
      return null;
    }

    final attendanceScore = pick('attendanceScore', type: 'attendance');
    final midtermScore = pick('midtermScore', type: 'midterm');
    final finalExamScore = pick('finalExamScore', type: 'final');
    final assignmentScore = pick('assignmentScore', type: 'assignment');
    final classTestScore =
        pick('classTestScore', altKey: 'ctScore', type: 'quiz', title: 'ct');
    final presentationScore = pick('presentationScore',
        altKey: 'presentationScore',
        type: 'presentation',
        title: 'presentation');

    final complete = attendanceScore != null &&
        midtermScore != null &&
        finalExamScore != null &&
        assignmentScore != null &&
        classTestScore != null &&
        presentationScore != null;

    // Never present an incomplete result as published/finalized.
    final normalizedStatus = () {
      if (rawStatus == 'published') return complete ? 'published' : 'draft';
      if (rawStatus == 'approved' || rawStatus == 'finalized') {
        return complete ? 'published' : 'draft';
      }
      if (rawStatus == 'submitted' || rawStatus == 'under_review') {
        return rawStatus;
      }
      if (rawStatus == 'draft') return 'draft';
      // Legacy docs with no status: only treat as published when complete.
      if (rawStatus.isEmpty) return complete ? 'published' : 'draft';
      return rawStatus;
    }();

    return CourseGrade(
      courseCode: CourseIdentity.normalizeCourseCodeForDisplay(
        (map['courseCode'] ?? '').toString(),
      ),
      courseTitle: (map['courseTitle'] ?? '').toString(),
      credits: (map['credits'] as num?)?.toInt() ?? 0,
      letterGrade: (map['letterGrade'] ?? '').toString(),
      gradePoint: _num(map['gradePoint']),
      attendanceScore: attendanceScore,
      midtermScore: midtermScore,
      finalExamScore: finalExamScore,
      assignmentScore: assignmentScore,
      classTestScore: classTestScore,
      presentationScore: presentationScore,
      totalMarks: _num(map['totalMarks'] ?? map['percentage']),
      percentage: _num(map['percentage']),
      assessments: assessments,
      status: normalizedStatus,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'courseCode': courseCode,
      'courseTitle': courseTitle,
      'credits': credits,
      'letterGrade': letterGrade,
      'gradePoint': gradePoint,
      'attendanceScore': attendanceScore,
      'midtermScore': midtermScore,
      'finalExamScore': finalExamScore,
      'assignmentScore': assignmentScore,
      'classTestScore': classTestScore,
      'presentationScore': presentationScore,
      'totalMarks': totalMarks,
      'percentage': percentage,
      'assessments': assessments,
      'status': status,
    };
  }
}

class SemesterResult {
  final String semester;
  final List<CourseGrade> grades;

  SemesterResult({
    required this.semester,
    required this.grades,
  });

  /// SGPA is calculated only from finalized unique courses, weighted by
  /// credits. Pending results never inflate the GPA.
  double get gpa {
    final seen = <String>{};
    var weighted = 0.0;
    var credits = 0;

    for (final grade in grades) {
      if (!grade.isFinalized || grade.credits <= 0) continue;
      final key = grade.courseCode.trim().toUpperCase();
      if (key.isNotEmpty && !seen.add(key)) continue;
      weighted += grade.gradePoint * grade.credits;
      credits += grade.credits;
    }

    return credits == 0 ? 0 : weighted / credits;
  }

  int get creditsCompleted {
    final seen = <String>{};
    var credits = 0;
    for (final grade in grades) {
      if (!grade.isFinalized || grade.credits <= 0) continue;
      final key = grade.courseCode.trim().toUpperCase();
      if (key.isNotEmpty && !seen.add(key)) continue;
      credits += grade.credits;
    }
    return credits;
  }

  int get pendingCount => grades.where((grade) => grade.isPending).length;

  factory SemesterResult.fromMap(Map<String, dynamic> map) {
    final rawGrades = map['grades'] as List? ?? [];
    final list = rawGrades
        .whereType<Map>()
        .map((e) => CourseGrade.fromMap(Map<String, dynamic>.from(e)))
        .toList();

    return SemesterResult(
      semester: (map['semester'] ?? '').toString(),
      grades: list,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'semester': semester,
      'gpa': gpa,
      'creditsCompleted': creditsCompleted,
      'grades': grades.map((e) => e.toMap()).toList(),
    };
  }
}
