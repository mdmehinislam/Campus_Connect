import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/course_model.dart';
import '../models/office_hours_model.dart';
import '../models/user_model.dart';

class ConsultationHoursCard extends StatelessWidget {
  const ConsultationHoursCard({
    super.key,
    required this.user,
    required this.courses,
  });

  final UserModel user;
  final List<CourseModel> courses;

  @override
  Widget build(BuildContext context) {
    final enrollmentStream = FirebaseFirestore.instance
        .collection('courseEnrollments')
        .where('studentUid', isEqualTo: user.uid)
        .where('status', isEqualTo: 'approved')
        .snapshots();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: enrollmentStream,
      builder: (context, enrollmentSnapshot) {
        if (!enrollmentSnapshot.hasData || enrollmentSnapshot.hasError) {
          return const SizedBox.shrink();
        }
        final enrolledCourseIds = enrollmentSnapshot.data!.docs
            .map((doc) => (doc.data()['courseId'] ?? '').toString())
            .where((id) => id.isNotEmpty)
            .toSet();
        if (enrolledCourseIds.isEmpty) return const SizedBox.shrink();

        final teacherUids = courses
            .where((course) => enrolledCourseIds.contains(course.id))
            .map((course) => course.teacherUid)
            .where((uid) => uid.isNotEmpty)
            .toSet();
        if (teacherUids.isEmpty) return const SizedBox.shrink();

        final isCse = ['cse', 'bsc in cse'].contains(
          user.department.trim().toLowerCase(),
        );
        final officeHoursQuery =
            FirebaseFirestore.instance.collection('officeHours');
        final officeHoursStream = (isCse
                ? officeHoursQuery.where('department',
                    whereIn: const ['CSE', 'BSc in CSE', 'cse', 'bsc in cse'])
                : officeHoursQuery.where('department',
                    isEqualTo: user.department))
            .snapshots();

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: officeHoursStream,
          builder: (context, officeSnapshot) {
            if (!officeSnapshot.hasData || officeSnapshot.hasError) {
              return const SizedBox.shrink();
            }
            final entries = officeSnapshot.data!.docs
                .map((doc) => OfficeHoursModel.fromMap(doc.data()))
                .where((item) =>
                    teacherUids.contains(item.teacherUid) &&
                    item.courseIds.any(enrolledCourseIds.contains))
                .toList();
            if (entries.isEmpty) return const SizedBox.shrink();

            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(top: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.meeting_room_outlined, color: Colors.blue),
                        SizedBox(width: 8),
                        Text('Faculty Consultation Hours',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...entries.map((item) => Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(item.teacherName,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700)),
                                  ),
                                  Text(
                                    item.isAvailable ? 'Available' : 'Busy',
                                    style: TextStyle(
                                      color: item.isAvailable
                                          ? Colors.green
                                          : Colors.red,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text('${item.days} · ${item.time}'),
                              Text(item.room,
                                  style: const TextStyle(
                                      color: Colors.black54, fontSize: 12)),
                              if (item.courseIds
                                  .where(enrolledCourseIds.contains)
                                  .isNotEmpty)
                                Text(
                                  'Courses: ${courses.where((course) => item.courseIds.contains(course.id) && enrolledCourseIds.contains(course.id)).map((course) => course.code).join(', ')}',
                                  style: const TextStyle(
                                      color: Colors.black54, fontSize: 12),
                                ),
                            ],
                          ),
                        )),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
