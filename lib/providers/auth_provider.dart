import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/user_model.dart';
import '../core/constants/app_constants.dart';
import '../core/services/firebase_service.dart';
import '../core/services/notification_service.dart';

class AuthProvider extends ChangeNotifier {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  UserModel? _currentUser;
  bool _isLoading = false;
  bool _isAuthReady = false;
  String? _errorMessage;

  StreamSubscription<User?>? _authSubscription;

  UserModel? get currentUser => _currentUser;
  bool get isLoading => _isLoading;
  bool get isAuthReady => _isAuthReady;
  bool get isAuthenticated => _currentUser != null;
  String? get errorMessage => _errorMessage;

  AuthProvider() {
    _initAuthListener();
  }

  // AUTH STATE LISTENER

  @visibleForTesting
  void setCurrentUserForTest(UserModel? user) {
    _currentUser = user;
    notifyListeners();
  }

  void _initAuthListener() {
    _authSubscription = _auth.authStateChanges().listen(
      (firebaseUser) async {
        try {
          if (firebaseUser == null) {
            _currentUser = null;
          } else {
            await _fetchUserProfile(firebaseUser.uid);
          }
        } catch (e) {
          debugPrint('Auth state error: $e');
          _currentUser = null;
          _errorMessage = 'Unable to load your account profile.';
        } finally {
          _isAuthReady = true;
          notifyListeners();
        }
      },
      onError: (error) {
        debugPrint('Auth listener error: $error');
        _currentUser = null;
        _isAuthReady = true;
        _errorMessage = 'Authentication service error.';
        notifyListeners();
      },
    );
  }

  // FIRESTORE USER PROFILE

  Future<void> _fetchUserProfile(String uid) async {
    final doc = await _db.collection(AppConstants.colUsers).doc(uid).get();

    if (!doc.exists || doc.data() == null) {
      _currentUser = null;
      throw Exception(
        'User profile not found. Contact your administrator.',
      );
    }

    final data = doc.data()!;
    debugPrint('PROFILE NAME: ${data['name']}');
    debugPrint('PROFILE DEPARTMENT: ${data['department']}');
    debugPrint('PROFILE SEMESTER: ${data['semester']}');
    _currentUser = UserModel.fromMap(data, doc.id);
    await _syncPublicProfile(_currentUser!);

    await NotificationService().registerUserDevice(
      uid: doc.id,
      department: _currentUser!.department,
    );
  }

  // SYNC SAFE PUBLIC PROFILE FOR COMMUNITY
  Future<bool> _syncPublicProfile(UserModel user) async {
    try {
      final privateDoc =
          await _db.collection(AppConstants.colUsers).doc(user.uid).get();

      if (!privateDoc.exists || privateDoc.data() == null) {
        throw Exception('Private user profile not found.');
      }

      final data = privateDoc.data()!;

      await _db.collection('publicProfiles').doc(user.uid).set({
        'name': data['name'] ?? '',
        'role': data['role'] ?? '',
        'department': data['department'] ?? '',
        'photoUrl': data['photoUrl'] ?? '',
      });

      debugPrint('Public profile synced: ${user.uid}');
      return true;
    } catch (e) {
      debugPrint('Public profile sync error: $e');
      return false;
    }
  }

  // LOGIN

  Future<bool> login(String email, String password) async {
    _setLoading(true);

    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );

      final firebaseUser = credential.user;

      if (firebaseUser == null) {
        throw Exception('Firebase could not authenticate this account.');
      }

      await _fetchUserProfile(firebaseUser.uid);

      FirebaseService().logEvent(
        'login',
        parameters: {
          'method': 'email_password',
          'role': _currentUser!.role.nameString,
        },
      );

