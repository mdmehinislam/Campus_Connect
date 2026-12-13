import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/grade_api_service.dart';
import '../../core/utils/course_code.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../assignments/assignments_screen.dart';

class GradeManagementScreen extends StatefulWidget {
  final String? initialAdminTab;

  const GradeManagementScreen({super.key, this.initialAdminTab});

  @override
  State<GradeManagementScreen> createState() => _GradeManagementScreenState();
}

class _GradeManagementScreenState extends State<GradeManagementScreen> {
  @visibleForTesting
  String get selectedAdminTabForTest => _selectedAdminTab;

  @visibleForTesting
  void seedAdminReviewForTest({
    List<Map<String, dynamic>> results = const [],
    List<Map<String, dynamic>> pendingComponents = const [],
    required String tab,
  }) {
    _results = results;
    _pendingComponents = pendingComponents;
    _selectedAdminTab = tab;
    _loading = false;
    _working = false;
    _error = null;
    if (mounted) setState(() {});
  }

  final GradeApiService _api = GradeApiService();
  bool _loading = true;
  bool _working = false;
  String? _error;
  String? _selectedCourseId;
  String? _selectedSemester;
  List<Map<String, dynamic>> _courses = [];
  List<Map<String, dynamic>> _assessments = [];
  List<Map<String, dynamic>> _components = [];
  List<Map<String, dynamic>> _pendingComponents = [];
  List<Map<String, dynamic>> _results = [];
  List<Map<String, dynamic>> _gradeScale = [];

  String _selectedAdminTab = 'all';

  static const List<String> _componentOrder = [
    'attendance',
    'ct',
    'midterm',
    'final',
    'assignment',
    'presentation',
  ];

  static const Map<String, String> _componentTitles = {
    'attendance': 'Attendance',
    'ct': 'CT',
    'midterm': 'Midterm',
    'final': 'Final',
    'assignment': 'Assignment',
    'presentation': 'Presentation',
  };

  static const Map<String, double> _componentMaxMarks = {
    'attendance': 5,
    'ct': 10,
    'midterm': 30,
    'final': 40,
    'assignment': 10,
    'presentation': 5,
  };

  UserRole? get _role => context.read<AuthProvider>().currentUser?.role;
  bool get _isTeacher => _role == UserRole.teacher;
  bool get _isAdmin =>
      _role == UserRole.programCoordinator || _role == UserRole.superAdmin;

