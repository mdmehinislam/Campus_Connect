import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/note_model.dart';
import '../core/services/r2_storage_service.dart';

class NotesRepository {
  final FirebaseFirestore _firestore;
  final R2StorageService _storage;

  NotesRepository({
    FirebaseFirestore? firestore,
    R2StorageService? storage,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _storage = storage ?? R2StorageService.instance;

  CollectionReference<Map<String, dynamic>> get _notesCollection =>
      _firestore.collection('notes');

  Stream<List<StudyNote>> watchNotes({
    required String department,
    required String semester,
  }) {
    final isCse =
        ['cse', 'bsc in cse'].contains(department.trim().toLowerCase());
    Query<Map<String, dynamic>> query = _notesCollection;
    query = isCse
        ? query.where('department',
            whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
        : query.where('department', isEqualTo: department);
    return _mapNotes(query.where('semester', isEqualTo: semester).snapshots());
  }

  Stream<List<StudyNote>> watchNotesForTeacher(String teacherUid) {
    return _mapNotes(
      _notesCollection.where('teacherUid', isEqualTo: teacherUid).snapshots(),
    );
  }

  Stream<List<StudyNote>> watchDepartmentNotes(String department) {
    final isCse =
        ['cse', 'bsc in cse'].contains(department.trim().toLowerCase());
    final query = isCse
        ? _notesCollection.where('department',
            whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
        : _notesCollection.where('department', isEqualTo: department);
    return _mapNotes(query.snapshots());
  }

  Stream<List<StudyNote>> watchAllNotes() =>
      _mapNotes(_notesCollection.snapshots());

  Stream<List<StudyNote>> _mapNotes(
    Stream<QuerySnapshot<Map<String, dynamic>>> stream,
  ) {
    return stream.map((snapshot) {
      final notes = snapshot.docs.map((doc) {
        return StudyNote.fromMap({
          ...doc.data(),
          'id': doc.id,
        });
      }).toList();
      notes.sort((a, b) => b.uploadDate.compareTo(a.uploadDate));
      return notes;
    });
  }

  Future<StudyNote> uploadNote({
    required StudyNote note,
    required Uint8List fileBytes,
    required String contentType,
  }) async {
    if (note.id.trim().isEmpty) {
      throw Exception('Note ID cannot be empty.');
    }

    if (fileBytes.isEmpty) {
      throw Exception('Selected file is empty.');
    }

    String? storagePath;

    try {
      // Upload file to Cloudflare R2.
      storagePath = await _storage.uploadNote(
        fileName: note.fileName,
        fileBytes: fileBytes,
        department: note.department,
        semester: note.semester,
        courseCode: note.courseCode,
      );

      // Save note information in Firestore.
      // fileUrl stays empty because files are private in R2.
      final savedNote = StudyNote.fromMap({
        ...note.toMap(),
        'fileUrl': '',
        'storagePath': storagePath,
      });

      await _notesCollection.doc(note.id).set(savedNote.toMap());

      return savedNote;
    } catch (e) {
      // Remove uploaded R2 file if Firestore saving fails.
      if (storagePath != null) {
        try {
          await _storage.deleteFile(storagePath);
        } catch (_) {
          // Keep the original upload/save error.
        }
      }

      rethrow;
    }
  }

  Future<void> recordDownload(String noteId) async {
    if (noteId.trim().isEmpty) {
      throw Exception('Invalid note ID.');
    }

    await _notesCollection.doc(noteId).update({
      'downloadCount': FieldValue.increment(1),
    });
  }
}
