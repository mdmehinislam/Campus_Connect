import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../models/user_model.dart';
import '../../core/config/grade_api_config.dart';
import '../../widgets/r2_profile_avatar.dart';

class ManageUsersScreen extends StatefulWidget {
  final UserModel currentUser;
  final String initialRoleFilter;

  const ManageUsersScreen({
    super.key,
    required this.currentUser,
    this.initialRoleFilter = 'All',
  });

  @override
  State<ManageUsersScreen> createState() => _ManageUsersScreenState();
}

class _ManageUsersScreenState extends State<ManageUsersScreen> {
  static const String _apiBaseUrl = GradeApiConfig.baseUrl;
  @override
  void initState() {
    super.initState();

    const allowedFilters = [
      'All',
      'Student',
      'Class Representative (CR)',
      'Teacher',
      'Program Coordinator',
      'Super Admin',
    ];

    _roleFilter = allowedFilters.contains(widget.initialRoleFilter)
        ? widget.initialRoleFilter
        : 'All';
  }

  final TextEditingController _searchController = TextEditingController();

  String _search = '';
  String _roleFilter = 'All';
  bool _isCreating = false;

  bool get _isSuperAdmin => widget.currentUser.role == UserRole.superAdmin;

  bool get _isProgramCoordinator =>
      widget.currentUser.role == UserRole.programCoordinator;

  bool get _canCreateAccounts => _isSuperAdmin || _isProgramCoordinator;

  List<String> get _availableRoles {
    if (_isSuperAdmin) {
      return [
        UserRole.cr.nameString,
        UserRole.teacher.nameString,
        UserRole.programCoordinator.nameString,
      ];
    }

    return [
      UserRole.cr.nameString,
      UserRole.teacher.nameString,
    ];
  }

  List<String> get _filterRoles {
    return [
      'All',
      UserRole.student.nameString,
      UserRole.cr.nameString,
      UserRole.teacher.nameString,
      UserRole.programCoordinator.nameString,
      UserRole.superAdmin.nameString,
    ];
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Query<Map<String, dynamic>> _usersQuery() {
    final users = FirebaseFirestore.instance.collection('users');

    if (_isSuperAdmin) {
      return users;
    }

    final department = widget.currentUser.department.trim();
    final isCse = ['cse', 'bsc in cse'].contains(department.toLowerCase());
    return isCse
        ? users.where('department',
            whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
        : users.where('department', isEqualTo: department);
  }

  UserRole _roleFromString(String role) {
    switch (role) {
      case 'Class Representative (CR)':
      case 'CR':
        return UserRole.cr;
      case 'Teacher':
        return UserRole.teacher;
      case 'Program Coordinator':
      case 'Department Admin':
        return UserRole.programCoordinator;
      case 'Super Admin':
        return UserRole.superAdmin;
      case 'Student':
        return UserRole.student;
      default:
        return UserRole.student;
    }
  }

  Future<void> _createAccount({
    required String name,
    required String email,
    required String password,
    required String role,
    required String department,
    required String studentId,
    required String semester,
  }) async {
    if (!_canCreateAccounts) {
      throw Exception('You do not have permission to create accounts.');
    }

    final selectedRole = _roleFromString(role);

    if (selectedRole == UserRole.student ||
        selectedRole == UserRole.superAdmin) {
      throw Exception('This role cannot be created from this screen.');
    }

    if (_isProgramCoordinator && selectedRole == UserRole.programCoordinator) {
      throw Exception(
        'Program Coordinators cannot create another Program Coordinator.',
      );
    }

    if (selectedRole == UserRole.cr) {
      if (studentId.trim().isEmpty) {
        throw Exception('Student ID is required for CR.');
      }

      if (semester.trim().isEmpty) {
        throw Exception('Semester is required for CR.');
      }
    }

    final finalDepartment = _isProgramCoordinator
        ? widget.currentUser.department
        : department.trim();

    if (finalDepartment.isEmpty) {
      throw Exception('Department is required.');
    }

    final currentAdmin = FirebaseAuth.instance.currentUser;

    if (currentAdmin == null) {
      throw Exception('Please sign in again.');
    }

    final idToken = await currentAdmin.getIdToken(true);

    if (idToken == null || idToken.isEmpty) {
      throw Exception('Could not verify your login. Please sign in again.');
    }

    final uri = Uri.parse('$_apiBaseUrl/admin/create-user');

    final response = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $idToken',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'name': name.trim(),
            'email': email.trim().toLowerCase(),
            'password': password,
            'role': role,
            'department': finalDepartment,
            'studentId': selectedRole == UserRole.cr ? studentId.trim() : '',
            'semester': selectedRole == UserRole.cr ? semester.trim() : 'N/A',
          }),
        )
        .timeout(const Duration(seconds: 30));

