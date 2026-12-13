import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/services/r2_storage_service.dart';
import '../../core/services/grade_api_service.dart';
import '../../models/user_model.dart';

class SubmissionReviewScreen extends StatelessWidget {
  const SubmissionReviewScreen({
    super.key,
    required this.assignmentId,
    required this.courseId,
    required this.assignmentTitle,
    required this.maxMarks,
    required this.department,
    required this.currentUser,
    this.dueAt,
  });

  final String assignmentId;
  final String courseId;
  final String assignmentTitle;
  final double maxMarks;
  final String department;
  final UserModel currentUser;
  final DateTime? dueAt;

  bool get _deadlinePassed {
    final due = dueAt;
    if (due == null) return false;
    return DateTime.now().isAfter(due);
  }

  @override
  Widget build(BuildContext context) {
    Query<Map<String, dynamic>> query = FirebaseFirestore.instance
        .collection('submissions')
        .where('assignmentId', isEqualTo: assignmentId);
    if (department.isNotEmpty) {
      query = query.where('department', isEqualTo: department);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Review Submissions')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: query.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Could not load submissions: ${snapshot.error}'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snapshot.data!.docs.toList()
            ..sort((a, b) {
              final at = a.data()['submittedAt'] as Timestamp?;
              final bt = b.data()['submittedAt'] as Timestamp?;
              return (bt?.millisecondsSinceEpoch ?? 0)
                  .compareTo(at?.millisecondsSinceEpoch ?? 0);
            });
          final submittedUids = docs
              .map((d) => (d.data()['userId'] ?? d.data()['studentUid'] ?? '')
                  .toString())
              .where((e) => e.isNotEmpty)
              .toSet();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(assignmentTitle,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text('Maximum marks: ${maxMarks.toStringAsFixed(0)}'),
              if (dueAt != null) ...[
                const SizedBox(height: 2),
                Text(
                  _deadlinePassed
                      ? 'Deadline passed'
                      : 'Deadline: ${dueAt!.toLocal()}',
                  style: TextStyle(
                    fontSize: 12,
                    color: _deadlinePassed
                        ? const Color(0xFFB91C1C)
                        : const Color(0xFF64748B),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (docs.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('No student submissions yet.'),
                ),
              ...docs.map((doc) => _SubmissionCard(
                    key: ValueKey(doc.id),
                    submissionId: doc.id,
                    courseId: courseId,
                    data: doc.data(),
                    maxMarks: maxMarks,
                    gradedBy: currentUser.uid,
                    canGrade: currentUser.role == UserRole.teacher,
                  )),
              if (currentUser.role == UserRole.teacher)
                _MissingSubmissionsSection(
                  assignmentId: assignmentId,
                  courseId: courseId,
                  submittedStudentUids: submittedUids,
                  deadlinePassed: _deadlinePassed,
                  canManage: currentUser.role == UserRole.teacher,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SubmissionCard extends StatefulWidget {
  const _SubmissionCard({
    super.key,
    required this.submissionId,
    required this.courseId,
    required this.data,
    required this.maxMarks,
    required this.gradedBy,
    required this.canGrade,
  });

  final String submissionId;
  final String courseId;
  final Map<String, dynamic> data;
  final double maxMarks;
  final String gradedBy;
  final bool canGrade;

  @override
  State<_SubmissionCard> createState() => _SubmissionCardState();
}

class _SubmissionCardState extends State<_SubmissionCard> {
  late final TextEditingController _marksController;
  late final TextEditingController _feedbackController;
  bool _saving = false;
  bool _opening = false;
  String _savedMarks = '';
  String _savedFeedback = '';
  bool _savedConfirmed = false;

  @override
  void initState() {
    super.initState();
    _marksController = TextEditingController(
      text: widget.data['marks']?.toString() ?? '',
    );
    _feedbackController = TextEditingController(
      text: (widget.data['feedback'] ?? '').toString(),
    );
    _syncSavedStateFromData(widget.data);
    _marksController.addListener(_onChanged);
    _feedbackController.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _syncSavedStateFromData(Map<String, dynamic> data) {
    final marks = data['marks'];
    final feedback = (data['feedback'] ?? '').toString();
    final hasSaved = data['gradedAt'] != null ||
        data['marksSavedAt'] != null ||
        data['status'] == 'graded';
    _savedConfirmed = hasSaved && marks != null;
    _savedMarks = marks?.toString() ?? '';
    _savedFeedback = feedback;
  }

  @override
  void didUpdateWidget(covariant _SubmissionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _syncSavedStateFromData(widget.data);
      // If there are no local unsaved edits, keep controllers in sync with server.
      final localMarks = _marksController.text.trim();
      final localFeedback = _feedbackController.text.trim();
      final localDirty =
          localMarks != (_savedMarks) || localFeedback != (_savedFeedback);
      if (!localDirty) {
        _marksController.text = _savedMarks;
        _feedbackController.text = _savedFeedback;
      }
    }
  }

  @override
  void dispose() {
    _marksController.removeListener(_onChanged);
    _feedbackController.removeListener(_onChanged);
    _marksController.dispose();
    _feedbackController.dispose();
    super.dispose();
  }

  bool get _isDirty {
    return _marksController.text.trim() != _savedMarks.trim() ||
        _feedbackController.text.trim() != _savedFeedback.trim();
  }

  bool get _canSave => !_saving && _isDirty;

  Future<void> _openSubmission() async {
    final path = (widget.data['storagePath'] ?? '').toString();
    if (path.isEmpty) {
      _message('Submission file path is missing.', error: true);
      return;
    }
    setState(() => _opening = true);
    try {
      final bytes = await R2StorageService.instance.downloadFile(path);
      final directory = await getTemporaryDirectory();
      final rawName = (widget.data['fileName'] ?? 'submission').toString();
      final safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File('${directory.path}/$safeName');
      await file.writeAsBytes(bytes, flush: true);
      await OpenFilex.open(file.path);
    } catch (error) {
      _message('Could not open submission: $error', error: true);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _saveGrade() async {
    final marks = double.tryParse(_marksController.text.trim());
    if (marks == null || marks < 0 || marks > widget.maxMarks) {
      _message('Marks must be between 0 and ${widget.maxMarks}.', error: true);
      return;
    }
    if (!_isDirty) return;
    setState(() => _saving = true);
    final feedback = _feedbackController.text.trim();
    try {
      final db = FirebaseFirestore.instance;
      // Persist marks through the existing grading workflow (Firestore), but only
      // flip the teacher-save UI state after confirmed successful persistence.
      await db.collection('submissions').doc(widget.submissionId).update({
        'marks': marks,
        'feedback': feedback,
        'gradedBy': widget.gradedBy,
        'gradedAt': FieldValue.serverTimestamp(),
        'status': 'graded',
      });

      // Confirm persistence by reading back the saved document.
      final saved =
          await db.collection('submissions').doc(widget.submissionId).get();
      final savedData = saved.data();
      final savedMarks = (savedData?['marks'] as num?)?.toDouble();
      final savedStatus = (savedData?['status'] ?? '').toString();
      if (savedMarks == null ||
          (savedMarks - marks).abs() > 0.001 ||
          savedStatus != 'graded') {
        throw Exception('Save could not be confirmed. Please try again.');
      }

      if (!mounted) return;
      setState(() {
        _savedMarks = marks.toString();
        _savedFeedback = feedback;
        _savedConfirmed = true;
      });

      // Best-effort sync (does not affect the saved-mark state).
      try {
        await GradeApiService().syncCombinedAssignmentMarks(widget.courseId);
        if (mounted) {
          _message('Marks saved. Combined assignment results synced.');
        }
      } catch (syncError) {
        if (mounted) {
          _message(
            'Marks saved, but result sync failed. Tap Sync marks in Grade Management to retry. $syncError',
            error: true,
          );
        }
      }
    } catch (error) {
      if (mounted) _message('Could not save marks: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String value, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value),
        backgroundColor: error ? Colors.red : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final graded = widget.data['status'] == 'graded';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text((widget.data['studentName'] ?? 'Student').toString(),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('Student ID: ${widget.data['studentId'] ?? ''}'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text((widget.data['fileName'] ?? 'Submission file')
                      .toString()),
                ),
                TextButton.icon(
                  onPressed: _opening ? null : _openSubmission,
                  icon: _opening
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.open_in_new),
                  label: const Text('Open file'),
                ),
              ],
            ),
            if (graded) ...[
              Text(
                  'Current marks: ${widget.data['marks'] ?? '-'} / ${widget.maxMarks}'),
              if ((widget.data['feedback'] ?? '').toString().isNotEmpty)
                Text('Feedback: ${widget.data['feedback']}'),
            ],
            if (widget.canGrade) ...[
              const Divider(height: 22),
              TextField(
                controller: _marksController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Marks (maximum ${widget.maxMarks})',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _feedbackController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Feedback (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _canSave ? _saveGrade : null,
                  icon: _saving
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(_savedConfirmed && !_isDirty
                          ? Icons.check_circle
                          : Icons.save_outlined),
                  label: Text(
                    _saving
                        ? 'Saving...'
                        : (_savedConfirmed && !_isDirty
                            ? 'Submitted'
                            : 'Save Marks'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MissingSubmissionsSection extends StatefulWidget {
  const _MissingSubmissionsSection({
    required this.assignmentId,
    required this.courseId,
    required this.submittedStudentUids,
    required this.deadlinePassed,
    required this.canManage,
  });

  final String assignmentId;
  final String courseId;
  final Set<String> submittedStudentUids;
  final bool deadlinePassed;
  final bool canManage;

  @override
  State<_MissingSubmissionsSection> createState() =>
      _MissingSubmissionsSectionState();
}

class _MissingSubmissionsSectionState
    extends State<_MissingSubmissionsSection> {
  late Future<_MissingData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_MissingData> _load() async {
    final api = GradeApiService();
    final roster = await api.getCourseRoster(widget.courseId);
    final resolutions =
        await api.getMissingAssignmentResolutions(widget.assignmentId);
    return _MissingData(roster: roster, resolutions: resolutions);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.deadlinePassed) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          'Missing submissions can only be resolved after the deadline passes.',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
      );
    }
    return FutureBuilder<_MissingData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
                'Could not load missing-submission status: ${snap.error}',
                style: const TextStyle(color: Colors.red, fontSize: 12)),
          );
        }
        final data = snap.data!;
        final resByUid = <String, Map<String, dynamic>>{
          for (final r in data.resolutions)
            (r['studentUid'] ?? '').toString(): r,
        };
        final missing = data.roster.where((s) {
          final uid = (s['studentUid'] ?? s['uid'] ?? '').toString();
          return uid.isNotEmpty && !widget.submittedStudentUids.contains(uid);
        }).toList();
        if (missing.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            const Divider(),
            const SizedBox(height: 8),
            Text('Missing Submissions',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text(
              'Deadline has passed. These students did not submit. You may explicitly mark a missing submission as 0 with a reason (no automatic zero).',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 10),
            ...missing.map((s) {
              final uid = (s['studentUid'] ?? s['uid'] ?? '').toString();
              final resolution = resByUid[uid];
              return _MissingSubmissionCard(
                key: ValueKey('missing_$uid'),
                assignmentId: widget.assignmentId,
                courseId: widget.courseId,
                studentUid: uid,
                studentName:
                    (s['studentName'] ?? s['name'] ?? 'Student').toString(),
                studentId: (s['studentId'] ?? '').toString(),
                resolution: resolution,
                canManage: widget.canManage,
                onResolved: _reload,
              );
            }),
          ],
        );
      },
    );
  }
}

class _MissingData {
  final List<Map<String, dynamic>> roster;
  final List<Map<String, dynamic>> resolutions;
  const _MissingData({required this.roster, required this.resolutions});
}

class _MissingSubmissionCard extends StatefulWidget {
  const _MissingSubmissionCard({
    super.key,
    required this.assignmentId,
    required this.courseId,
    required this.studentUid,
    required this.studentName,
    required this.studentId,
    required this.resolution,
    required this.canManage,
    required this.onResolved,
  });

  final String assignmentId;
  final String courseId;
  final String studentUid;
  final String studentName;
  final String studentId;
  final Map<String, dynamic>? resolution;
  final bool canManage;
  final VoidCallback onResolved;

  @override
  State<_MissingSubmissionCard> createState() => _MissingSubmissionCardState();
}

class _MissingSubmissionCardState extends State<_MissingSubmissionCard> {
  bool _working = false;

  String _displayReason() {
    final resolution = widget.resolution ?? const <String, dynamic>{};

    for (final key in const [
      'reason',
      'resolutionReason',
      'teacherReason',
      'note',
      'remarks',
    ]) {
      final value = resolution[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      if (value is num && key != 'reason') return value.toString();
    }

    // If an older/corrupted record has numeric marks in `reason`, check
    // explicitly retained audit context before reporting that no reason exists.
    final correctedFrom = resolution['correctedFrom'];
    if (correctedFrom is Map) {
      final previousReason = correctedFrom['reason'];
      if (previousReason is String && previousReason.trim().isNotEmpty) {
        return previousReason.trim();
      }
    }

    // A numeric 0 belongs to `marks`, never invent or display it as the reason.
    return 'No reason recorded';
  }

  String _formatResolvedAt(dynamic value) {
    if (value == null) return '';
    DateTime? dt;
    if (value is Timestamp) {
      dt = value.toDate();
    } else if (value is String) {
      dt = DateTime.tryParse(value);
    } else if (value is num) {
      dt = DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
    } else if (value is Map) {
      final seconds = value['_seconds'] ?? value['seconds'];
      final milliseconds =
          value['_millisecondsSinceEpoch'] ?? value['millisecondsSinceEpoch'];
      final date = value[r'$date'];
      if (seconds is num) {
        dt = DateTime.fromMillisecondsSinceEpoch(seconds.toInt() * 1000,
            isUtc: true);
      } else if (milliseconds is num) {
        dt = DateTime.fromMillisecondsSinceEpoch(milliseconds.toInt(),
            isUtc: true);
      } else if (date is String) {
        dt = DateTime.tryParse(date);
      } else if (date is num) {
        dt = DateTime.fromMillisecondsSinceEpoch(date.toInt(), isUtc: true);
      }
    }
    if (dt == null) {
      final raw = value.toString().trim();
      return raw.isEmpty ? '' : raw;
    }
    final d = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _resolve() async {
    final reasonController = TextEditingController(
        text: (widget.resolution?['reason'] ?? '').toString());
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mark as Not Submitted — 0 Marks'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'Student: ${widget.studentName}${widget.studentId.isNotEmpty ? ' (${widget.studentId})' : ''}'),
            const SizedBox(height: 8),
            const Text(
              'This will explicitly record that the student did not submit and assign 0 marks for this assignment. Confirmation and a reason are required. This action is auditable. If the Assignment component is locked, an administrator must first request a revision; published marks remain unchanged until an authorized revision is published.',
              style: TextStyle(fontSize: 12, color: Color(0xFF7F1D1D)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Reason (required)',
                hintText:
                    'Explain why this is being marked as not submitted (0)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (reasonController.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Reason is required.')));
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Confirm 0 Marks'),
          ),
        ],
      ),
    );
    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (confirmed != true) return;
    if (reason.isEmpty) return;

    setState(() => _working = true);
    try {
      final api = GradeApiService();
      final result = await api.resolveMissingAssignmentSubmission(
        assignmentId: widget.assignmentId,
        studentUid: widget.studentUid,
        reason: reason,
      );
      if (!mounted) return;

      var message = (result['message'] ??
              'Missing submission marked as Not Submitted (0).')
          .toString();
      final requiresRevision = result['requiresRevisionResync'] == true;

      if (!requiresRevision) {
        // Recompute the combined Assignment component from the raw
        // assignments. Only this explicit, confirmed resolution contributes
        // zero for this assignment; nothing is automatically zeroed.
        try {
          await api.syncCombinedAssignmentMarks(widget.courseId);
          message =
              'Missing submission resolved. Combined Assignment marks recalculated.';
        } catch (syncError) {
          message =
              'Decision saved, but combined recalculation failed: $syncError';
        }
      } else {
        message = result['message']?.toString() ??
            'Decision saved. An administrator must request revision; then re-sync, re-submit, and re-publish.';
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: requiresRevision
              ? const Color(0xFFB45309)
              : const Color(0xFF166534),
          duration: const Duration(seconds: 5),
        ),
      );
      widget.onResolved();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Could not resolve missing submission: $e'),
            backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final resolved = widget.resolution != null;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.studentName,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (widget.studentId.isNotEmpty)
                        Text('Student ID: ${widget.studentId}',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF64748B))),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: resolved
                        ? const Color(0xFFFEE2E2)
                        : const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: resolved
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFFFED7AA)),
                  ),
                  child: Text(
                    resolved
                        ? 'RESOLVED · NOT SUBMITTED — 0 MARKS'
                        : 'NOT SUBMITTED',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: resolved
                          ? const Color(0xFF166534)
                          : const Color(0xFF9A3412),
                    ),
                  ),
                ),
              ],
            ),
            if (resolved) ...[
              const SizedBox(height: 8),
              Text('Marks: ${widget.resolution?['marks'] ?? 0} (Not submitted)',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569))),
              Text('Reason: ${_displayReason()}',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF475569))),
              Text(
                  'Resolved by: ${(widget.resolution?['resolvedByName'] ?? widget.resolution?['resolvedBy'] ?? widget.resolution?['resolvedByUid'] ?? '').toString()}',
                  style:
                      const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              if ((widget.resolution?['resolvedAt'] ?? '')
                  .toString()
                  .isNotEmpty)
                Text(
                    'Resolved at: ${_formatResolvedAt(widget.resolution?['resolvedAt'])}',
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF64748B))),
            ],
            if (widget.canManage) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: _working ? null : _resolve,
                  icon: _working
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.gavel_outlined, size: 18),
                  label: Text(resolved
                      ? 'Correct Decision'
                      : 'Mark as Not Submitted — 0 Marks'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
