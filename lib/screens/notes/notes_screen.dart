import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';

import '../../models/note_model.dart';
import '../../models/user_model.dart';
import '../../models/course_model.dart';
import '../../providers/campus_provider.dart';
import '../../repositories/notes_repository.dart';
import '../../core/services/r2_storage_service.dart';
import '../../core/utils/course_code.dart';

class NotesScreen extends StatefulWidget {
  final UserModel currentUser;

  const NotesScreen({
    super.key,
    required this.currentUser,
  });

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final NotesRepository _repository = NotesRepository();
  final TextEditingController _searchController = TextEditingController();

  NoteFileType? _selectedFileType;
  late final Stream<List<StudyNote>> _notesStream;

  bool get _canUpload =>
      widget.currentUser.role == UserRole.cr ||
      widget.currentUser.role == UserRole.teacher ||
      widget.currentUser.role == UserRole.programCoordinator ||
      widget.currentUser.role == UserRole.superAdmin;

  @override
  void initState() {
    super.initState();
    final user = widget.currentUser;
    final department = user.department.trim();
    final semester = user.semester.trim();
    _notesStream = switch (user.role) {
      UserRole.teacher => _repository.watchNotesForTeacher(user.uid),
      UserRole.programCoordinator =>
        _repository.watchDepartmentNotes(department),
      UserRole.superAdmin => _repository.watchAllNotes(),
      _ => _repository.watchNotes(department: department, semester: semester),
    };
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final department = widget.currentUser.department.trim();
    final semester = widget.currentUser.semester.trim();
    final user = widget.currentUser;
    final isStudentOrCr =
        user.role == UserRole.student || user.role == UserRole.cr;

    return Scaffold(
      backgroundColor: const Color(0xFFF5FAF7),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Department Notes',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '$department · ${isStudentOrCr ? semester : (user.role == UserRole.teacher ? 'Assigned Courses' : 'All Semesters')}',
              style: const TextStyle(
                color: Color(0xFF64748B),
                fontSize: 11,
              ),
            ),
          ],
        ),
        actions: [
          if (_canUpload)
            IconButton(
              onPressed: _openUploadDialog,
              icon: const Icon(
                Icons.upload_file_rounded,
                color: Color(0xFF087A4B),
              ),
              tooltip: 'Upload Note',
            ),
        ],
      ),
      floatingActionButton: _canUpload
          ? FloatingActionButton.extended(
              heroTag: 'notes_upload_fab',
              onPressed: _openUploadDialog,
              backgroundColor: const Color(0xFF087A4B),
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text(
                'Upload Note',
                style: TextStyle(color: Colors.white),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search by title, course or filename...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('All Formats'),
                  selected: _selectedFileType == null,
                  onSelected: (_) {
                    setState(() => _selectedFileType = null);
                  },
                ),
                const SizedBox(width: 8),
                ...[
                  NoteFileType.pdf,
                  NoteFileType.doc,
                  NoteFileType.docx,
                  NoteFileType.ppt,
                  NoteFileType.pptx,
                  NoteFileType.image,
                ].map(
                  (type) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(type.name.toUpperCase()),
                      selected: _selectedFileType == type,
                      onSelected: (_) {
                        setState(() {
                          _selectedFileType =
                              _selectedFileType == type ? null : type;
                        });
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: department.isEmpty || (isStudentOrCr && semester.isEmpty)
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Your department or semester is not set in your profile.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : StreamBuilder<List<StudyNote>>(
                    stream: _notesStream,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Could not load notes.\n${snapshot.error}',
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

                      final query = _searchController.text.toLowerCase().trim();

                      final notes = (snapshot.data ?? []).where((note) {
                        final matchesSearch = query.isEmpty ||
                            note.title.toLowerCase().contains(query) ||
                            note.courseCode.toLowerCase().contains(query) ||
                            note.courseTitle.toLowerCase().contains(query) ||
                            note.fileName.toLowerCase().contains(query);

                        final matchesType = _selectedFileType == null ||
                            note.fileType == _selectedFileType;

                        return matchesSearch && matchesType;
                      }).toList();

                      if (notes.isEmpty) {
                        return const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.menu_book_outlined,
                                size: 55,
                                color: Color(0xFF94A3B8),
                              ),
                              SizedBox(height: 12),
                              Text(
                                'No notes available',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: 5),
                              Text(
                                'Notes for your department and semester will appear here.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        );
                      }

                      return ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                        itemCount: notes.length,
                        itemBuilder: (context, index) {
                          return _buildNoteCard(notes[index]);
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoteCard(StudyNote note) {
    final color = _fileColor(note.fileType);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${normalizeCourseCode(note.courseCode)} · ${note.courseTitle}',
                    style: const TextStyle(
                      color: Color(0xFF087A4B),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    note.fileType.name.toUpperCase(),
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              note.title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            if (note.description.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                note.description,
                style: const TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.insert_drive_file_outlined,
                  size: 15,
                  color: Color(0xFF64748B),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '${note.fileName} · ${note.fileSize}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              'Uploaded by ${note.uploadedBy} (${note.uploaderRole})',
              style: const TextStyle(
                fontSize: 11,
                color: Color(0xFF94A3B8),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed:
                    note.storagePath.isEmpty ? null : () => _downloadNote(note),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Open / Download'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF087A4B),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _downloadNote(StudyNote note) async {
    try {
      if (note.storagePath.trim().isEmpty) {
        throw Exception('File storage path not found.');
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Downloading file...'),
        ),
      );

      // Download from private Cloudflare R2.
      final bytes = await R2StorageService.instance.downloadFile(
        note.storagePath,
      );

      // Get temporary directory.
      final directory = await getTemporaryDirectory();

      // Sanitize filename.
      final safeName = note.fileName
          .split(RegExp(r'[/\\]'))
          .last
          .replaceAll(RegExp(r'[^\w.-]'), '_');

      final fileName = '${DateTime.now().millisecondsSinceEpoch}_$safeName';

      final file = File('${directory.path}/$fileName');

      // Save file locally.
      await file.writeAsBytes(bytes, flush: true);

      // Update Firestore download count.
      await _repository.recordDownload(note.id);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Download completed. Opening file...'),
        ),
      );

      // Open downloaded file.
      await OpenFilex.open(file.path);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to download file: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _openUploadDialog() async {
    final user = widget.currentUser;
    final campus = context.read<CampusProvider>();
    final isCse = ['cse', 'bsc in cse'].contains(
      user.department.trim().toLowerCase(),
    );
    final availableCourses = campus.courses.where((course) {
      if (user.role == UserRole.teacher) return course.teacherUid == user.uid;
      if (user.role == UserRole.programCoordinator) {
        final courseDepartment = course.department.trim().toLowerCase();
        return isCse
            ? ['cse', 'bsc in cse'].contains(courseDepartment)
            : courseDepartment == user.department.trim().toLowerCase();
      }
      if (user.role == UserRole.superAdmin) return true;
      if (user.role == UserRole.cr) {
        final courseDepartment = course.department.trim().toLowerCase();
        final sameDept = isCse
            ? ['cse', 'bsc in cse'].contains(courseDepartment)
            : courseDepartment == user.department.trim().toLowerCase();
        return sameDept && course.semester == user.semester;
      }
      return false;
    }).toList();

    if (user.role != UserRole.cr && availableCourses.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content:
                  Text('No eligible course is available for note upload.')),
        );
      }
      return;
    }

    String? selectedCourseId =
        availableCourses.isEmpty ? null : availableCourses.first.id;
    final titleController = TextEditingController();
    final courseCodeController = TextEditingController(
      text: availableCourses.isEmpty ? '' : availableCourses.first.code,
    );
    final courseTitleController = TextEditingController(
      text: availableCourses.isEmpty ? '' : availableCourses.first.title,
    );
    final descriptionController = TextEditingController();

    PlatformFile? selectedFile;
    int? selectedFileSize;
    bool uploading = false;

    try {
      await showDialog(
        context: context,
        barrierDismissible: !uploading,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              return AlertDialog(
                title: const Text('Upload Study Note'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: titleController,
                        decoration: const InputDecoration(
                          labelText: 'Note Title',
                          hintText: 'Example: Database Normalization',
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (availableCourses.isNotEmpty) ...[
                        DropdownButtonFormField<String>(
                          initialValue: selectedCourseId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Select Course',
                          ),
                          items: availableCourses.map((course) {
                            return DropdownMenuItem<String>(
                              value: course.id,
                              child: Text(
                                '${course.code} · ${course.semester}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: uploading
                              ? null
                              : (value) {
                                  final course = availableCourses.firstWhere(
                                    (item) => item.id == value,
                                  );
                                  setDialogState(() {
                                    selectedCourseId = value;
                                    courseCodeController.text = course.code;
                                    courseTitleController.text = course.title;
                                  });
                                },
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        controller: courseCodeController,
                        readOnly: availableCourses.isNotEmpty,
                        decoration: const InputDecoration(
                          labelText: 'Course Code',
                          hintText: 'Example: CSE 311',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: courseTitleController,
                        readOnly: availableCourses.isNotEmpty,
                        decoration: const InputDecoration(
                          labelText: 'Course Title',
                          hintText: 'Example: Database Systems',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: descriptionController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Description (Optional)',
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: uploading
                            ? null
                            : () async {
                                try {
                                  final file = await FilePicker.pickFile(
                                    type: FileType.custom,
                                    allowedExtensions: [
                                      'pdf',
                                      'doc',
                                      'docx',
                                      'ppt',
                                      'pptx',
                                      'jpg',
                                      'jpeg',
                                      'png',
                                      'webp',
                                    ],
                                  );

                                  if (file == null) return;

                                  final size =
                                      file.lengthSync() ?? await file.length();

                                  if (size == null) {
                                    throw Exception(
                                        'Could not determine file size.');
                                  }

                                  if (!dialogContext.mounted) return;

                                  setDialogState(() {
                                    selectedFile = file;
                                    selectedFileSize = size;
                                  });
                                } catch (e) {
                                  if (!dialogContext.mounted) return;

                                  ScaffoldMessenger.of(dialogContext)
                                      .showSnackBar(
                                    SnackBar(
                                      content:
                                          Text('File selection failed: $e'),
                                      backgroundColor: Colors.red,
                                    ),
                                  );
                                }
                              },
                        icon: const Icon(Icons.attach_file),
                        label: Text(
                          selectedFile == null
                              ? 'Choose File'
                              : 'Change Selected File',
                        ),
                      ),
                      if (selectedFile != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          '${selectedFile!.name} '
                          '(${selectedFileSize == null ? 'Size unavailable' : _formatBytes(selectedFileSize!)})',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 8),
                      const Text(
                        'Supported: PDF, DOC, DOCX, PPT, PPTX, JPG, PNG, WEBP. Maximum 25 MB.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed:
                        uploading ? null : () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: uploading
                        ? null
                        : () async {
                            final file = selectedFile;
                            final extension =
                                file?.extension?.toLowerCase() ?? '';

                            if (titleController.text.trim().isEmpty ||
                                courseCodeController.text.trim().isEmpty ||
                                courseTitleController.text.trim().isEmpty ||
                                (availableCourses.isNotEmpty &&
                                    selectedCourseId == null)) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Please fill in the required fields.',
                                  ),
                                ),
                              );
                              return;
                            }

                            if (file == null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Please select a file.'),
                                ),
                              );
                              return;
                            }

                            final fileType = _fileTypeFromExtension(extension);

                            if (fileType == null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Unsupported file format.'),
                                ),
                              );
                              return;
                            }

                            setDialogState(() => uploading = true);

                            try {
                              // Read file using file_picker v13 API.
                              final Uint8List fileBytes =
                                  await file.readAsBytes();

                              if (fileBytes.isEmpty) {
                                throw Exception(
                                  'Could not read the selected file.',
                                );
                              }

                              // Verify actual file size.
                              final actualSize = fileBytes.length;

                              if (actualSize > 25 * 1024 * 1024) {
                                throw Exception(
                                  'File size must be 25 MB or less.',
                                );
                              }

                              final now = DateTime.now();

                              CourseModel? selectedCourse;
                              for (final course in availableCourses) {
                                if (course.id == selectedCourseId) {
                                  selectedCourse = course;
                                  break;
                                }
                              }
                              final note = StudyNote(
                                id: 'note_${now.microsecondsSinceEpoch}',
                                title: titleController.text.trim(),
                                courseCode: selectedCourse?.code ??
                                    courseCodeController.text.trim(),
                                courseTitle: selectedCourse?.title ??
                                    courseTitleController.text.trim(),
                                department: selectedCourse?.department ??
                                    user.department,
                                semester:
                                    selectedCourse?.semester ?? user.semester,
                                courseId: selectedCourse?.id ?? '',
                                teacherUid: selectedCourse?.teacherUid ?? '',
                                fileType: fileType,
                                fileName: file.name,
                                fileSize: _formatBytes(actualSize),
                                uploadedBy: widget.currentUser.name,
                                uploaderRole:
                                    widget.currentUser.role.nameString,
                                uploaderId: widget.currentUser.uid,
                                uploadDate: now.toIso8601String(),
                                description: descriptionController.text.trim(),
                              );

                              await _repository.uploadNote(
                                note: note,
                                fileBytes: fileBytes,
                                contentType: _contentType(extension),
                              );

                              if (!mounted || !dialogContext.mounted) return;

                              Navigator.pop(dialogContext);

                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Note uploaded successfully!',
                                  ),
                                ),
                              );
                            } catch (e) {
                              if (!mounted || !dialogContext.mounted) return;

                              setDialogState(() => uploading = false);

                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Upload failed: $e'),
                                ),
                              );
                            }
                          },
                    child: uploading
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : const Text('Upload'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      titleController.dispose();
      courseCodeController.dispose();
      courseTitleController.dispose();
      descriptionController.dispose();
    }
  }

  NoteFileType? _fileTypeFromExtension(String extension) {
    switch (extension) {
      case 'pdf':
        return NoteFileType.pdf;
      case 'doc':
        return NoteFileType.doc;
      case 'docx':
        return NoteFileType.docx;
      case 'ppt':
        return NoteFileType.ppt;
      case 'pptx':
        return NoteFileType.pptx;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
        return NoteFileType.image;
      default:
        return null;
    }
  }

  String _contentType(String extension) {
    switch (extension) {
      case 'pdf':
        return 'application/pdf';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'application/octet-stream';
    }
  }

  Color _fileColor(NoteFileType type) {
    switch (type) {
      case NoteFileType.pdf:
        return Colors.red;
      case NoteFileType.doc:
      case NoteFileType.docx:
        return Colors.blue;
      case NoteFileType.ppt:
      case NoteFileType.pptx:
        return Colors.deepOrange;
      case NoteFileType.image:
        return Colors.green;
      case NoteFileType.video:
        return Colors.purple;
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}