    Map<String, dynamic> result;

    try {
      final decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic>) {
        throw const FormatException();
      }

      result = decoded;
    } catch (_) {
      throw Exception(
        'Server returned an invalid response (${response.statusCode}).',
      );
    }

    if (response.statusCode != 200 || result['success'] != true) {
      final message =
          result['error'] ?? result['message'] ?? 'Account creation failed.';

      throw Exception(message.toString());
    }
  }

  Future<void> _showCreateAccountDialog() async {
    if (!_canCreateAccounts || _isCreating) return;

    final formKey = GlobalKey<FormState>();

    final nameController = TextEditingController();
    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    final studentIdController = TextEditingController();
    final semesterController = TextEditingController();

    final departmentController = TextEditingController(
      text: _isProgramCoordinator ? widget.currentUser.department : '',
    );

    String selectedRole = UserRole.cr.nameString;
    bool obscurePassword = true;

    try {
      final accountData = await showDialog<Map<String, String>>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final isCr = selectedRole == UserRole.cr.nameString;

              return AlertDialog(
                title: const Text('Create New Account'),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: Form(
                      key: formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DropdownButtonFormField<String>(
                            initialValue: selectedRole,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Account Role',
                              border: OutlineInputBorder(),
                            ),
                            items: _availableRoles
                                .map(
                                  (role) => DropdownMenuItem(
                                    value: role,
                                    child: Text(role),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              if (value != null) {
                                setDialogState(() {
                                  selectedRole = value;
                                });
                              }
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: nameController,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Full Name',
                              prefixIcon: Icon(Icons.person_outline),
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Name is required';
                              }

                              if (value.trim().length > 100) {
                                return 'Name is too long';
                              }

                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          if (isCr) ...[
                            TextFormField(
                              controller: studentIdController,
                              decoration: const InputDecoration(
                                labelText: 'Student ID',
                                prefixIcon: Icon(Icons.badge_outlined),
                                border: OutlineInputBorder(),
                              ),
                              validator: (value) {
                                if (isCr &&
                                    (value == null || value.trim().isEmpty)) {
                                  return 'Student ID is required';
                                }

                                if (value != null && value.trim().length > 50) {
                                  return 'Student ID is too long';
                                }

                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: emailController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email Address',
                              prefixIcon: Icon(Icons.email_outlined),
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              final email = value?.trim() ?? '';

                              if (email.isEmpty) {
                                return 'Email is required';
                              }

                              if (!RegExp(
                                r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                              ).hasMatch(email)) {
                                return 'Enter a valid email address';
                              }

                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: passwordController,
                            obscureText: obscurePassword,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setDialogState(() {
                                    obscurePassword = !obscurePassword;
                                  });
                                },
                                icon: Icon(
                                  obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                              border: const OutlineInputBorder(),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Password is required';
                              }

                              if (value.length < 8) {
                                return 'Minimum 8 characters required';
                              }

                              if (value.length > 128) {
                                return 'Password is too long';
                              }

                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          if (isCr) ...[
                            TextFormField(
                              controller: semesterController,
                              decoration: const InputDecoration(
                                labelText: 'Semester',
                                prefixIcon: Icon(Icons.school_outlined),
                                hintText: 'e.g. 6th Semester',
                                border: OutlineInputBorder(),
                              ),
                              validator: (value) {
                                if (isCr &&
                                    (value == null || value.trim().isEmpty)) {
                                  return 'Semester is required';
                                }

                                if (value != null && value.trim().length > 50) {
                                  return 'Semester is too long';
                                }

                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: departmentController,
                            enabled: !_isProgramCoordinator,
                            decoration: InputDecoration(
                              labelText: 'Department',
                              prefixIcon: const Icon(Icons.business_outlined),
                              border: const OutlineInputBorder(),
                              helperText: _isProgramCoordinator
                                  ? 'Your department is assigned automatically'
                                  : null,
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Department is required';
                              }

                              if (value.trim().length > 100) {
                                return 'Department is too long';
                              }

                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  FilledButton.icon(
                    onPressed: () {
                      if (!formKey.currentState!.validate()) {
                        return;
                      }

                      Navigator.pop(
                        dialogContext,
                        {
                          'name': nameController.text.trim(),
                          'email': emailController.text.trim(),
                          'password': passwordController.text,
                          'role': selectedRole,
                          'department': departmentController.text.trim(),
                          'studentId': studentIdController.text.trim(),
                          'semester': semesterController.text.trim(),
                        },
                      );
                    },
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Create Account'),
                  ),
                ],
              );
            },
          );
        },
      );

      if (accountData == null || !mounted) return;

      setState(() {
        _isCreating = true;
      });

      try {
        await _createAccount(
          name: accountData['name']!,
          email: accountData['email']!,
          password: accountData['password']!,
          role: accountData['role']!,
          department: accountData['department']!,
          studentId: accountData['studentId']!,
          semester: accountData['semester']!,
        );

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Account created successfully!'),
            backgroundColor: Colors.green,
          ),
        );
      } on Exception catch (error) {
        if (!mounted) return;

        final message = error.toString().replaceFirst(
              'Exception: ',
              '',
            );

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 5),
          ),
        );
      } finally {
        if (mounted) {
          setState(() {
            _isCreating = false;
          });
        }
      }
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      nameController.dispose();
      emailController.dispose();
      passwordController.dispose();
      studentIdController.dispose();
      semesterController.dispose();
      departmentController.dispose();
    }
  }

  List<UserModel> _filterUsers(List<UserModel> users) {
    return users.where((user) {
      final matchesRole =
          _roleFilter == 'All' || user.role.nameString == _roleFilter;

      final searchText = _search.toLowerCase();

      final matchesSearch = searchText.isEmpty ||
          user.name.toLowerCase().contains(searchText) ||
          user.email.toLowerCase().contains(searchText) ||
          user.studentId.toLowerCase().contains(searchText) ||
          user.department.toLowerCase().contains(searchText);

      return matchesRole && matchesSearch;
    }).toList();
  }

  Color _roleColor(UserRole role) {
    switch (role) {
      case UserRole.student:
        return Colors.blue;
      case UserRole.cr:
        return Colors.deepPurple;
      case UserRole.teacher:
        return Colors.teal;
      case UserRole.programCoordinator:
        return Colors.orange;
      case UserRole.superAdmin:
        return Colors.red;
    }
  }

  Widget _buildUserCard(UserModel user) {
    final color = _roleColor(user.role);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 8,
        ),
        leading: R2ProfileAvatar(
          photoPath: user.photoUrl,
          name: user.name,
          radius: 22,
        ),
        title: Text(
          user.name,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(user.email),
              const SizedBox(height: 3),
              Text(
                '${user.role.nameString} · ${user.department}',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (user.studentId.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  'Student ID: ${user.studentId}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              if (user.semester.isNotEmpty && user.semester != 'N/A') ...[
                const SizedBox(height: 3),
                Text(
                  user.semester,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        isThreeLine: true,
      ),
    );
  }

  Widget _buildUserList() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _usersQuery().snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Failed to load users:\n${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final users = snapshot.data!.docs.map((doc) {
          return UserModel.fromMap(doc.data(), doc.id);
        }).toList();

        final filteredUsers = _filterUsers(users);

        if (filteredUsers.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.people_outline,
                  size: 54,
                  color: Colors.grey,
                ),
                const SizedBox(height: 12),
                Text(
                  users.isEmpty ? 'No users found' : 'No matching users found',
                  style: const TextStyle(
                    fontSize: 16,
                    color: Colors.grey,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          itemCount: filteredUsers.length,
          itemBuilder: (context, index) {
            return _buildUserCard(filteredUsers[index]);
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Users'),
        actions: [
          if (_canCreateAccounts)
            IconButton(
              tooltip: 'Create Account',
              onPressed: _isCreating ? null : _showCreateAccountDialog,
              icon: const Icon(Icons.person_add_alt_1),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (value) {
                setState(() {
                  _search = value.trim();
                });
              },
              decoration: InputDecoration(
                hintText: 'Search by name, email, ID or department',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _search = '';
                          });
                        },
                        icon: const Icon(Icons.clear),
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: DropdownButtonFormField<String>(
              initialValue: _roleFilter,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Filter by Role',
                prefixIcon: Icon(Icons.filter_list),
                border: OutlineInputBorder(),
              ),
              items: _filterRoles.map((role) {
                return DropdownMenuItem(
                  value: role,
                  child: Text(role),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _roleFilter = value;
                  });
                }
              },
            ),
          ),
          if (_isCreating) const LinearProgressIndicator(),
          Expanded(
            child: _buildUserList(),
          ),
        ],
      ),
      floatingActionButton: _canCreateAccounts
          ? FloatingActionButton.extended(
              heroTag: 'manage_users_create_account_fab',
              onPressed: _isCreating ? null : _showCreateAccountDialog,
              icon: const Icon(Icons.person_add),
              label: const Text('Create Account'),
            )
          : null,
    );
  }
}
