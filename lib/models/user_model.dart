enum UserRole {
  student,
  cr,
  teacher,
  programCoordinator,
  superAdmin,
}

extension UserRoleExtension on UserRole {
  String get nameString {
    switch (this) {
      case UserRole.student:
        return 'Student';
      case UserRole.cr:
        return 'Class Representative (CR)';
      case UserRole.teacher:
        return 'Teacher';
      case UserRole.programCoordinator:
        return 'Program Coordinator';
      case UserRole.superAdmin:
        return 'Super Admin';
    }
  }

  static UserRole fromString(String? role) {
    switch (role) {
      case 'Class Representative (CR)':
      case 'CR':
        return UserRole.cr;
      case 'Teacher':
        return UserRole.teacher;
      case 'Program Coordinator':
      case 'Department Admin': // Legacy Firestore value; migrated by Super Admin.
        return UserRole.programCoordinator;
      case 'Super Admin':
        return UserRole.superAdmin;
      case 'Student':
      default:
        return UserRole.student;
    }
  }
}

class UserModel {
  final String uid;
  final String studentId;
  final String name;
  final String email;
  final UserRole role;
  final String department;
  final String semester;
  final String institution;
  final int coursesCount;
  final int notesCount;
  final int eventsCount;
  final double cgpa;
  final String? photoUrl;

  UserModel({
    required this.uid,
    required this.studentId,
    required this.name,
    required this.email,
    required this.role,
    required this.department,
    required this.semester,
    this.institution = 'BUBT',
    this.coursesCount = 12,
    this.notesCount = 8,
    this.eventsCount = 5,
    this.cgpa = 3.82,
    this.photoUrl,
  });

  factory UserModel.fromMap(Map<String, dynamic> map, String id) {
    final role = UserRoleExtension.fromString(map['role']);

    return UserModel(
      uid: id,
      studentId: map['studentId'] ?? '',
      name: map['name'] ?? '',
      email: map['email'] ?? '',
      role: role,
      department: role == UserRole.superAdmin
          ? 'All Departments'
          : (map['department'] ?? 'BSc in CSE'),
      semester: role == UserRole.superAdmin
          ? 'All Semesters'
          : (map['semester'] ?? '4th Semester'),
      institution: map['institution'] ?? 'BUBT',
      coursesCount: map['coursesCount'] ?? 12,
      notesCount: map['notesCount'] ?? 8,
      eventsCount: map['eventsCount'] ?? 5,
      cgpa: (map['cgpa'] is num) ? (map['cgpa'] as num).toDouble() : 3.82,
      photoUrl: map['photoUrl'],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'studentId': studentId,
      'name': name,
      'email': email,
      'role': role.nameString,
      'department': department,
      'semester': semester,
      'institution': institution,
      'coursesCount': coursesCount,
      'notesCount': notesCount,
      'eventsCount': eventsCount,
      'cgpa': cgpa,
      'photoUrl': photoUrl,
    };
  }
}