  @override
  void initState() {
    super.initState();
    final requestedRaw = (widget.initialAdminTab ?? '').toLowerCase().trim();
    final hasRequestedTab = requestedRaw.isNotEmpty;
    final requested = hasRequestedTab ? requestedRaw : 'all';
    if (requested == 'publish') {
      _selectedAdminTab = 'publish';
    } else if (requested == 'pending') {
      _selectedAdminTab = 'pending';
    } else if (requested == 'components' || requested == 'review') {
      _selectedAdminTab = 'components';
    } else {
      _selectedAdminTab = 'all';
    }
    // Admins/coordinators default to the new component-review workflow when no
    // explicit tab argument is passed. Explicit tab args remain honored.
    if (!hasRequestedTab) {
      final user = context.read<AuthProvider>().currentUser;
      final isAdmin = user?.role == UserRole.programCoordinator ||
          user?.role == UserRole.superAdmin;
      if (isAdmin) {
        _selectedAdminTab = 'components';
      }
    }
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (!_api.isConfigured) return;
      if (!_isTeacher && !_isAdmin) return;
      if (_isTeacher) {
        _courses = await _api.getTeacherCourses();
        final semesters = _availableSemesters;
        if (semesters.isNotEmpty) {
          if (_selectedSemester == null ||
              !semesters.contains(_selectedSemester)) {
            _selectedSemester = semesters.first;
          }
          final semesterCourses = _coursesForSelectedSemester;
          if (semesterCourses.isNotEmpty) {
            final selectedExists = semesterCourses.any(
              (item) => item['id']?.toString() == _selectedCourseId,
            );
            if (!selectedExists) {
              _selectedCourseId = semesterCourses.first['id']?.toString();
            }
            await _loadCourseData();
          } else {
            _selectedCourseId = null;
            _assessments = [];
            _components = [];
          }
        }
      } else {
        final loaded = await Future.wait([
          _api.getAdminResults(),
          _api.getGradeScale(),
          _api.getPendingComponents(),
        ]);
        _results = loaded[0];
        _gradeScale = loaded[1];
        _pendingComponents = loaded[2];
      }
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<String> get _availableSemesters {
    final values = _courses
        .map((item) => (item['semester'] ?? '').toString().trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList();
    values.sort((a, b) {
      int number(String value) =>
          int.tryParse(RegExp(r'\d+').firstMatch(value)?.group(0) ?? '') ?? 0;
      return number(a).compareTo(number(b));
    });
    return values;
  }

  List<Map<String, dynamic>> get _coursesForSelectedSemester => _courses
      .where((item) =>
          (item['semester'] ?? '').toString().trim() == _selectedSemester)
      .toList();

  Future<void> _selectSemester(String? value) async {
    if (value == null || value == _selectedSemester) return;
    setState(() {
      _selectedSemester = value;
      _loading = true;
      _selectedCourseId = null;
      _assessments = [];
      _components = [];
    });
    try {
      final semesterCourses = _coursesForSelectedSemester;
      if (semesterCourses.isNotEmpty) {
        _selectedCourseId = semesterCourses.first['id']?.toString();
        await _loadCourseData();
      }
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadCourseData() async {
    final courseId = _selectedCourseId;
    if (courseId == null) return;
    final loaded = await Future.wait([
      _api.getAssessments(courseId),
      _api.getCourseComponents(courseId),
    ]);
    if (!mounted || _selectedCourseId != courseId) return;
    _assessments = loaded[0];
    _components = loaded[1];
  }

  Future<void> _selectCourse(String? value) async {
    if (value == null) return;
    setState(() {
      _selectedCourseId = value;
      _loading = true;
    });
    try {
      await _loadCourseData();
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _createAssessment() async {
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController(text: 'CT');
    final maxMarks = TextEditingController(text: '10');
    final weightage = TextEditingController(text: '10');
    final description = TextEditingController();
    final dueDate = TextEditingController();
    String type = 'quiz';
    final defaults = <String, Map<String, String>>{
      'attendance': {
        'label': 'Attendance',
        'title': 'Attendance',
        'max': '5',
        'weight': '5',
      },
      'quiz': {'label': 'CT', 'title': 'CT', 'max': '10', 'weight': '10'},
      'midterm': {
        'label': 'Midterm',
        'title': 'Midterm',
        'max': '30',
        'weight': '30',
      },
      'final': {
        'label': 'Final',
        'title': 'Final',
        'max': '40',
        'weight': '40'
      },
      'presentation': {
        'label': 'Presentation',
        'title': 'Presentation',
        'max': '5',
        'weight': '5',
      },
    };

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Create Assessment'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                  controller: title,
                  decoration:
                      const InputDecoration(labelText: 'Assessment title'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a title'
                      : null,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration:
                      const InputDecoration(labelText: 'Assessment type'),
                  items: defaults.entries
                      .map((entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value['label']!),
                          ))
                      .toList(),
                  onChanged: (value) => setDialogState(() {
                    type = value ?? 'quiz';
                    final preset = defaults[type]!;
                    title.text = preset['title']!;
                    maxMarks.text = preset['max']!;
                    weightage.text = preset['weight']!;
                  }),
                ),
                TextFormField(
                  controller: maxMarks,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Maximum marks'),
                  validator: (value) {
                    final number = double.tryParse(value ?? '');
                    return number == null || number <= 0 || number > 1000
                        ? 'Enter a value from 0 to 1000'
                        : null;
                  },
                ),
                TextFormField(
                  controller: weightage,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Weightage (%)'),
                  validator: (value) {
                    final number = double.tryParse(value ?? '');
                    return number == null || number <= 0 || number > 100
                        ? 'Enter a value from 0 to 100'
                        : null;
                  },
                ),
                TextFormField(
                  controller: dueDate,
                  decoration: const InputDecoration(
                    labelText: 'Due date (optional)',
                    hintText: 'YYYY-MM-DD',
                  ),
                ),
                TextFormField(
                  controller: description,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Description (optional)'),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Each component uses its canonical maximum and weight (Attendance 5, CT 10, Midterm 30, Final 40, Presentation 5). Assignment marks are managed from Assignments.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _working
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate() ||
                          _selectedCourseId == null) {
                        return;
                      }
                      setState(() => _working = true);
                      try {
                        await _api.createAssessment(
                          courseId: _selectedCourseId!,
                          title: title.text.trim(),
                          type: type,
                          maxMarks: double.parse(maxMarks.text.trim()),
                          weightage: double.parse(weightage.text.trim()),
                          description: description.text.trim(),
                          dueDate: dueDate.text.trim().isEmpty
                              ? null
                              : dueDate.text.trim(),
                        );
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                        await _loadCourseData();
                        if (mounted) setState(() {});
                        _showMessage('Assessment created.');
                      } catch (error) {
                        _showMessage(
                            error.toString().replaceFirst('Exception: ', ''));
                      } finally {
                        if (mounted) setState(() => _working = false);
                      }
                    },
              child: _working
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Create'),
            ),
          ],
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    title.dispose();
    maxMarks.dispose();
    weightage.dispose();
    description.dispose();
    dueDate.dispose();
  }

  Future<void> _enterMarks(Map<String, dynamic> assessment) async {
    if (assessment['type']?.toString().toLowerCase() == 'assignment') {
      _showMessage('Manage assignment marks from Assignments.');
      return;
    }
    if (_selectedCourseId == null) return;
    setState(() => _working = true);
    try {
      final roster = await _api.getCourseRoster(_selectedCourseId!);
      final existing =
          await _api.getAssessmentMarks(assessment['id'].toString());
      final byUid = {
        for (final item in existing) item['studentUid'].toString(): item
      };
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheetContext) => _MarksEntrySheet(
          assessment: assessment,
          students: roster,
          existingMarks: byUid,
          onSave: (student, status, marks, remarks) => _api.saveMark(
            assessmentId: assessment['id'].toString(),
            studentUid: student['studentUid'].toString(),
            markStatus: status,
            marks: marks,
            remarks: remarks,
          ),
        ),
      );
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _submitComponent(
    String componentKey,
    String componentTitle,
  ) async {
    if (_selectedCourseId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Submit $componentTitle?'),
        content: Text(
          'Every approved student in this course must have a valid mark for '
          '$componentTitle. The component will be sent to the Program '
          'Coordinator for review. Other components are unaffected.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Submit')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _working = true);
    try {
      if (componentKey == 'assignment') {
        await _api.syncCombinedAssignmentMarks(_selectedCourseId!);
      } else if (componentKey == 'attendance') {
        await _api.syncAttendanceMarks(_selectedCourseId!);
      }
      final submitted = await _api.submitComponent(
        courseId: _selectedCourseId!,
        componentKey: componentKey,
      );
      final count = (submitted['studentCount'] as num?)?.toInt() ?? 0;
      await _loadCourseData();
      if (mounted) setState(() {});
      _showMessage(
        '$componentTitle submitted for review ($count student(s)).',
      );
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _reloadPendingComponents() async {
    _pendingComponents = await _api.getPendingComponents();
    if (mounted) setState(() {});
  }

  Future<void> _reviewComponent(
    Map<String, dynamic> component,
    String decision,
  ) async {
    final courseId = component['courseId']?.toString() ?? '';
    final componentKey = component['componentKey']?.toString() ?? '';
    final componentTitle = component['title']?.toString() ?? componentKey;
    if (courseId.isEmpty || componentKey.isEmpty) return;

    String note = '';
    if (decision == 'return') {
      final controller = TextEditingController();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Return $componentTitle for revision'),
          content: TextField(
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason for revision',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Return')),
          ],
        ),
      );
      note = controller.text.trim();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      controller.dispose();
      if (confirmed != true) return;
    }

    setState(() => _working = true);
    try {
      await _api.reviewComponent(
        courseId: courseId,
        componentKey: componentKey,
        decision: decision,
        note: note,
      );
      await _reloadPendingComponents();
      _showMessage(
        decision == 'return'
            ? '$componentTitle returned to the teacher.'
            : '$componentTitle approved. It is ready to publish.',
      );
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _publishComponent(Map<String, dynamic> component) async {
    final courseId = component['courseId']?.toString() ?? '';
    final componentKey = component['componentKey']?.toString() ?? '';
    final componentTitle = component['title']?.toString() ?? componentKey;
    if (courseId.isEmpty || componentKey.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Publish $componentTitle?'),
        content: const Text(
          'This publishes the component for the whole course batch at once. '
          'Students will see it immediately. Published marks can only be '
          'changed through an approved revision.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Publish')),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _working = true);
    try {
      final result = await _api.publishComponent(
        courseId: courseId,
        componentKey: componentKey,
      );
      await _reloadPendingComponents();
      final published = (result['published'] as num?)?.toInt() ?? 0;
      final finalized = result['finalized'] == true;
      _showMessage(
        finalized
            ? '$componentTitle published ($published student(s)). All six components are published, so final course grades were generated.'
            : '$componentTitle published ($published student(s)).',
      );
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _showComponentStudents(Map<String, dynamic> component) async {
    final students = (component['students'] as List? ?? [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final title = component['title']?.toString() ?? 'Component';
    final maxMarks = (component['maxMarks'] as num?)?.toDouble() ?? 0;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$title marks'),
        content: SizedBox(
          width: 460,
          height: 420,
          child: students.isEmpty
              ? const Center(child: Text('No student marks submitted.'))
              : ListView.separated(
                  itemCount: students.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final student = students[index];
                    final marks = (student['marks'] as num?)?.toDouble() ?? 0;
                    final status =
                        student['markStatus']?.toString() ?? 'present';
                    return ListTile(
                      dense: true,
                      title: Text(
                        student['studentName']?.toString().isNotEmpty == true
                            ? student['studentName'].toString()
                            : (student['studentId']?.toString() ?? 'Student'),
                      ),
                      subtitle: Text(student['studentId']?.toString() ?? ''),
                      trailing: Text(
                        '${_formatComponentMark(marks)}/$maxMarks'
                        '${status == 'absent' ? ' (Absent)' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close')),
        ],
      ),
    );
  }

  String _formatComponentMark(double value) {
    return value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  }

  Widget _statusChip(String status) {
    final normalized = status.toLowerCase();
    late final Color background;
    late final Color foreground;
    late final String label;
    switch (normalized) {
      case 'pending_review':
        background = const Color(0xFFFFF7ED);
        foreground = const Color(0xFFC2410C);
        label = 'PENDING REVIEW';
        break;
      case 'approved':
        background = const Color(0xFFEFF6FF);
        foreground = const Color(0xFF1D4ED8);
        label = 'APPROVED';
        break;
      case 'published':
        background = const Color(0xFFDCFCE7);
        foreground = const Color(0xFF166534);
        label = 'PUBLISHED';
        break;
      case 'revision_required':
        background = const Color(0xFFFEF2F2);
        foreground = const Color(0xFFB91C1C);
        label = 'REVISION REQUIRED';
        break;
      default:
        background = const Color(0xFFF1F5F9);
        foreground = const Color(0xFF475569);
        label = 'DRAFT';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          color: foreground,
        ),
      ),
    );
  }

  Future<void> _editGradeScale() async {
    final rows = _gradeScale
        .map((item) => {
              'min': TextEditingController(text: item['min'].toString()),
              'letter': TextEditingController(text: item['letter'].toString()),
              'point': TextEditingController(text: item['point'].toString()),
            })
        .toList();
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Configure Grade Scale'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: rows
                    .map((row) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(children: [
                            Expanded(
                                child: TextField(
                                    controller: row['min'],
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                        labelText: 'Minimum %'))),
                            const SizedBox(width: 8),
                            Expanded(
                                child: TextField(
                                    controller: row['letter'],
                                    decoration: const InputDecoration(
                                        labelText: 'Grade'))),
                            const SizedBox(width: 8),
                            Expanded(
                                child: TextField(
                                    controller: row['point'],
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                        labelText: 'Point'))),
                          ]),
                        ))
                    .toList(),
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: _working
                  ? null
                  : () async {
                      final updated = <Map<String, dynamic>>[];
                      for (final row in rows) {
                        final min = double.tryParse(row['min']!.text.trim());
                        final point =
                            double.tryParse(row['point']!.text.trim());
                        final letter = row['letter']!.text.trim().toUpperCase();
                        if (min == null || point == null || letter.isEmpty) {
                          _showMessage('Complete every grade scale field.');
                          return;
                        }
                        updated.add(
                            {'min': min, 'letter': letter, 'point': point});
                      }
                      setState(() => _working = true);
                      try {
                        await _api.updateGradeScale(updated);
                        _gradeScale = updated;
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                        _showMessage('Grade scale updated.');
                      } catch (error) {
                        _showMessage(
                            error.toString().replaceFirst('Exception: ', ''));
                      } finally {
                        if (mounted) setState(() => _working = false);
                      }
                    },
              child: const Text('Save scale'),
            ),
          ],
        ),
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      for (final row in rows) {
        row['min']!.dispose();
        row['letter']!.dispose();
        row['point']!.dispose();
      }
    }
  }

  Future<void> _migrateLegacyResults() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Migrate existing published results?'),
        content: const Text(
            'Only older result documents that have a publishedAt timestamp and no workflow status will be marked as Published. No marks or grades will be changed.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Migrate')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _working = true);
    try {
      final count = await _api.migrateLegacyPublishedResults();
      _results = await _api.getAdminResults();
      if (mounted) setState(() {});
      _showMessage('$count legacy result(s) migrated.');
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _reviewResult(Map<String, dynamic> result, String action) async {
    setState(() => _working = true);
    try {
      final id = result['id'].toString();
      if (action == 'start') {
        await _api.startResultReview(id);
      } else {
        await _api.reviewResult(resultId: id, decision: action);
      }
      _results = await _api.getAdminResults();
      if (mounted) setState(() {});
      _showMessage(action == 'approve'
          ? 'Result approved.'
          : action == 'return'
              ? 'Result returned to Teacher.'
              : 'Review started.');
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _publishCourse(String courseId) async {
    setState(() => _working = true);
    try {
      final count = await _api.publishCourseResults(courseId);
      _results = await _api.getAdminResults();
      if (mounted) setState(() {});
      _showMessage('$count result(s) published to students.');
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _repairAttendanceMetadataFlow() async {
    if (!_isAdmin || _working) return;
    setState(() => _working = true);
    try {
      final courses = await _api.getTeacherCourses();
      if (!mounted) return;
      if (courses.isEmpty) {
        _showMessage('No courses available for metadata repair.');
        return;
      }
      String? selectedCourseId = courses.first['id']?.toString();
      final selected = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Repair Attendance Metadata'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Compares Attendance assessment metadata against the selected course (source of truth). Only metadata is repaired; marks and IDs are never changed.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCourseId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Course',
                      border: OutlineInputBorder(),
                    ),
                    items: courses.map((course) {
                      final id = course['id']?.toString() ?? '';
                      final label =
                          '${normalizeCourseCode((course['code'] ?? '').toString())} - ${course['title'] ?? ''} (${course['department'] ?? ''}, ${course['semester'] ?? ''})';
                      return DropdownMenuItem<String>(
                        value: id,
                        child: Text(label, overflow: TextOverflow.ellipsis),
                      );
                    }).toList(),
                    onChanged: (value) =>
                        setDialogState(() => selectedCourseId = value),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: selectedCourseId == null
                    ? null
                    : () => Navigator.pop(dialogContext, selectedCourseId),
                child: const Text('Check'),
              ),
            ],
          ),
        ),
      );
      if (selected == null || selected.isEmpty || !mounted) return;

      final preview = await _api.repairAttendanceAssessmentMetadata(
        courseId: selected,
        confirm: false,
      );
      if (!mounted) return;
      final needsRepair = preview['needsRepair'] == true;
      final changedFields = (preview['changedFields'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[];
      final current = Map<String, dynamic>.from(
        (preview['current'] as Map?) ?? const {},
      );
      final expected = Map<String, dynamic>.from(
        (preview['expected'] as Map?) ?? const {},
      );
      if (!needsRepair) {
        _showMessage(
          (preview['message'] ??
                  'Attendance assessment metadata already matches the course.')
              .toString(),
        );
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Confirm Metadata Repair'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Only the fields below will be updated. Assessment ID, marks, status, type, maxMarks, and weightage will NOT change.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  ...changedFields.map(
                    (field) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '$field:\n  current: ${current[field] ?? ''}\n  expected: ${expected[field] ?? ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ),
                  if ((preview['assessmentId'] ?? '').toString().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Assessment ID: ${preview['assessmentId']}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Repair metadata'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      final result = await _api.repairAttendanceAssessmentMetadata(
        courseId: selected,
        confirm: true,
      );
      if (!mounted) return;
      await _loadInitial();
      if (!mounted) return;
      final msg =
          (result['message'] ?? 'Attendance assessment metadata repaired.')
              .toString();
      final changed = (result['changedFields'] as List?)
              ?.map((e) => e.toString())
              .join(', ') ??
          '';
      _showMessage(changed.isEmpty ? msg : '$msg ($changed)');
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isTeacher ? 'Grade Management' : 'Result Review'),
        actions: [
          if (_isAdmin)
            IconButton(
              tooltip: 'Repair attendance metadata',
              onPressed:
                  _loading || _working ? null : _repairAttendanceMetadataFlow,
              icon: const Icon(Icons.build_circle_outlined),
            ),
          IconButton(
              onPressed: _loading || _working ? null : _loadInitial,
              icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _errorView()
              : !_api.isConfigured
                  ? _configurationView()
                  : _isTeacher
                      ? _teacherView()
                      : _isAdmin
                          ? _adminView(user?.role)
                          : const Center(
                              child: Text(
                                  'You are not authorized to access Result Review.')),
    );
  }

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off, size: 42),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _loadInitial, child: const Text('Retry')),
          ]),
        ),
      );

  Widget _configurationView() => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Grade API is not configured. Please check the app configuration.',
            textAlign: TextAlign.center,
          ),
        ),
      );

  Widget _teacherView() {
    if (_courses.isEmpty) {
      return const Center(
          child: Text('No courses are assigned to your account.'));
    }
    final semesterCourses = _coursesForSelectedSemester;
    if (semesterCourses.isEmpty) {
      return const Center(child: Text('No assigned courses in this semester.'));
    }
    final course = semesterCourses.firstWhere(
      (item) => item['id']?.toString() == _selectedCourseId,
      orElse: () => semesterCourses.first,
    );
    final totalWeight = _assessments.fold<double>(
      0,
      (sum, item) => sum + ((item['weightage'] as num?)?.toDouble() ?? 0),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          initialValue: _selectedSemester,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Select Semester',
            border: OutlineInputBorder(),
          ),
          items: _availableSemesters.map((semester) {
            return DropdownMenuItem<String>(
              value: semester,
              child: Text(semester),
            );
          }).toList(),
          onChanged: _working ? null : _selectSemester,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _selectedCourseId,
          isExpanded: true,
          decoration: const InputDecoration(
              labelText: 'Assigned course', border: OutlineInputBorder()),
          items: semesterCourses.map((item) {
            final id = item['id'].toString();
            return DropdownMenuItem(
                value: id,
                child: Text(
                    '${normalizeCourseCode((item['code'] ?? '').toString())} · ${item['title'] ?? ''}',
                    overflow: TextOverflow.ellipsis));
          }).toList(),
          onChanged: _working ? null : _selectCourse,
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            const Expanded(
              child: Text('Component Workflow',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ),
            Text(
              '${_components.where((item) => item['status'] == 'published').length}/6 published',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Submit each component independently. A component is reviewed and published on its own; the final course grade is generated only after all six components are published.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        ..._componentOrder.map(
          (key) => _buildTeacherComponentCard(
            _components.firstWhere(
              (item) => item['componentKey']?.toString() == key,
              orElse: () => {'componentKey': key, 'status': 'draft'},
            ),
            key,
          ),
        ),
        const SizedBox(height: 12),
        const Divider(),
        const SizedBox(height: 8),
        const Text('Assessment setup (legacy support)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text(
          'Use this section to create/manage underlying assessments used for mark entry. The component workflow above remains the primary submission/review path.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const Icon(Icons.pie_chart_outline, color: Colors.teal),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(
                        '${normalizeCourseCode((course['code'] ?? '').toString())} · ${course['title'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                        '${_assessments.length} assessments · ${totalWeight.toStringAsFixed(1)}% weightage',
                        style: const TextStyle(color: Colors.black54)),
                  ])),
              Text(
                  '${(100 - totalWeight).clamp(-999, 999).toStringAsFixed(1)}%\nremaining',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12,
                      color: (100 - totalWeight).abs() < 0.01
                          ? Colors.green
                          : Colors.deepOrange)),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
              onPressed: _working ? null : _createAssessment,
              icon: const Icon(Icons.add),
              label: const Text('Create Assessment')),
        ),
        const SizedBox(height: 8),
        const Text(
          'Attendance and Assignment marks are calculated automatically from their modules, then submitted through the component workflow above.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
      ],
    );
  }

  Widget _buildTeacherComponentCard(
    Map<String, dynamic> component,
    String componentKey,
  ) {
    final title =
        _componentTitles[componentKey] ?? component['title']?.toString() ?? '';
    final maxMarks = (component['maxMarks'] as num?)?.toDouble() ??
        _componentMaxMarks[componentKey] ??
        0;
    final status = component['status']?.toString() ?? 'draft';
    final studentCount = (component['studentCount'] as num?)?.toInt() ?? 0;
    final assessment =
        component['assessment'] is Map ? component['assessment'] as Map : null;
    final canEdit = status == 'draft' || status == 'revision_required';
    final reviewNote = component['reviewNote']?.toString() ?? '';

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  child: Icon(_componentIcon(componentKey), size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        'Max ${_formatComponentMark(maxMarks)} marks'
                        '${studentCount > 0 ? ' · $studentCount student(s)' : ''}',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
                _statusChip(status),
              ],
            ),
            if (status == 'revision_required' && reviewNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Revision note: $reviewNote',
                style: const TextStyle(fontSize: 11, color: Color(0xFFB91C1C)),
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (canEdit && componentKey == 'assignment') ...[
                  TextButton.icon(
                    onPressed: _working ? null : _syncAssignmentComponent,
                    icon: const Icon(Icons.sync, size: 18),
                    label: const Text('Sync marks'),
                  ),
                  TextButton.icon(
                    onPressed: _working ? null : _openAssignmentsForReview,
                    icon: const Icon(Icons.assignment_outlined, size: 18),
                    label: const Text('Review assignments'),
                  ),
                ] else if (canEdit && componentKey == 'attendance')
                  TextButton.icon(
                    onPressed: _working ? null : _syncAttendanceComponent,
                    icon: const Icon(Icons.sync, size: 18),
                    label: const Text('Sync marks'),
                  )
                else if (canEdit && assessment != null)
                  TextButton.icon(
                    onPressed: _working
                        ? null
                        : () => _enterMarks(
                              Map<String, dynamic>.from(assessment),
                            ),
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('Enter marks'),
                  ),
                if (canEdit)
                  FilledButton(
                    onPressed: _working
                        ? null
                        : () => _submitComponent(componentKey, title),
                    child: const Text('Submit'),
                  )
                else if (status == 'pending_review')
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Awaiting coordinator review',
                        style:
                            TextStyle(fontSize: 11, color: Color(0xFFC2410C))),
                  )
                else if (status == 'approved')
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Approved – awaiting publication',
                        style:
                            TextStyle(fontSize: 11, color: Color(0xFF1D4ED8))),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Published',
                        style:
                            TextStyle(fontSize: 11, color: Color(0xFF166534))),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _componentIcon(String key) {
    switch (key) {
      case 'attendance':
        return Icons.fact_check_outlined;
      case 'ct':
        return Icons.quiz_outlined;
      case 'midterm':
        return Icons.assignment_outlined;
      case 'final':
        return Icons.school_outlined;
      case 'assignment':
        return Icons.upload_file_outlined;
      case 'presentation':
        return Icons.slideshow_outlined;
      default:
        return Icons.book_outlined;
    }
  }

  Future<void> _syncAttendanceComponent() async {
    if (_selectedCourseId == null) return;
    setState(() => _working = true);
    try {
      final count = await _api.syncAttendanceMarks(_selectedCourseId!);
      await _loadCourseData();
      if (mounted) setState(() {});
      _showMessage('$count attendance mark(s) recalculated.');
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _syncAssignmentComponent() async {
    if (_selectedCourseId == null) return;
    setState(() => _working = true);
    try {
      await _api.syncCombinedAssignmentMarks(_selectedCourseId!);
      await _loadCourseData();
      if (mounted) setState(() {});
      _showMessage('Assignment marks recalculated from graded submissions.');
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _openAssignmentsForReview() async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      _showMessage('Please sign in again.');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AssignmentsScreen(currentUser: user),
      ),
    );
    if (!mounted) return;
    await _loadCourseData();
    if (mounted) setState(() {});
  }

  Widget _adminView(UserRole? role) {
    final filtered = _results.where((result) {
      final status = (result['status'] ?? 'draft').toString().toLowerCase();
      if (_selectedAdminTab == 'pending') {
        return status == 'submitted' ||
            status == 'under_review' ||
            status == 'approved';
      }
      if (_selectedAdminTab == 'publish') return status == 'published';
      return true;
    }).toList()
      ..sort((a, b) => (a['courseCode'] ?? '')
          .toString()
          .compareTo((b['courseCode'] ?? '').toString()));

    final publishedGroups = <String, List<Map<String, dynamic>>>{};
    if (_selectedAdminTab == 'publish') {
      for (final result in filtered) {
        final key = (result['courseId'] ?? result['courseCode'] ?? 'unknown')
            .toString();
        publishedGroups.putIfAbsent(key, () => []).add(result);
      }
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (role == UserRole.superAdmin)
          Card(
            child: ListTile(
              leading: const Icon(Icons.tune, color: Colors.teal),
              title: const Text('Grade Scale Configuration'),
              subtitle:
                  Text('${_gradeScale.length} grade bands · Super Admin only'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _working ? null : _editGradeScale,
            ),
          ),
        if (role == UserRole.superAdmin)
          Card(
            child: ListTile(
              leading: const Icon(Icons.history, color: Colors.blueGrey),
              title: const Text('Migrate Older Published Results'),
              subtitle: const Text(
                  'Keeps existing published records visible under the new security rules'),
              onTap: _working ? null : _migrateLegacyResults,
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text('Component Queue (${_pendingComponents.length})'),
              selected: _selectedAdminTab == 'components',
              onSelected: _working
                  ? null
                  : (_) {
                      setState(() => _selectedAdminTab = 'components');
                      _reloadPendingComponents();
                    },
            ),
            ChoiceChip(
              label: const Text('All Results'),
              selected: _selectedAdminTab == 'all',
              onSelected: _working
                  ? null
                  : (_) => setState(() => _selectedAdminTab = 'all'),
            ),
            ChoiceChip(
              label: const Text('Pending Results'),
              selected: _selectedAdminTab == 'pending',
              onSelected: _working
                  ? null
                  : (_) => setState(() => _selectedAdminTab = 'pending'),
            ),
            ChoiceChip(
              label: const Text('Published Groups'),
              selected: _selectedAdminTab == 'publish',
              onSelected: _working
                  ? null
                  : (_) => setState(() => _selectedAdminTab = 'publish'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          _selectedAdminTab == 'components'
              ? 'Component Review Queue'
              : _selectedAdminTab == 'pending'
                  ? 'Pending Result Submissions'
                  : _selectedAdminTab == 'publish'
                      ? 'Published Course Groups'
                      : 'All Course Results',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_selectedAdminTab == 'components')
          if (_pendingComponents.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No components are awaiting review or publication.',
                textAlign: TextAlign.center,
              ),
            )
          else
            ..._pendingComponents.map(_buildComponentReviewCard)
        else if (filtered.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No results found in this section.',
                textAlign: TextAlign.center),
          )
        else if (_selectedAdminTab == 'publish')
          ...publishedGroups.entries.expand((entry) {
            final rows = entry.value;
            final first = rows.first;
            return <Widget>[
              Card(
                color: Colors.teal.withValues(alpha: 0.06),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.folder_copy_outlined,
                          color: Colors.teal),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${normalizeCourseCode((first['courseCode'] ?? 'Course').toString())} · ${first['courseTitle'] ?? ''}',
                              softWrap: true,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${first['semester'] ?? ''} · ${rows.length} published student result(s)',
                              softWrap: true,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ...rows.map(_buildResultCard),
            ];
          })
        else
          ...filtered.map(_buildResultCard),
        const SizedBox(height: 12),
        Text(
          _selectedAdminTab == 'components'
              ? 'Showing ${_pendingComponents.length} component(s) · ${role?.nameString ?? 'Administrator'}'
              : 'Showing ${filtered.length} student result(s) · ${role?.nameString ?? 'Administrator'}',
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
      ],
    );
  }

  Widget _buildComponentReviewCard(Map<String, dynamic> component) {
    final status = component['status']?.toString() ?? 'draft';
    final componentKey = component['componentKey']?.toString() ?? '';
    final title =
        component['title']?.toString() ?? _componentTitles[componentKey] ?? '';
    final maxMarks = (component['maxMarks'] as num?)?.toDouble() ??
        _componentMaxMarks[componentKey] ??
        0;
    final studentCount = (component['studentCount'] as num?)?.toInt() ?? 0;
    final version = (component['version'] as num?)?.toInt() ?? 0;
    final reviewNote = component['reviewNote']?.toString() ?? '';
    final courseLabel =
        '${normalizeCourseCode((component['courseCode'] ?? '').toString())} · ${component['courseTitle'] ?? ''}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  child: Icon(_componentIcon(componentKey), size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$courseLabel · $title',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        '${component['semester'] ?? ''} · '
                        '${component['department'] ?? ''} · '
                        '$studentCount student(s) · v$version · '
                        'Max ${_formatComponentMark(maxMarks)}',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
                _statusChip(status),
              ],
            ),
            if (reviewNote.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Note: $reviewNote',
                  style:
                      const TextStyle(fontSize: 11, color: Color(0xFFB91C1C))),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed:
                      _working ? null : () => _showComponentStudents(component),
                  icon: const Icon(Icons.people_outline, size: 18),
                  label: const Text('View Students'),
                ),
                if (status == 'pending_review') ...[
                  TextButton(
                    onPressed: _working
                        ? null
                        : () => _reviewComponent(component, 'return'),
                    child: const Text('Return'),
                  ),
                  FilledButton(
                    onPressed: _working
                        ? null
                        : () => _reviewComponent(component, 'approve'),
                    child: const Text('Approve'),
                  ),
                ] else if (status == 'approved')
                  FilledButton.icon(
                    onPressed:
                        _working ? null : () => _publishComponent(component),
                    icon: const Icon(Icons.publish, size: 18),
                    label: const Text('Publish batch'),
                  )
                else
                  const Text('Awaiting teacher resubmission',
                      style: TextStyle(fontSize: 11, color: Color(0xFFB91C1C))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(Map<String, dynamic> result) {
    final status = (result['status'] ?? 'draft').toString();
    final courseId = (result['courseId'] ?? '').toString();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              '${result['studentName'] ?? result['studentId'] ?? 'Student'} · ${normalizeCourseCode((result['courseCode'] ?? '').toString())}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(
              '${result['semester'] ?? ''} · ${result['percentage'] ?? 0}% · ${result['letterGrade'] ?? ''} (${result['gradePoint'] ?? 0})'),
          const SizedBox(height: 6),
          Row(children: [
            Chip(label: Text(status.replaceAll('_', ' ').toUpperCase())),
            const Spacer(),
            if (status == 'submitted')
              TextButton(
                  onPressed:
                      _working ? null : () => _reviewResult(result, 'start'),
                  child: const Text('Start review')),
            if (status == 'under_review') ...[
              TextButton(
                  onPressed:
                      _working ? null : () => _reviewResult(result, 'return'),
                  child: const Text('Return')),
              FilledButton(
                  onPressed:
                      _working ? null : () => _reviewResult(result, 'approve'),
                  child: const Text('Approve')),
            ],
          ]),
          if (status == 'approved')
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _working ? null : () => _publishCourse(courseId),
                icon: const Icon(Icons.publish),
                label: const Text('Publish course results'),
              ),
            ),
        ]),
      ),
    );
  }
}

