import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/services/r2_storage_service.dart';
import '../../core/utils/course_code.dart';
import '../../models/user_model.dart';
import '../../providers/campus_provider.dart';
import 'submission_review_screen.dart';

/// Professional assignment details page. It shows the complete assignment
/// information, the current student submission (including files and grading),
/// or the teacher's submission review entry point.
class AssignmentDetailsScreen extends StatefulWidget {
  final String assignmentId;
  final Map<String, dynamic> initialData;
  final UserModel currentUser;

  const AssignmentDetailsScreen({
    super.key,
    required this.assignmentId,
    required this.initialData,
    required this.currentUser,
  });

  @override
  State<AssignmentDetailsScreen> createState() =>
      _AssignmentDetailsScreenState();
}

class _PickedSubmission {
  final PlatformFile file;
  final String description;
  const _PickedSubmission({required this.file, required this.description});
}

class _AssignmentDetailsScreenState extends State<AssignmentDetailsScreen> {
  final _db = FirebaseFirestore.instance;
  bool _busy = false;
  bool _opening = false;

  bool get _isStudent =>
      widget.currentUser.role == UserRole.student ||
      widget.currentUser.role == UserRole.cr;

  bool get _isTeacher => widget.currentUser.role == UserRole.teacher;

  bool _canManage(Map<String, dynamic> data) {
    if (!_isTeacher) return false;
    final teacherUid = (data['teacherUid'] ?? '').toString();
    final createdBy = (data['createdBy'] ?? '').toString();
    return teacherUid == widget.currentUser.uid ||
        createdBy == widget.currentUser.uid;
  }

  bool _isExpired(Map<String, dynamic> data) {
    final dueAt = data['dueAt'];
    if (dueAt is Timestamp) {
      return DateTime.now().isAfter(dueAt.toDate());
    }
    return false;
  }

  String _formatDate(dynamic value) {
    DateTime? date;
    if (value is Timestamp) {
      date = value.toDate();
    } else if (value is DateTime) {
      date = value;
    } else if (value is String) {
      date = DateTime.tryParse(value);
    }
    if (date == null) return 'Not set';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final local = date.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${local.day.toString().padLeft(2, '0')} '
        '${months[local.month - 1]} ${local.year} · '
        '$hour:${local.minute.toString().padLeft(2, '0')} $period';
  }