      _errorMessage = null;
      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e) {
      _currentUser = null;
      _errorMessage = _getAuthErrorMessage(e);
    } catch (e) {
      debugPrint('Login error: $e');
      _currentUser = null;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');

      if (_auth.currentUser != null) {
        await _auth.signOut();
      }
    }

    _setLoading(false);
    return false;
  }

  // STUDENT REGISTRATION

  Future<bool> register({
    required String name,
    required String studentId,
    required String email,
    required String password,
    required String department,
    required String semester,
    required UserRole role,
  }) async {
    _setLoading(true);

    User? createdUser;

    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );

      createdUser = credential.user;

      if (createdUser == null) {
        throw Exception('Unable to create your Firebase account.');
      }

      await createdUser.updateDisplayName(name.trim());

      final userModel = UserModel(
        uid: createdUser.uid,
        studentId: studentId.trim(),
        name: name.trim(),
        email: email.trim().toLowerCase(),
        role: UserRole.student,
        department: department,
        semester: semester,
        institution: 'BUBT',
        coursesCount: 0,
        notesCount: 0,
        eventsCount: 0,
        cgpa: 0.0,
      );

      await _db
          .collection(AppConstants.colUsers)
          .doc(createdUser.uid)
          .set(userModel.toMap());

      _currentUser = userModel;

      FirebaseService().logEvent(
        'sign_up',
        parameters: {
          'method': 'email_password',
          'role': UserRole.student.nameString,
          'department': department,
        },
      );

      _errorMessage = null;
      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = _getAuthErrorMessage(e);
    } catch (e) {
      debugPrint('Registration error: $e');
      _errorMessage = 'Registration failed: ${e.toString()}';

      if (createdUser != null) {
        try {
          await createdUser.delete();
        } catch (deleteError) {
          debugPrint('Could not roll back incomplete account: $deleteError');
          try {
            await _auth.signOut();
          } catch (signOutError) {
            debugPrint('Sign out error: $signOutError');
          }
        }
        _currentUser = null;
      }
    }

    _setLoading(false);
    return false;
  }

  // PASSWORD RESET EMAIL

  Future<bool> resetPassword(String email) async {
    _errorMessage = null;

    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = _getAuthErrorMessage(e);
    } catch (e) {
      _errorMessage = 'Unable to send password reset email.';
    }

    notifyListeners();
    return false;
  }

  // CHANGE PROFILE NAME

  Future<bool> updateProfileName(String newName) async {
    final user = _currentUser;
    final firebaseUser = _auth.currentUser;

    if (user == null || firebaseUser == null) {
      _errorMessage = 'Please login again.';
      notifyListeners();
      return false;
    }

    final name = newName.trim();

    if (name.length < 2 || name.length > 100) {
      _errorMessage = 'Name must be between 2 and 100 characters.';
      notifyListeners();
      return false;
    }

    try {
      await _db.collection(AppConstants.colUsers).doc(user.uid).update({
        'name': name,
        'displayName': name,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      await firebaseUser.updateDisplayName(name);

      _currentUser = _copyUser(user, name: name);
      await _syncPublicProfile(_currentUser!);

      _errorMessage = null;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = _getAuthErrorMessage(e);
    } catch (e) {
      debugPrint('Profile name update error: $e');
      _errorMessage = 'Could not update profile name.';
    }

    notifyListeners();
    return false;
  }

  // SAVE PROFILE PHOTO PATH

  Future<bool> updateProfilePhoto(String photoPath) async {
    final user = _currentUser;

    if (user == null) {
      _errorMessage = 'Please login again.';
      notifyListeners();
      return false;
    }

    if (photoPath.trim().isEmpty) {
      _errorMessage = 'Invalid profile photo path.';
      notifyListeners();
      return false;
    }

    try {
      await _db.collection(AppConstants.colUsers).doc(user.uid).update({
        'photoUrl': photoPath,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      _currentUser = _copyUser(user, photoUrl: photoPath);
      final publicSynced = await _syncPublicProfile(_currentUser!);

      if (!publicSynced) {
        _errorMessage =
            'Photo saved, but Community profile sync failed. Please try again.';
        notifyListeners();
        return false;
      }

      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Profile photo update error: $e');
      _errorMessage = 'Could not save profile photo.';
      notifyListeners();
      return false;
    }
  }

  // CHANGE PASSWORD - VERIFY CURRENT PASSWORD FIRST

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final firebaseUser = _auth.currentUser;

    if (firebaseUser == null || firebaseUser.email == null) {
      _errorMessage = 'Please login again.';
      notifyListeners();
      return false;
    }

    if (currentPassword.isEmpty || newPassword.isEmpty) {
      _errorMessage = 'Please fill in all password fields.';
      notifyListeners();
      return false;
    }

    if (newPassword.length < 8) {
      _errorMessage = 'New password must contain at least 8 characters.';
      notifyListeners();
      return false;
    }

    if (currentPassword == newPassword) {
      _errorMessage = 'New password must be different from current password.';
      notifyListeners();
      return false;
    }

    try {
      final credential = EmailAuthProvider.credential(
        email: firebaseUser.email!,
        password: currentPassword,
      );

      // Verify the current password.
      await firebaseUser.reauthenticateWithCredential(credential);

      // Update Firebase Authentication password.
      await firebaseUser.updatePassword(newPassword);

      _errorMessage = null;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      debugPrint('Password change error: ${e.code}');
      switch (e.code) {
        case 'wrong-password':
        case 'invalid-credential':
          _errorMessage = 'Your current password is incorrect.';
          break;
        case 'weak-password':
          _errorMessage = 'New password is too weak.';
          break;
        case 'requires-recent-login':
          _errorMessage = 'Please sign in again before changing password.';
          break;
        case 'network-request-failed':
          _errorMessage = 'Network error. Check your internet connection.';
          break;
        case 'too-many-requests':
          _errorMessage = 'Too many attempts. Please try again later.';
          break;
        default:
          _errorMessage = e.message ?? 'Could not change password.';
      }
    } catch (e) {
      debugPrint('Password change error: $e');
      _errorMessage = 'Could not change password.';
    }

    notifyListeners();
    return false;
  }

  // ROLE SWITCHING DISABLED

  @Deprecated('Role switching is disabled in Firebase-only mode.')
  void switchRole(UserRole role) {
    debugPrint('Role switching is disabled. Use the assigned account role.');
  }

  // ACADEMIC INFORMATION UPDATE

  Future<bool> updateStudentAcademic({
    required String newDepartment,
    required String newSemester,
  }) async {
    if (_currentUser == null) return false;

    if (_currentUser!.role == UserRole.student ||
        _currentUser!.role == UserRole.cr) {
      _errorMessage = AppConstants.academicLockMessage;
      notifyListeners();
      return false;
    }

    final uid = _currentUser!.uid;

    try {
      await _db.collection(AppConstants.colUsers).doc(uid).update({
        'department': newDepartment,
        'semester': newSemester,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (_currentUser?.uid == uid) {
        _currentUser = _copyUser(
          _currentUser!,
          department: newDepartment,
          semester: newSemester,
        );
      }

      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (error) {
      debugPrint('Academic update error: $error');
      _errorMessage = 'Could not update academic information.';
      notifyListeners();
      return false;
    }
  }

  // SUPER ADMIN: UPDATE STUDENT ACADEMIC INFORMATION

  Future<bool> updateStudentBySuperAdmin({
    required String targetStudentId,
    required String newDepartment,
    required String newSemester,
  }) async {
    if (_currentUser?.role != UserRole.superAdmin) {
      _errorMessage = 'Only Super Admin can perform this action.';
      notifyListeners();
      return false;
    }

    try {
      final matches = await _db
          .collection(AppConstants.colUsers)
          .where('studentId', isEqualTo: targetStudentId.trim())
          .limit(2)
          .get();

      if (matches.docs.isEmpty) {
        throw Exception('Student ID was not found.');
      }

      if (matches.docs.length != 1) {
        throw Exception('This Student ID is not unique.');
      }

      final target = matches.docs.single;
      final targetRole = target.data()['role']?.toString() ?? '';

      if (!['Student', 'Class Representative (CR)', 'CR']
          .contains(targetRole)) {
        throw Exception('The selected account is not a student or CR.');
      }

      final batch = _db.batch();

      batch.update(target.reference, {
        'department': newDepartment,
        'semester': newSemester,
        'transferredBy': _currentUser!.uid,
        'transferredAt': FieldValue.serverTimestamp(),
      });

      batch.set(_db.collection('auditLogs').doc(), {
        'action': 'TRANSFER_STUDENT',
        'targetStudentId': targetStudentId.trim(),
        'newDepartment': newDepartment,
        'newSemester': newSemester,
        'department': newDepartment,
        'actorUid': _currentUser!.uid,
        'actorRole': 'Super Admin',
        'createdAt': FieldValue.serverTimestamp(),
      });

      await batch.commit();

      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (error) {
      debugPrint('Super Admin transfer error: $error');
      _errorMessage = error.toString().replaceFirst('Exception: ', '');
    }

    notifyListeners();
    return false;
  }

  // COPY USER MODEL

  UserModel _copyUser(
    UserModel user, {
    String? name,
    String? department,
    String? semester,
    String? photoUrl,
  }) {
    return UserModel(
      uid: user.uid,
      studentId: user.studentId,
      name: name ?? user.name,
      email: user.email,
      role: user.role,
      department: department ?? user.department,
      semester: semester ?? user.semester,
      institution: user.institution,
      coursesCount: user.coursesCount,
      notesCount: user.notesCount,
      eventsCount: user.eventsCount,
      cgpa: user.cgpa,
      photoUrl: photoUrl ?? user.photoUrl,
    );
  }

  // FIREBASE AUTH ERROR MESSAGES

  String _getAuthErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Invalid email or password.';
      case 'email-already-in-use':
        return 'This email is already registered.';
      case 'weak-password':
        return 'Password is too weak. Use a stronger password.';
      case 'network-request-failed':
        return 'Network error. Check your internet connection.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'user-disabled':
        return 'This account has been disabled.';
      default:
        return e.message ?? 'Authentication failed.';
    }
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  // LOGOUT

  Future<void> logout() async {
    try {
      await _auth.signOut();
      _currentUser = null;
      _errorMessage = null;
    } catch (e) {
      debugPrint('Logout error: $e');
      _errorMessage = 'Unable to sign out. Please try again.';
    }

    notifyListeners();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}
