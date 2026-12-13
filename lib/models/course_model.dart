import '../core/utils/course_code.dart';

class CourseModel {
  final String id;
  final String code;
  final String title;
  final int credits;
  final String department;
  final String teacher;
  final String teacherUid;
  final String semester;
  final bool isCompleted;
  final String colorCategory;
  final int attendanceRate;
  final String letterGrade;
  final String syllabusSummary;

  CourseModel({
    required this.id,
    required String code,
    required this.title,
    required this.credits,
    required this.department,
    required this.teacher,
    this.teacherUid = '',
    required this.semester,
    this.isCompleted = false,
    required this.colorCategory,
    this.attendanceRate = 0,
    this.letterGrade = 'Pending',
    this.syllabusSummary =
        'Fundamental principles, laboratory sessions, programming assignments, and final assessments.',
  }) : code = normalizeCourseCode(code);

  static String _normalizeCode(String raw) => normalizeCourseCode(raw);

  factory CourseModel.fromMap(Map<String, dynamic> map, String id) {
    return CourseModel(
      id: id,
      code: _normalizeCode((map['code'] ?? '').toString()),
      title: (map['title'] ?? '').toString(),
      credits: map['credits'] ?? 3,
      department: (map['department'] ?? 'BSc in CSE').toString(),
      teacher: (map['teacher'] ?? '').toString(),
      teacherUid: (map['teacherUid'] ?? '').toString(),
      semester: (map['semester'] ?? '4th Semester').toString(),
      isCompleted: map['isCompleted'] ?? false,
      colorCategory: (map['colorCategory'] ?? 'blue').toString(),
      attendanceRate: map['attendanceRate'] ?? 0,
      letterGrade: (map['letterGrade'] ?? 'Pending').toString(),
      syllabusSummary: (map['syllabusSummary'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'code': code,
      'title': title,
      'credits': credits,
      'department': department,
      'teacher': teacher,
      'teacherUid': teacherUid,
      'semester': semester,
      'isCompleted': isCompleted,
      'colorCategory': colorCategory,
      'attendanceRate': attendanceRate,
      'letterGrade': letterGrade,
      'syllabusSummary': syllabusSummary,
    };
  }
}
