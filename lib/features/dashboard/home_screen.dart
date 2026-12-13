import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'package:provider/provider.dart';
import '../../core/routes/app_routes.dart';

import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../utils/app_colors.dart';
import '../../widgets/teacher_curved_navigation_bar.dart';

import 'student_dashboard.dart';
import 'teacher_dashboard.dart';
import 'admin_dashboard.dart';
import 'super_admin_dashboard.dart';

import '../routine/routine_screen.dart';
import '../community/community_screen.dart';
import '../notices/notices_screen.dart';
import '../profile/profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  Widget _buildDashboardForRole(UserRole role) {
    switch (role) {
      case UserRole.student:
      case UserRole.cr:
        return StudentDashboard(
          onTabChange: (index) {
            if (index >= 0 && index < 5) {
              setState(() {
                _currentIndex = index;
              });
            }
          },
        );

      case UserRole.teacher:
        return const TeacherDashboard();

      case UserRole.programCoordinator:
        return const AdminDashboard();

      case UserRole.superAdmin:
        return const SuperAdminDashboard();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;

    if (user == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        Navigator.of(context).pushNamedAndRemoveUntil(
          AppRoutes.login,
          (route) => false,
        );
      });

      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    final List<Widget> pages = [
      _buildDashboardForRole(user.role),
      const RoutineScreen(),
      const CommunityScreen(),
      const NoticesScreen(),
      const ProfileScreen(),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: pages,
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: user.role == UserRole.teacher
            ? TeacherCurvedNavigationBar(
                currentIndex: _currentIndex,
                onTap: (index) {
                  setState(() {
                    _currentIndex = index;
                  });
                },
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(1.0);
                  final availableWidth = constraints.maxWidth / 5;

                  final labelSize = math.min(
                    13.0,
                    math.max(11.0, (availableWidth - 6) / (9 * scale)),
                  );

                  final destinations = [
                    (Icons.home_outlined, Icons.home, 'Home'),
                    (
                      Icons.calendar_today_outlined,
                      Icons.calendar_today,
                      'Routine',
                    ),
                    (Icons.forum_outlined, Icons.forum_rounded, 'Community'),
                    (
                      Icons.notifications_none_outlined,
                      Icons.notifications,
                      'Notices',
                    ),
                    (Icons.person_outline, Icons.person, 'Profile'),
                  ];

                  return Container(
                    height: 68,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 6,
                          offset: const Offset(0, -2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: List.generate(destinations.length, (index) {
                        final selected = _currentIndex == index;
                        final item = destinations[index];

                        return Expanded(
                          child: InkWell(
                            onTap: () {
                              setState(() {
                                _currentIndex = index;
                              });
                            },
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? AppColors.primaryBlue
                                            .withValues(alpha: 0.12)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Icon(
                                    selected ? item.$2 : item.$1,
                                    size: 25,
                                    color: selected
                                        ? AppColors.primaryBlue
                                        : Colors.grey.shade700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    item.$3,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: labelSize,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: selected
                                          ? AppColors.primaryBlue
                                          : Colors.grey.shade700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
