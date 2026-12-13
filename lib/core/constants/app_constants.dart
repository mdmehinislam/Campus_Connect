class AppConstants {
  static const String appName = 'Campus Connect';
  static const String appTagline = 'Your Complete University Companion';

  static const String defaultInstitution = 'BUBT';

  // Required Firestore Collections according to proposal
  static const String colUsers = 'users';
  static const String colDepartments = 'departments';
  static const String colCourses = 'courses';
  static const String colCourseEnrollments = 'courseEnrollments';
  static const String colClasses = 'classes';
  static const String colAttendance = 'attendance';
  static const String colAssignments = 'assignments';
  static const String colSubmissions = 'submissions';
  static const String colResults = 'results';
  static const String colGradeComponents = 'gradeComponents';
  static const String colPublishedComponentMarks = 'publishedComponentMarks';
  static const String colNotifications = 'notifications';
  static const String colRoutines = 'routines';
  static const String colNotes = 'notes';
  static const String colCommunity = 'community';

  // University Departments
  static const List<String> departments = [
    'BSc in CSE',
    'BSc in EEE',
    'BBA',
    'BSc in Civil',
    'BSc in Textile',
    'LLB',
    'BA in English',
  ];

  // Semesters
  static const List<String> semesters = [
    '1st Semester',
    '2nd Semester',
    '3rd Semester',
    '4th Semester',
    '5th Semester',
    '6th Semester',
    '7th Semester',
    '8th Semester',
  ];

  // Storage Keys
  static const String userKey = 'campus_current_user_profile';
  static const String roleKey = 'campus_user_role';

  // Academic Lock Policy
  static const String academicLockTitle = 'Academic Profile Locked';
  static const String academicLockMessage =
      'According to university academic policy, students and CRs cannot change their enrolled department or semester once registered. Only the Super Admin / Registrar Office can reassign students across departments.';
}
