import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokenKey = 'fcm_device_token';
const _channelId = 'sparkle_alerts';

/// Handles a notification that arrives while the app is closed or in the background.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

/// Push setup for Android and iOS.
///
/// [token] is the device token from Firebase. It stays in this static field
/// until the app sends it to the push API with the signed-in account.
class FcmService {
  FcmService._();

  static String token = '';

  static final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  static var _started = false;

  static Future<void> start() async {
    if (_started) return;
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) return;
    _started = true;
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    await Firebase.initializeApp();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _local.initialize(settings: const InitializationSettings(android: android, iOS: ios));
    await _local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            'Sparkle alerts',
            description: 'Bills, transfers, and other alerts',
            importance: Importance.high,
          ),
        );
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);
    await messaging.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
    FirebaseMessaging.onMessage.listen(_show);
    final prefs = await SharedPreferences.getInstance();
    token = prefs.getString(_tokenKey) ?? '';
    // The push API still needs the FCM registration token, not the installation id.
    // ignore: deprecated_member_use
    final fresh = await messaging.getToken();
    if (fresh != null && fresh.isNotEmpty) {
      token = fresh;
      await prefs.setString(_tokenKey, fresh);
    }
    // ignore: deprecated_member_use
    messaging.onTokenRefresh.listen((next) async {
      token = next;
      final store = await SharedPreferences.getInstance();
      await store.setString(_tokenKey, next);
    });
    debugPrint('FCM token: $token');
  }

  static Future<void> _show(RemoteMessage message) async {
    final notification = message.notification;
    final title = notification?.title ?? '${message.data['title'] ?? ''}'.trim();
    final body = notification?.body ?? '${message.data['body'] ?? ''}'.trim();
    if (title.isEmpty && body.isEmpty) return;
    await _local.show(
      id: message.hashCode & 0x7fffffff,
      title: title.isEmpty ? 'Sparkle' : title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Sparkle alerts',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }
}
