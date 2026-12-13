import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/auth_provider.dart';
import 'providers/campus_provider.dart';
import 'models/user_model.dart';

import 'core/theme/app_theme.dart';
import 'core/routes/app_routes.dart';

import 'screens/splash_screen.dart';
import 'screens/notes/notes_screen.dart';
import 'screens/admin/manage_users_screen.dart';
import 'features/assignments/assignments_screen.dart';

import 'features/authentication/login_screen.dart';
import 'features/dashboard/home_screen.dart';
import 'features/dashboard/student_dashboard.dart';
import 'features/dashboard/teacher_dashboard.dart';
import 'features/dashboard/admin_dashboard.dart';
import 'features/courses/courses_screen.dart';
import 'features/routine/routine_screen.dart';
import 'features/attendance/attendance_screen.dart';
import 'features/records/student_records_screen.dart';
import 'features/results/results_screen.dart';
import 'features/results/grade_management_screen.dart';
import 'features/notices/notices_screen.dart';
import 'features/community/community_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/departments/departments_screen.dart';

class CampusConnectApp extends StatelessWidget {
  const CampusConnectApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => CampusProvider()),
      ],
      child: MaterialApp(
        title: 'Campus Connect',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        initialRoute: AppRoutes.splash,
        routes: {
          AppRoutes.splash: (context) => const SplashScreen(),
          AppRoutes.login: (context) => const LoginScreen(),
          AppRoutes.home: (context) => const HomeScreen(),
          AppRoutes.studentDashboard: (context) => const StudentDashboard(),
          AppRoutes.teacherDashboard: (context) => const TeacherDashboard(),
          AppRoutes.adminDashboard: (context) => const AdminDashboard(),
          AppRoutes.departments: (context) => const DepartmentsScreen(),
          AppRoutes.courses: (context) => const CoursesScreen(),
          AppRoutes.routine: (context) => const RoutineScreen(),
          AppRoutes.attendance: (context) => const AttendanceScreen(),
          AppRoutes.studentRecords: (context) => const StudentRecordsScreen(),
          AppRoutes.results: (context) {
            final args = ModalRoute.of(context)?.settings.arguments;
            return ResultsScreen(pendingOnly: args == 'pending');
          },
          AppRoutes.gradeManagement: (context) {
            final user = context.read<AuthProvider>().currentUser;
            if (user == null) return const LoginScreen();
            if (user.role != UserRole.teacher &&
                user.role != UserRole.programCoordinator &&
                user.role != UserRole.superAdmin) {
              return const ResultsScreen();
            }
            final args = ModalRoute.of(context)?.settings.arguments;
            final initialAdminTab = args is String
                ? args
                : (args is Map ? args['tab']?.toString() : null);
            return GradeManagementScreen(initialAdminTab: initialAdminTab);
          },
          AppRoutes.notices: (context) => const NoticesScreen(),
          AppRoutes.community: (context) => const CommunityScreen(),
          AppRoutes.profile: (context) => const ProfileScreen(),
          AppRoutes.assignments: (context) {
            final user = context.read<AuthProvider>().currentUser;
            if (user == null) return const LoginScreen();
            return AssignmentsScreen(currentUser: user);
          },
          AppRoutes.manageUsers: (context) {
            final user = context.read<AuthProvider>().currentUser;

            if (user == null) {
              return const LoginScreen();
            }

            final roleFilter =
                ModalRoute.of(context)?.settings.arguments as String?;

            return ManageUsersScreen(
              currentUser: user,
              initialRoleFilter: roleFilter ?? 'All',
            );
          },
          AppRoutes.notes: (context) {
            final user = context.read<AuthProvider>().currentUser;
            if (user == null) return const LoginScreen();
            return NotesScreen(currentUser: user);
          },
        },
      ),
    );
  }
}