  Future<void> _openFile(Map<String, dynamic> submission) async {
    final path = (submission['storagePath'] ?? '').toString();
    if (path.trim().isEmpty) {
      _message('Submission file path is missing.', error: true);
      return;
    }
    setState(() => _opening = true);
    try {
      final bytes = await R2StorageService.instance.downloadFile(path);
      final directory = await getTemporaryDirectory();
      final rawName = (submission['fileName'] ?? 'submission').toString();
      final safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File('${directory.path}/$safeName');
      await file.writeAsBytes(bytes, flush: true);
      await OpenFilex.open(file.path);
    } catch (error) {
      if (mounted) _message('Could not open submission: $error', error: true);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _submitAssignment(Map<String, dynamic> assignment) async {
    if (_busy) return;
    if (_isExpired(assignment)) {
      _message('The submission deadline has passed.', error: true);
      return;
    }

    final existing = await _db
        .collection('submissions')
        .doc('${widget.assignmentId}_${widget.currentUser.uid}')
        .get();
    final existingData = existing.data();
    if (existingData?['status'] == 'graded') {
      _message('This submission has already been graded.', error: true);
      return;
    }

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final descriptionController = TextEditingController(
      text: (existingData?['description'] ?? '').toString(),
    );
    PlatformFile? selected;
    bool picking = false;
    final _PickedSubmission? picked = await showDialog<_PickedSubmission?>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return AlertDialog(
            title: const Text('Submit Assignment'),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Allowed: PDF, DOC/DOCX, PPT/PPTX, ZIP, JPG/PNG/WEBP. Max 25 MB.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      if (picking) return;
                      setDialogState(() => picking = true);
                      FilePicker.pickFile(
                        type: FileType.custom,
                        allowedExtensions: const [
                          'pdf',
                          'doc',
                          'docx',
                          'ppt',
                          'pptx',
                          'zip',
                          'jpg',
                          'jpeg',
                          'png',
                          'webp',
                        ],
                      ).then((result) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() {
                          picking = false;
                          if (result != null) selected = result;
                        });
                      }).catchError((_) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => picking = false);
                      });
                    },
                    icon: const Icon(Icons.attach_file),
                    label: Text(picking
                        ? 'Picking...'
                        : (selected == null ? 'Choose file' : 'Change file')),
                  ),
                  if (selected != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      selected!.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      _formatBytes(selected!.lengthSync() ?? 0),
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: descriptionController,
                    maxLines: 3,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                      hintText: 'Add a short note for your teacher',
                      border: OutlineInputBorder(),
                    ),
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
                onPressed: selected == null
                    ? null
                    : () => Navigator.pop(
                          dialogContext,
                          _PickedSubmission(
                            file: selected!,
                            description: descriptionController.text.trim(),
                          ),
                        ),
                child: const Text('Submit'),
              ),
            ],
          );
        },
      ),
    );
    if (picked == null) {
      descriptionController.dispose();
      return;
    }
    final file = picked.file;
    final description = picked.description;
    descriptionController.dispose();

    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (error) {
      messenger.showSnackBar(SnackBar(
          content: Text('Could not read the selected file: $error'),
          backgroundColor: Colors.red));
      return;
    }
    if (bytes.isEmpty) {
      messenger.showSnackBar(const SnackBar(
          content: Text('The selected file is empty.'),
          backgroundColor: Colors.red));
      return;
    }
    if (bytes.length > 25 * 1024 * 1024) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Maximum submission size is 25 MB.'),
          backgroundColor: Colors.red));
      return;
    }
    final extension =
        (file.extension ?? file.name.split('.').last).toLowerCase();
    const allowed = {
      'pdf',
      'doc',
      'docx',
      'ppt',
      'pptx',
      'zip',
      'jpg',
      'jpeg',
      'png',
      'webp'
    };
    if (!allowed.contains(extension)) {
      messenger.showSnackBar(const SnackBar(
          content: Text(
              'Unsupported file type. Allowed: PDF, DOC/DOCX, PPT/PPTX, ZIP, JPG/PNG/WEBP.'),
          backgroundColor: Colors.red));
      return;
    }

    if (!mounted) return;
    setState(() => _busy = true);
    String? storagePath;
    try {
      storagePath = await R2StorageService.instance.uploadSubmission(
        assignmentId: widget.assignmentId,
        studentId: widget.currentUser.studentId,
        department: widget.currentUser.department,
        fileName: file.name,
        fileBytes: bytes,
      );

      // Re-check the deadline after the upload: server-side Firestore rules
      // also enforce dueAt > request.time, but this gives a clear message.
      if (_isExpired(assignment)) {
        try {
          await R2StorageService.instance.deleteFile(storagePath);
        } catch (_) {}
        _message(
          'The submission deadline passed before the upload finished.',
          error: true,
        );
        return;
      }

      await _db
          .collection('submissions')
          .doc('${widget.assignmentId}_${widget.currentUser.uid}')
          .set({
        'assignmentId': widget.assignmentId,
        'courseId': assignment['courseId'],
        'courseCode': assignment['courseCode'],
        'courseTitle': assignment['courseTitle'],
        'userId': widget.currentUser.uid,
        'studentId': widget.currentUser.studentId,
        'studentName': widget.currentUser.name,
        'studentUid': widget.currentUser.uid,
        'department': (assignment['department'] ?? '').toString(),
        'semester': (assignment['semester'] ?? '').toString(),
        'fileName': file.name,
        'fileType': extension,
        'fileSize': bytes.length,
        'description': description,
        'fileUrl': '',
        'storagePath': storagePath,
        'r2ObjectKey': storagePath,
        'submittedAt': FieldValue.serverTimestamp(),
        'status': 'submitted',
      }, SetOptions(merge: true));

      // Idempotent notifications. Deterministic keys prevent duplicates.
      final teacherUid = (assignment['teacherUid'] ?? '').toString();
      final campus = mounted ? context.read<CampusProvider>() : null;
      if (campus != null &&
          teacherUid.isNotEmpty &&
          teacherUid != widget.currentUser.uid) {
        try {
          await campus.createUserNotification(
            recipientUid: teacherUid,
            key: 'submission_${widget.assignmentId}_${widget.currentUser.uid}',
            title: 'Submission Done',
            body: '${widget.currentUser.name} submitted '
                '"${assignment['title'] ?? 'Assignment'}" '
                '(${assignment['courseCode'] ?? ''}) · ${file.name}',
            type: 'assignment',
            data: {
              'assignmentId': widget.assignmentId,
              'courseId': (assignment['courseId'] ?? '').toString(),
              'studentUid': widget.currentUser.uid,
            },
          );
        } catch (error) {
          debugPrint('Submission teacher notification failed: $error');
        }
      }
      if (campus != null && mounted) {
        try {
          await campus.createUserNotification(
            recipientUid: widget.currentUser.uid,
            key:
                'submission_self_${widget.assignmentId}_${widget.currentUser.uid}',
            title: 'Submission Received',
            body:
                'Your submission for "${assignment['title'] ?? 'Assignment'}" '
                '(${assignment['courseCode'] ?? ''}) was uploaded successfully.',
            type: 'assignment',
            data: {
              'assignmentId': widget.assignmentId,
              'courseId': (assignment['courseId'] ?? '').toString(),
              'status': 'submitted',
            },
          );
        } catch (error) {
          debugPrint('Submission self notification failed: $error');
        }
      }

      if (mounted) {
        _message('Assignment submitted successfully. Status: Submitted.');
      }
    } catch (error) {
      // If file reached R2 but metadata save failed, remove the orphan upload.
      if (storagePath != null) {
        try {
          await R2StorageService.instance.deleteFile(storagePath);
        } catch (_) {}
      }
      if (mounted) {
        _message(
          storagePath != null
              ? 'Upload could not be finalized. The uploaded file was cleaned up. Please try again: $error'
              : 'Submission failed: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editAssignment(Map<String, dynamic> data) async {
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController(
      text: (data['title'] ?? '').toString(),
    );
    final description = TextEditingController(
      text: (data['description'] ?? '').toString(),
    );
    final due = TextEditingController(
      text: _formatDateInput(data['dueAt']),
    );
    final maxMarks = TextEditingController(
      text: (data['maxMarks'] ?? 100).toString(),
    );
    bool saving = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Edit Assignment'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: title,
                        decoration: const InputDecoration(labelText: 'Title'),
                        validator: _required,
                      ),
                      TextFormField(
                        controller: description,
                        maxLines: 3,
                        decoration:
                            const InputDecoration(labelText: 'Instructions'),
                        validator: _required,
                      ),
                      TextFormField(
                        controller: due,
                        decoration: const InputDecoration(
                          labelText: 'Due date (YYYY-MM-DD)',
                        ),
                        validator: _validateDate,
                      ),
                      TextFormField(
                        controller: maxMarks,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Maximum marks',
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(value ?? '');
                          if (parsed == null || parsed <= 0 || parsed > 1000) {
                            return 'Enter a value from 1 to 1000';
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
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() => saving = true);
                        try {
                          final date = DateTime.parse(due.text.trim());
                          final dueDate = DateTime(
                            date.year,
                            date.month,
                            date.day,
                            23,
                            59,
                            59,
                            999,
                          );
                          await _db
                              .collection('assignments')
                              .doc(widget.assignmentId)
                              .update({
                            'title': title.text.trim(),
                            'description': description.text.trim(),
                            'maxMarks': double.parse(maxMarks.text.trim()),
                            'dueAt': Timestamp.fromDate(dueDate),
                            'updatedAt': FieldValue.serverTimestamp(),
                          });
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          if (mounted) _message('Assignment updated.');
                        } catch (error) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() => saving = false);
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content:
                                  Text('Could not update assignment: $error'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save changes'),
              ),
            ],
          ),
        ),
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      title.dispose();
      description.dispose();
      due.dispose();
      maxMarks.dispose();
    }
  }

  Future<void> _deleteAssignment(Map<String, dynamic> data) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete assignment?'),
        content: Text(
          '"${data['title'] ?? 'Assignment'}" and its review page will be '
          'removed. Submitted files are retained for auditing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _db.collection('assignments').doc(widget.assignmentId).delete();
      if (!mounted) return;
      _message('Assignment deleted.');
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) _message('Could not delete assignment: $error', error: true);
    }
  }

  String _formatDateInput(dynamic value) {
    if (value is Timestamp) {
      final date = value.toDate();
      return '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';
    }
    return '';
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  String? _validateDate(String? value) {
    if (value == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value.trim())) {
      return 'Use YYYY-MM-DD';
    }
    final date = DateTime.tryParse(value.trim());
    if (date == null) return 'Enter a valid date';
    return null;
  }

  void _message(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : null,
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream:
          _db.collection('assignments').doc(widget.assignmentId).snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? widget.initialData;
        final expired = _isExpired(data);
        final canManage = _canManage(data);

        return Scaffold(
          backgroundColor: const Color(0xFFF5FAF7),
          appBar: AppBar(
            title: const Text('Assignment Details'),
            actions: [
              if (canManage)
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'edit') {
                      _editAssignment(data);
                    } else if (value == 'delete') {
                      _deleteAssignment(data);
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'edit',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Edit assignment'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.delete_outline,
                          color: Colors.red,
                        ),
                        title: Text(
                          'Delete assignment',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _headerCard(data, expired),
              const SizedBox(height: 14),
              _infoCard(data, expired),
              if (_isStudent) ...[
                const SizedBox(height: 14),
                _studentSubmissionCard(data, expired),
              ],
              if (canManage) ...[
                const SizedBox(height: 14),
                _teacherActionsCard(data),
              ],
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  Widget _headerCard(Map<String, dynamic> data, bool expired) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF173B70), Color(0xFF2563A6)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  normalizeCourseCode(
                      (data['courseCode'] ?? 'Course').toString()),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: expired
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF10B981),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  expired ? 'EXPIRED' : 'ACTIVE',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            (data['title'] ?? 'Assignment').toString(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            (data['courseTitle'] ?? '').toString(),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoCard(Map<String, dynamic> data, bool expired) {
    final teacher =
        (data['createdByName'] ?? data['teacher'] ?? '').toString().trim();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Assignment Information',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 12),
          _infoRow(
              'Course',
              '${normalizeCourseCode((data['courseCode'] ?? '').toString())} · '
                  '${data['courseTitle'] ?? ''}'),
          _infoRow('Department', (data['department'] ?? '').toString()),
          _infoRow('Semester', (data['semester'] ?? '').toString()),
          if (teacher.isNotEmpty) _infoRow('Teacher', teacher),
          _infoRow(
            'Maximum Marks',
            '${data['maxMarks'] ?? 100}',
          ),
          _infoRow('Published', _formatDate(data['createdAt'])),
          _infoRow(
            'Deadline',
            _formatDate(data['dueAt']),
            valueColor:
                expired ? const Color(0xFFDC2626) : const Color(0xFF334155),
          ),
          const Divider(height: 24),
          const Text(
            'Instructions',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            (data['description'] ?? 'No instructions provided.').toString(),
            style: const TextStyle(
              fontSize: 13,
              height: 1.55,
              color: Color(0xFF475569),
            ),
          ),
        ],
      ),
    );
  }

  Widget _studentSubmissionCard(
    Map<String, dynamic> data,
    bool expired,
  ) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _db
          .collection('submissions')
          .doc('${widget.assignmentId}_${widget.currentUser.uid}')
          .snapshots(),
      builder: (context, snapshot) {
        final submission = snapshot.data?.data();
        final status = (submission?['status'] ?? '').toString();
        final graded = status == 'graded';
        final submitted = status == 'submitted' || graded;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 8,
                children: [
                  const Icon(
                    Icons.cloud_upload_outlined,
                    size: 18,
                    color: Color(0xFF2563A6),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Your Submission',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(width: 8),
                  if (submitted)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: graded
                            ? const Color(0xFFDCFCE7)
                            : const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        graded ? 'GRADED' : 'SUBMITTED',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: graded
                              ? const Color(0xFF166534)
                              : const Color(0xFF1D4ED8),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (!submitted)
                Text(
                  expired
                      ? 'The deadline has passed and no submission was '
                          'received.'
                      : 'No file submitted yet. Upload a PDF, DOC, PPT or ZIP '
                          'file before the deadline.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: expired
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF64748B),
                  ),
                )
              else ...[
                _infoRow('File', (submission?['fileName'] ?? '').toString()),
                _infoRow(
                  'Submitted',
                  _formatDate(submission?['submittedAt']),
                ),
                if (graded) ...[
                  _infoRow(
                    'Marks',
                    '${submission?['marks'] ?? '-'} / '
                        '${data['maxMarks'] ?? 100}',
                  ),
                  if ((submission?['feedback'] ?? '')
                      .toString()
                      .trim()
                      .isNotEmpty)
                    _infoRow(
                      'Feedback',
                      submission?['feedback'].toString() ?? '',
                    ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _opening ? null : () => _openFile(submission!),
                      icon: _opening
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.visibility_outlined, size: 18),
                      label: const Text('Preview / Download'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _busy || graded || expired
                      ? null
                      : () => _submitAssignment(data),
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.upload_file),
                  label: Text(
                    _busy
                        ? 'Uploading...'
                        : graded
                            ? 'Graded — submission locked'
                            : expired
                                ? 'Deadline Expired'
                                : submitted
                                    ? 'Resubmit Assignment'
                                    : 'Submit Assignment',
                  ),
                ),
              ),
              if (!graded && !expired && submitted)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'You can replace your submission any time before the '
                    'deadline. The previous file is kept in storage for '
                    'auditing.',
                    style: TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                      height: 1.4,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _teacherActionsCard(Map<String, dynamic> data) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Teacher Actions',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 8),
          const Text(
            'Review student submissions, award marks and send feedback. '
            'Combined assignment results are synced automatically.',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SubmissionReviewScreen(
                    assignmentId: widget.assignmentId,
                    courseId: (data['courseId'] ?? '').toString(),
                    assignmentTitle: (data['title'] ?? 'Assignment').toString(),
                    maxMarks: (data['maxMarks'] as num?)?.toDouble() ?? 100,
                    department: (data['department'] ?? '').toString(),
                    currentUser: widget.currentUser,
                    dueAt: data['dueAt'] is Timestamp
                        ? (data['dueAt'] as Timestamp).toDate()
                        : (data['dueAt'] is DateTime
                            ? data['dueAt'] as DateTime
                            : null),
                  ),
                ),
              ),
              icon: const Icon(Icons.rate_review_outlined),
              label: const Text('Review Submissions'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(
    String label,
    String value, {
    Color valueColor = const Color(0xFF334155),
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          const SizedBox(height: 3),
          SizedBox(
            width: double.infinity,
            child: Text(
              value.trim().isEmpty ? '—' : value,
              softWrap: true,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                  height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
