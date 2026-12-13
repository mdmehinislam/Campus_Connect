import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

class R2StorageService {
  R2StorageService._();

  static final R2StorageService instance = R2StorageService._();

  static const String _baseUrl =
      'https://campus-connect-api.hridoysheikh253.workers.dev';

  Future<String> _getToken() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('Please login before accessing files.');
    }

    final token = await user.getIdToken();

    if (token == null || token.isEmpty) {
      throw Exception('Could not get Firebase authentication token.');
    }

    return token;
  }

  Future<Map<String, dynamic>> _upload({
    required String type,
    required String fileName,
    required Uint8List fileBytes,
    required Map<String, String> fields,
    MediaType? contentType,
  }) async {
    if (fileBytes.isEmpty) {
      throw Exception('Selected file is empty.');
    }

    final token = await _getToken();

    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$_baseUrl/upload'),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['type'] = type;
    request.fields.addAll(fields);

    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        fileBytes,
        filename: fileName,
        contentType: contentType,
      ),
    );

    final streamedResponse = await request.send().timeout(
          const Duration(seconds: 90),
        );

    final response = await http.Response.fromStream(streamedResponse);

    Map<String, dynamic> data = {};

    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map<String, dynamic>) {
        data = decoded;
      }
    } catch (_) {}

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(data['error'] ?? 'File upload failed.');
    }

    if (data['storagePath'] == null) {
      throw Exception('Storage path missing from server response.');
    }

    return Map<String, dynamic>.from(data);
  }

  // Upload profile photo to Cloudflare R2.
  Future<String> uploadProfilePhoto({
    required String fileName,
    required Uint8List fileBytes,
  }) async {
    final extension = fileName.split('.').last.toLowerCase();

    final MediaType contentType;

    switch (extension) {
      case 'jpg':
      case 'jpeg':
        contentType = MediaType('image', 'jpeg');
        break;

      case 'png':
        contentType = MediaType('image', 'png');
        break;

      case 'webp':
        contentType = MediaType('image', 'webp');
        break;

      default:
        throw Exception(
          'Unsupported profile image format. Use JPG, PNG or WEBP.',
        );
    }

    final result = await _upload(
      type: 'profile',
      fileName: fileName,
      fileBytes: fileBytes,
      fields: {},
      contentType: contentType,
    );

    return result['storagePath'] as String;
  }

  // Upload study notes.
  Future<String> uploadNote({
    required String fileName,
    required Uint8List fileBytes,
    required String department,
    required String semester,
    required String courseCode,
  }) async {
    final result = await _upload(
      type: 'notes',
      fileName: fileName,
      fileBytes: fileBytes,
      fields: {
        'department': department,
        'semester': semester,
        'courseCode': courseCode,
      },
    );

    return result['storagePath'] as String;
  }

  // Upload student assignment submission.
  Future<String> uploadSubmission({
    required String assignmentId,
    required String studentId,
    required String department,
    required String fileName,
    required Uint8List fileBytes,
  }) async {
    final result = await _upload(
      type: 'submissions',
      fileName: fileName,
      fileBytes: fileBytes,
      fields: {
        'assignmentId': assignmentId,
        'studentId': studentId,
        'department': department,
      },
    );

    return result['storagePath'] as String;
  }

  // Download a private R2 file.
  Future<Uint8List> downloadFile(String storagePath) async {
    if (storagePath.trim().isEmpty) {
      throw Exception('Invalid storage path.');
    }

    final token = await _getToken();

    final uri = Uri.parse('$_baseUrl/download').replace(
      queryParameters: {'key': storagePath},
    );

    final response = await http.get(
      uri,
      headers: {
        'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 90));

    if (response.statusCode != 200) {
      String message = 'File download failed.';

      try {
        final data = jsonDecode(response.body);
        message = data['error'] ?? message;
      } catch (_) {}

      throw Exception(message);
    }

    return response.bodyBytes;
  }

  // Delete a private R2 file.
  Future<void> deleteFile(String storagePath) async {
    if (storagePath.trim().isEmpty) {
      throw Exception('Invalid storage path.');
    }

    final token = await _getToken();

    final response = await http
        .delete(
          Uri.parse('$_baseUrl/delete'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'key': storagePath}),
        )
        .timeout(const Duration(seconds: 60));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'File deletion failed.';

      try {
        final data = jsonDecode(response.body);
        message = data['error'] ?? message;
      } catch (_) {}

      throw Exception(message);
    }
  }
}
