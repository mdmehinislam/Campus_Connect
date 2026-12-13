import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/services/r2_storage_service.dart';

class R2ProfileAvatar extends StatefulWidget {
  final String? photoPath;
  final String name;
  final double radius;

  const R2ProfileAvatar({
    super.key,
    required this.photoPath,
    required this.name,
    this.radius = 22,
  });

  @override
  State<R2ProfileAvatar> createState() => _R2ProfileAvatarState();
}

class _R2ProfileAvatarState extends State<R2ProfileAvatar> {
  Future<Uint8List>? _photoFuture;

  @override
  void initState() {
    super.initState();
    _loadPhoto();
  }

  @override
  void didUpdateWidget(covariant R2ProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoPath != widget.photoPath) {
      _loadPhoto();
    }
  }

  void _loadPhoto() {
    final path = widget.photoPath?.trim() ?? '';
    _photoFuture =
        path.isEmpty ? null : R2StorageService.instance.downloadFile(path);
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.name.trim().isEmpty
        ? 'U'
        : widget.name.trim().substring(0, 1).toUpperCase();

    Widget fallback() => CircleAvatar(
          radius: widget.radius,
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Text(
            initial,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.bold,
              fontSize: widget.radius * 0.9,
            ),
          ),
        );

    final future = _photoFuture;
    if (future == null) return fallback();

    return FutureBuilder<Uint8List>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return CircleAvatar(
            radius: widget.radius,
            backgroundColor: Colors.grey.shade200,
            backgroundImage: MemoryImage(snapshot.data!),
          );
        }
        if (snapshot.hasError) return fallback();
        return CircleAvatar(
          radius: widget.radius,
          backgroundColor: Colors.grey.shade200,
          child: SizedBox(
            width: widget.radius * 0.7,
            height: widget.radius * 0.7,
            child: const CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
    );
  }
}
