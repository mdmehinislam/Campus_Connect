import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/grade_api_config.dart';

/// Calls the trusted Cloudflare Worker. The default endpoint is configured
/// in GradeApiConfig and can be overridden with --dart-define if redeployed.
class GradeApiService {
  GradeApiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const String _baseUrl = GradeApiConfig.baseUrl;

  bool get isConfigured => Uri.tryParse(_baseUrl)?.hasAuthority == true;

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (!isConfigured) {
      throw Exception(
        'Grade API is not configured. Please check the app configuration.',
      );
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Please sign in again.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Could not verify your Firebase session.');
    }

    final uri = Uri.parse('$_baseUrl$path');
    final response = method == 'POST'
        ? await _client.post(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body ?? <String, dynamic>{}),
          )
        : await _client.get(
            uri,
            headers: {'Authorization': 'Bearer $token'},
          );

    Map<String, dynamic> payload;
    try {
      payload = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw Exception('Grade service returned an invalid response.');
    }

    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        payload['success'] != true) {
      throw Exception(
        (payload['error'] ?? 'Grade request failed.').toString(),
      );
    }
    return payload;
  }

  Future<List<Map<String, dynamic>>> getTeacherCourses() async {
    final result = await _request('/api/teacher/courses');
    return _asMapList(result['courses']);
  }

  Future<List<Map<String, dynamic>>> getCourseRoster(String courseId) async {
    final result = await _request(
      '/api/courses/${Uri.encodeComponent(courseId)}/roster',
    );
    return _asMapList(result['students']);
  }

  Future<List<Map<String, dynamic>>> getAssessments(String courseId) async {
    final result = await _request(
      '/api/courses/${Uri.encodeComponent(courseId)}/assessments',
    );
    return _asMapList(result['assessments']);
  }

  Future<Map<String, dynamic>> createAssessment({
    required String courseId,
    required String title,
    required String type,
    required double maxMarks,
    required double weightage,
    String description = '',
    String? dueDate,
  }) async {
    final result = await _request(
      '/api/assessments',
      method: 'POST',
      body: {
        'courseId': courseId,
        'title': title,
        'type': type,
        'maxMarks': maxMarks,
        'weightage': weightage,
        'description': description,
        'dueDate': dueDate,
      },
    );
    return Map<String, dynamic>.from(result['assessment'] as Map);
  }

  Future<Map<String, dynamic>> ensureCombinedAssignmentAssessment(
    String courseId,
  ) async {
    final result = await _request(
      '/api/assessments/combined-assignments',
      method: 'POST',
      body: {'courseId': courseId},
    );

    return Map<String, dynamic>.from(
      result['assessment'] as Map,
    );
  }

  Future<Map<String, dynamic>> resolveMissingAssignmentSubmission({
    required String assignmentId,
    required String studentUid,
    required String reason,
  }) async {
    final result = await _request(
      '/api/assignments/resolve-missing',
      method: 'POST',
      body: {
        'assignmentId': assignmentId,
        'studentUid': studentUid,
        'reason': reason,
        'confirm': true,
        'decision': 'not_submitted_zero',
      },
    );
    return Map<String, dynamic>.from(result);
  }

  Future<List<Map<String, dynamic>>> getMissingAssignmentResolutions(
    String assignmentId,
  ) async {
    final result = await _request(
      '/api/assignments/missing-resolutions?assignmentId=${Uri.encodeComponent(assignmentId)}',
    );
    return _asMapList(result['resolutions']);
  }

  /// Admin-only: checks (and optionally repairs) Attendance assessment metadata
  /// for a course. Source of truth is the course document. No marks are changed.
  Future<Map<String, dynamic>> repairAttendanceAssessmentMetadata({
    required String courseId,
    bool confirm = false,
  }) async {
    final result = await _request(
      '/api/assessments/attendance/repair-metadata',
      method: 'POST',
      body: {
        'courseId': courseId,
        'confirm': confirm,
      },
    );
    return result;
  }

  Future<List<Map<String, dynamic>>> getAssessmentMarks(
    String assessmentId,
  ) async {
    final result = await _request(
      '/api/assessments/${Uri.encodeComponent(assessmentId)}/marks',
    );
    return _asMapList(result['marks']);
  }

  Future<void> saveMark({
    required String assessmentId,
    required String studentUid,
    required String markStatus,
    double? marks,
    String remarks = '',
  }) async {
    await _request(
      '/api/marks/save',
      method: 'POST',
      body: {
        'assessmentId': assessmentId,
        'studentUid': studentUid,
        'markStatus': markStatus,
        'marks': marks,
        'remarks': remarks,
      },
    );
  }

  Future<int> syncAttendanceMarks(String courseId) async {
    final result = await _request(
      '/api/attendance/sync',
      method: 'POST',
      body: {'courseId': courseId},
    );
    return (result['synced'] as num?)?.toInt() ?? 0;
  }

  Future<void> syncCombinedAssignmentMarks(String courseId) async {
    await _request(
      '/api/assignments/sync-combined-marks',
      method: 'POST',
      body: {'courseId': courseId},
    );
  }

  Future<List<Map<String, dynamic>>> getCourseComponents(
    String courseId,
  ) async {
    final result = await _request(
      '/api/courses/${Uri.encodeComponent(courseId)}/components',
    );
    return _asMapList(result['components']);
  }

  Future<Map<String, dynamic>> submitComponent({
    required String courseId,
    required String componentKey,
  }) async {
    final result = await _request(
      '/api/components/${Uri.encodeComponent(courseId)}/${Uri.encodeComponent(componentKey)}/submit',
      method: 'POST',
    );
    return Map<String, dynamic>.from(result['component'] as Map);
  }

  Future<List<Map<String, dynamic>>> getPendingComponents() async {
    final result = await _request('/api/admin/pending-components');
    return _asMapList(result['components']);
  }

  Future<void> reviewComponent({
    required String courseId,
    required String componentKey,
    required String decision,
    String note = '',
  }) async {
    await _request(
      '/api/components/${Uri.encodeComponent(courseId)}/${Uri.encodeComponent(componentKey)}/review',
      method: 'POST',
      body: {'decision': decision, 'note': note},
    );
  }

  Future<Map<String, dynamic>> publishComponent({
    required String courseId,
    required String componentKey,
  }) async {
    final result = await _request(
      '/api/components/${Uri.encodeComponent(courseId)}/${Uri.encodeComponent(componentKey)}/publish',
      method: 'POST',
    );
    return result;
  }

  Future<List<Map<String, dynamic>>> getMyPublishedComponents() async {
    final result = await _request('/api/student/component-results');
    return _asMapList(result['components']);
  }

  Future<int> submitCourseGrades(String courseId) async {
    final result = await _request(
      '/api/workflow/submit',
      method: 'POST',
      body: {'courseId': courseId},
    );
    return (result['submitted'] as num?)?.toInt() ?? 0;
  }

  Future<List<Map<String, dynamic>>> getGradeScale() async {
    final result = await _request('/api/admin/grade-scale');
    return _asMapList(result['scale']);
  }

  Future<void> updateGradeScale(List<Map<String, dynamic>> scale) async {
    await _request(
      '/api/admin/grade-scale',
      method: 'POST',
      body: {'scale': scale},
    );
  }

  Future<List<Map<String, dynamic>>> getAdminResults() async {
    final result = await _request('/api/admin/results');
    return _asMapList(result['results']);
  }

  Future<void> startResultReview(String resultId) async {
    await _request(
      '/api/results/${Uri.encodeComponent(resultId)}/start-review',
      method: 'POST',
    );
  }

  Future<void> reviewResult({
    required String resultId,
    required String decision,
    String note = '',
  }) async {
    await _request(
      '/api/results/${Uri.encodeComponent(resultId)}/review',
      method: 'POST',
      body: {'decision': decision, 'note': note},
    );
  }

  Future<int> publishCourseResults(String courseId) async {
    final result = await _request(
      '/api/results/publish',
      method: 'POST',
      body: {'courseId': courseId},
    );
    return (result['published'] as num?)?.toInt() ?? 0;
  }

  Future<int> migrateLegacyPublishedResults() async {
    final result = await _request(
      '/api/admin/migrate-legacy-results',
      method: 'POST',
    );
    return (result['migrated'] as num?)?.toInt() ?? 0;
  }

  Future<List<Map<String, dynamic>>> getMyPublishedResults() async {
    final result = await _request('/api/student/results');
    return _asMapList(result['results']);
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  @visibleForTesting
  static Map<String, dynamic> decodeResponse(String body) {
    return jsonDecode(body) as Map<String, dynamic>;
  }
}
