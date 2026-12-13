import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';

import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/role_badge_pill.dart';
import '../../core/utils/helpers.dart';
import '../../core/routes/app_routes.dart';
import '../../core/services/r2_storage_service.dart';
import '../../utils/app_colors.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _uploadingPhoto = false;
  Future<Uint8List?>? _photoFuture;
  String? _loadedPhotoPath;

  @override
  void initState() {
    super.initState();
    _preparePhoto();
  }

  void _preparePhoto() {
    final path = context.read<AuthProvider>().currentUser?.photoUrl;

    if (path != null && path.trim().isNotEmpty) {
      _loadedPhotoPath = path;
      _photoFuture = R2StorageService.instance.downloadFile(path);
    } else {
      _loadedPhotoPath = null;
      _photoFuture = null;
    }
  }

  void _refreshPhoto(String path) {
    if (!mounted) return;

    setState(() {
      _loadedPhotoPath = path;
      _photoFuture = R2StorageService.instance.downloadFile(path);
    });
  }

  // =====================================================
  // PROFILE PHOTO PICKER - file_picker 13.x API
  // =====================================================

  Future<void> _pickProfilePhoto() async {
    if (_uploadingPhoto) return;

    try {
      final file = await FilePicker.pickFile(
        type: FileType.image,
      );

      if (file == null) return;

      Uint8List bytes;

      try {
        bytes = await file.readAsBytes();
      } catch (_) {
        _showMessage('Could not read the selected image.');
        return;
      }

      if (bytes.isEmpty) {
        _showMessage('Could not read the selected image.');
        return;
      }

      if (bytes.length > 5 * 1024 * 1024) {
        _showMessage('Profile image must be 5 MB or smaller.');
        return;
      }

      final extension = file.extension?.toLowerCase() ?? '';

      if (!['jpg', 'jpeg', 'png', 'webp'].contains(extension)) {
        _showMessage(
          'Only JPG, JPEG, PNG and WEBP images are allowed.',
        );
        return;
      }

      setState(() => _uploadingPhoto = true);

      final path = await R2StorageService.instance.uploadProfilePhoto(
        fileName: file.name,
        fileBytes: bytes,
      );

      if (!mounted) return;

      final success =
          await context.read<AuthProvider>().updateProfilePhoto(path);

      if (!mounted) return;

      if (success) {
        _refreshPhoto(path);
        _showMessage('Profile photo updated successfully.');
      } else {
        _showMessage(
          context.read<AuthProvider>().errorMessage ??
              'Could not save profile photo.',
        );
      }
    } catch (e) {
      if (mounted) {
        _showMessage(
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _uploadingPhoto = false);
      }
    }
  }

  // =====================================================
  // CHANGE PROFILE NAME
  // =====================================================

  Future<void> _showEditNameDialog(String currentName) async {
    final controller = TextEditingController(text: currentName);

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          bool saving = false;

          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                title: const Text('Change Name'),
                content: TextField(
                  controller: controller,
                  autofocus: true,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed:
                        saving ? null : () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: saving
                        ? null
                        : () async {
                            final name = controller.text.trim();

                            if (name.length < 2) {
                              _showMessage('Please enter a valid name.');
                              return;
                            }

                            setDialogState(() => saving = true);

                            final success = await context
                                .read<AuthProvider>()
                                .updateProfileName(name);

                            if (!dialogContext.mounted) return;

                            if (success) {
                              Navigator.pop(dialogContext);
                              _showMessage('Name updated successfully.');
                            } else {
                              setDialogState(() => saving = false);
                              _showMessage(
                                context.read<AuthProvider>().errorMessage ??
                                    'Could not update name.',
                              );
                            }
                          },
                    child: saving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      controller.dispose();
    }
  }

  // =====================================================
  // CHANGE PASSWORD
  // =====================================================

  Future<void> _showChangePasswordDialog() async {
    final currentController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();

    bool saving = false;
    bool obscureCurrent = true;
    bool obscureNew = true;
    bool obscureConfirm = true;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                title: const Text('Change Password'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: currentController,
                        obscureText: obscureCurrent,
                        decoration: InputDecoration(
                          labelText: 'Current password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () {
                              setDialogState(
                                () => obscureCurrent = !obscureCurrent,
                              );
                            },
                            icon: Icon(
                              obscureCurrent
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: newController,
                        obscureText: obscureNew,
                        decoration: InputDecoration(
                          labelText: 'New password',
                          prefixIcon: const Icon(Icons.lock_reset),
                          suffixIcon: IconButton(
                            onPressed: () {
                              setDialogState(
                                () => obscureNew = !obscureNew,
                              );
                            },
                            icon: Icon(
                              obscureNew
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: confirmController,
                        obscureText: obscureConfirm,
                        decoration: InputDecoration(
                          labelText: 'Confirm new password',
                          prefixIcon: const Icon(Icons.verified_user_outlined),
                          suffixIcon: IconButton(
                            onPressed: () {
                              setDialogState(
                                () => obscureConfirm = !obscureConfirm,
                              );
                            },
                            icon: Icon(
                              obscureConfirm
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Password must contain at least 8 characters.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed:
                        saving ? null : () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: saving
                        ? null
                        : () async {
                            final current = currentController.text;
                            final newPassword = newController.text;
                            final confirm = confirmController.text;

                            if (current.isEmpty ||
                                newPassword.isEmpty ||
                                confirm.isEmpty) {
                              _showMessage('Please fill in all fields.');
                              return;
                            }

                            if (newPassword.length < 8) {
                              _showMessage(
                                'New password must be at least 8 characters.',
                              );
                              return;
                            }

                            if (newPassword != confirm) {
                              _showMessage('New passwords do not match.');
                              return;
                            }

                            setDialogState(() => saving = true);

                            final success = await context
                                .read<AuthProvider>()
                                .changePassword(
                                  currentPassword: current,
                                  newPassword: newPassword,
                                );

                            if (!dialogContext.mounted) return;

                            if (success) {
                              Navigator.pop(dialogContext);
                              _showMessage('Password changed successfully.');
                            } else {
                              setDialogState(() => saving = false);
                              _showMessage(
                                context.read<AuthProvider>().errorMessage ??
                                    'Could not change password.',
                              );
                            }
                          },
                    child: saving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Update Password'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      currentController.dispose();
      newController.dispose();
      confirmController.dispose();
    }
  }

  // =====================================================
  // SNACKBAR MESSAGE
  // =====================================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  // =====================================================
  // PROFILE AVATAR
  // =====================================================

  Widget _buildProfileAvatar(UserModel user) {
    final initial =
        user.name.trim().isNotEmpty ? user.name.trim()[0].toUpperCase() : 'U';

    final photoPath = user.photoUrl;

    Widget avatar = CircleAvatar(
      radius: 48,
      backgroundColor: AppColors.primaryBlue.withValues(alpha: 0.12),
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.bold,
          color: AppColors.primaryBlue,
        ),
      ),
    );

    if (photoPath != null && photoPath.trim().isNotEmpty) {
      if (_loadedPhotoPath != photoPath) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _loadedPhotoPath != photoPath) {
            _refreshPhoto(photoPath);
          }
        });
      }

      avatar = FutureBuilder<Uint8List?>(
        future: _photoFuture,
        builder: (context, snapshot) {
          if (snapshot.hasData && snapshot.data != null) {
            return CircleAvatar(
              radius: 48,
              backgroundColor: Colors.grey.shade200,
              backgroundImage: MemoryImage(snapshot.data!),
            );
          }

          if (snapshot.hasError) {
            return CircleAvatar(
              radius: 48,
              backgroundColor: AppColors.primaryBlue.withValues(alpha: 0.12),
              child: Text(
                initial,
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryBlue,
                ),
              ),
            );
          }

          return const CircleAvatar(
            radius: 48,
            child: CircularProgressIndicator(strokeWidth: 2),
          );
        },
      );
    }

    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        avatar,
        Material(
          color: AppColors.primaryBlue,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _uploadingPhoto ? null : _pickProfilePhoto,
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: _uploadingPhoto
                  ? const SizedBox(
                      height: 17,
                      width: 17,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(
                      Icons.camera_alt,
                      color: Colors.white,
                      size: 17,
                    ),
            ),
          ),
        ),
      ],
    );
  }

  // =====================================================
  // MAIN BUILD
  // =====================================================

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final isStudentOrCr =
        user.role == UserRole.student || user.role == UserRole.cr;

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      appBar: AppBar(
        title: const Text('Institutional Profile'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: RoleBadgePill(
              currentRole: user.role,
              onRoleSelected: (role) => auth.switchRole(role),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // PROFILE HEADER
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  _buildProfileAvatar(user),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _uploadingPhoto ? null : _pickProfilePhoto,
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: Text(
                      _uploadingPhoto ? 'Uploading...' : 'Change Profile Photo',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    user.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ID: ${user.studentId} · ${user.institution}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.email_outlined,
                        size: 14,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          user.email,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      user.role.nameString,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryBlue,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ACCOUNT SETTINGS
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Account Settings',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: Colors.white,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        child: Icon(Icons.person_outline),
                      ),
                      title: const Text('Change Name'),
                      subtitle: const Text('Update your profile name'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showEditNameDialog(user.name),
                    ),
                  ),
                  const Divider(height: 1),
                  Material(
                    color: Colors.white,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        child: Icon(Icons.lock_outline),
                      ),
                      title: const Text('Change Password'),
                      subtitle:
                          const Text('Verify your current password first'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _showChangePasswordDialog,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ACADEMIC INFORMATION
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Enrolled Academic Department',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      if (isStudentOrCr)
                        InkWell(
                          onTap: () =>
                              AppHelpers.showAcademicLockDialog(context),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.lock_rounded,
                                size: 14,
                                color: Color(0xFFEF4444),
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Locked Policy',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFEF4444),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _academicInfoTile(
                    icon: Icons.account_balance_outlined,
                    value: user.department,
                    locked: isStudentOrCr,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Enrolled Semester',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _academicInfoTile(
                    icon: Icons.calendar_today_outlined,
                    value: user.semester,
                    locked: isStudentOrCr,
                  ),
                  if (isStudentOrCr) ...[
                    const SizedBox(height: 12),
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 14,
                          color: Color(0xFF64748B),
                        ),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Academic Policy: Once an account is created, '
                            'students and CRs cannot change department or '
                            'semester. Only Super Admin can reassign.',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // SIGN OUT
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626),
                side: const BorderSide(color: Color(0xFFFCA5A5)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Sign Out of Campus'),
              onPressed: () async {
                await auth.logout();

                if (!context.mounted) return;

                Navigator.pushNamedAndRemoveUntil(
                  context,
                  AppRoutes.login,
                  (route) => false,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // =====================================================
  // ACADEMIC INFORMATION TILE
  // =====================================================

  Widget _academicInfoTile({
    required IconData icon,
    required String value,
    required bool locked,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF5FAF7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: const Color(0xFF64748B)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
          if (locked)
            const Icon(
              Icons.lock_outline_rounded,
              size: 16,
              color: Color(0xFF94A3B8),
            ),
        ],
      ),
    );
  }
}