class _MarksEntrySheet extends StatefulWidget {
  const _MarksEntrySheet({
    required this.assessment,
    required this.students,
    required this.existingMarks,
    required this.onSave,
  });

  final Map<String, dynamic> assessment;
  final List<Map<String, dynamic>> students;
  final Map<String, Map<String, dynamic>> existingMarks;
  final Future<void> Function(Map<String, dynamic>, String, double?, String)
      onSave;

  @override
  State<_MarksEntrySheet> createState() => _MarksEntrySheetState();
}

class _MarksEntrySheetState extends State<_MarksEntrySheet> {
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, String> _statuses = {};
  final Map<String, TextEditingController> _remarks = {};
  final Set<String> _saving = {};
  double get _maxMarks =>
      (widget.assessment['maxMarks'] as num?)?.toDouble() ?? 0;

  @override
  void initState() {
    super.initState();
    for (final student in widget.students) {
      final uid = student['studentUid'].toString();
      final old = widget.existingMarks[uid];
      _controllers[uid] =
          TextEditingController(text: old?['marks']?.toString() ?? '');
      _remarks[uid] =
          TextEditingController(text: old?['remarks']?.toString() ?? '');
      _statuses[uid] = old?['markStatus']?.toString() ?? 'present';
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final controller in _remarks.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save(Map<String, dynamic> student) async {
    final uid = student['studentUid'].toString();
    final status = _statuses[uid] ?? 'present';
    final marks = status == 'present'
        ? double.tryParse(_controllers[uid]!.text.trim())
        : null;

    if (status == 'present' &&
        (marks == null || marks < 0 || marks > _maxMarks)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Marks must be between 0 and $_maxMarks.')),
      );
      return;
    }

    setState(() => _saving.add(uid));

    try {
      await widget.onSave(
        student,
        status,
        marks,
        _remarks[uid]!.text.trim(),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Marks saved.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.toString().replaceFirst('Exception: ', ''),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving.remove(uid));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      builder: (context, scrollController) => Column(children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(
                        widget.assessment['title']?.toString() ?? 'Marks entry',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                    Text(
                        'Maximum marks: $_maxMarks · ${widget.students.length} approved students'),
                  ])),
              IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close)),
            ])),
        const Divider(height: 1),
        Expanded(
          child: widget.students.isEmpty
              ? const Center(
                  child: Text('No approved students in this course.'))
              : ListView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.all(12),
                  itemCount: widget.students.length,
                  itemBuilder: (context, index) {
                    final student = widget.students[index];
                    final uid = student['studentUid'].toString();
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  '${student['studentName'] ?? 'Student'} · ${student['studentId'] ?? ''}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              Row(children: [
                                Expanded(
                                    child: TextField(
                                        controller: _controllers[uid],
                                        enabled: _statuses[uid] == 'present',
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: const InputDecoration(
                                            labelText: 'Marks',
                                            border: OutlineInputBorder(),
                                            isDense: true))),
                                const SizedBox(width: 10),
                                Expanded(
                                    child: DropdownButtonFormField<String>(
                                        isExpanded: true,
                                        initialValue: _statuses[uid],
                                        decoration: const InputDecoration(
                                            labelText: 'Status',
                                            border: OutlineInputBorder(),
                                            isDense: true),
                                        items: const [
                                          DropdownMenuItem(
                                              value: 'present',
                                              child: Text('Present')),
                                          DropdownMenuItem(
                                              value: 'absent',
                                              child: Text('Absent')),
                                          DropdownMenuItem(
                                              value: 'incomplete',
                                              child: Text('Incomplete'))
                                        ],
                                        onChanged: (value) => setState(() =>
                                            _statuses[uid] =
                                                value ?? 'present'))),
                              ]),
                              const SizedBox(height: 8),
                              TextField(
                                  controller: _remarks[uid],
                                  decoration: const InputDecoration(
                                      labelText: 'Remarks (optional)',
                                      isDense: true)),
                              Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                      onPressed: _saving.contains(uid)
                                          ? null
                                          : () => _save(student),
                                      icon: _saving.contains(uid)
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2))
                                          : const Icon(Icons.save),
                                      label: const Text('Save marks'))),
                            ]),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
