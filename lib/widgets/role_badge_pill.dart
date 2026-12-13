import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../utils/app_colors.dart';

class RoleBadgePill extends StatelessWidget {
  final UserRole currentRole;

  // Kept for compatibility with existing screens.
  final Function(UserRole)? onRoleSelected;

  const RoleBadgePill({
    super.key,
    required this.currentRole,
    this.onRoleSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 160),
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: AppColors.primaryBlue.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.primaryBlue.withValues(alpha: 0.2),
        ),
      ),
      child: Text(
        currentRole.nameString,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.primaryBlue,
        ),
      ),
    );
  }
}
