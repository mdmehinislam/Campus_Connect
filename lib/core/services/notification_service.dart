import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  StreamSubscription<String>? _tokenSubscription;

  Future<void> initialize() async {
    try {
      await _messaging.requestPermission(alert: true, badge: true, sound: true);
      FirebaseMessaging.onMessage.listen((message) {
        // Foreground messages are delivered to the app; UI may show an in-app banner.
      });
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        // Navigation can be added when notification deep links are introduced.
      });
    } catch (_) {
      // Web, emulator, or missing Firebase configuration: keep app startup resilient.
    }
  }

  Future<void> registerUserDevice(
      {required String uid, required String department}) async {
    try {
      final token = await _messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await FirebaseFirestore.instance.collection('users').doc(uid).update({
          'fcmTokens': FieldValue.arrayUnion([token]),
          'lastSeen': FieldValue.serverTimestamp(),
        });
      }
      await _messaging.subscribeToTopic('all_campus');
      final cleanTopic = department.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      if (cleanTopic.isNotEmpty) await _messaging.subscribeToTopic(cleanTopic);
      await _tokenSubscription?.cancel();
      _tokenSubscription = _messaging.onTokenRefresh.listen((newToken) async {
        await FirebaseFirestore.instance.collection('users').doc(uid).update({
          'fcmTokens': FieldValue.arrayUnion([newToken]),
          'lastSeen': FieldValue.serverTimestamp(),
        });
      });
    } catch (_) {
      // Notification permissions or Firebase services may be unavailable.
    }
  }

  Future<void> dispose() async => _tokenSubscription?.cancel();
}
