import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'r2_profile_avatar.dart';

class LiveCommunityAvatar extends StatelessWidget {
  final String userId;
  final String fallbackPhotoPath;
  final String fallbackName;
  final double radius;

  const LiveCommunityAvatar({
    super.key,
    required this.userId,
    required this.fallbackPhotoPath,
    required this.fallbackName,
    this.radius = 21,
  });

  @override
  Widget build(BuildContext context) {
    if (userId.trim().isEmpty) {
      return R2ProfileAvatar(
        photoPath: fallbackPhotoPath,
        name: fallbackName,
        radius: radius,
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('publicProfiles')
          .doc(userId)
          .snapshots(),
      builder: (context, snapshot) {
        final profile = snapshot.data?.data();

        final photoPath = profile?['photoUrl'] as String? ?? fallbackPhotoPath;

        final name = profile?['name'] as String? ?? fallbackName;

        return R2ProfileAvatar(
          photoPath: photoPath,
          name: name,
          radius: radius,
        );
      },
    );
  }
}
