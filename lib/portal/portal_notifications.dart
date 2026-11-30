import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

@pragma('vm:entry-point')
void _portalNotificationTapBackground(NotificationResponse response) {}

/// Push alerts for the LGU Portal Android app: items waiting for an admin
/// (Lost & Found posts and reports, Ventures posts, event suggestions,
/// failed account deletions) and, for society accounts, Venture Hub ideas
/// and time requests. Cloud Functions send them to devices whose
/// `device_tokens` doc has the signed-in admin's or member's userId.
///
/// The device registers with `app: 'portal'`, which keeps student
/// broadcasts off it. Nothing happens on the web portal.
class PortalNotifications {
  PortalNotifications._();

  static const _channelId = 'high_importance_channel';
  static const _channelName = 'High Importance Notifications';
  static const _channelDescription = 'Items waiting for you in LGU Portal.';

  /// The `type` of the last alert the user tapped, until the portal opens
  /// the matching screen and clears it.
  static final ValueNotifier<String?> openedType = ValueNotifier(null);

  static final _local = FlutterLocalNotificationsPlugin();
  static final List<StreamSubscription<dynamic>> _subscriptions = [];
  static String? _uid;
  static String? _token;
  static bool _localReady = false;
  static bool _starting = false;
  static bool _initialChecked = false;

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Links this phone to [uid] and starts listening. Safe to call again.
  static Future<void> start(String uid) async {
    if (!_supported) return;
    if (_starting) return;
    _starting = true;
    _uid = uid;
    try {
      await _initLocal();
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);

      _token = await messaging.getToken();
      if (_token != null) await _saveToken(_token!);

      _cancelSubscriptions();
      _subscriptions
        ..add(
          messaging.onTokenRefresh.listen((token) {
            _token = token;
            _saveToken(token);
          }),
        )
        // While the portal is open Android shows nothing, so show it here.
        ..add(FirebaseMessaging.onMessage.listen(_showLocal))
        ..add(
          FirebaseMessaging.onMessageOpenedApp.listen(
            (message) => _opened(message.data['type']),
          ),
        );

      // Tapped while the app was closed (checked once per launch).
      if (!_initialChecked) {
        _initialChecked = true;
        final initial = await messaging.getInitialMessage();
        if (initial != null) _opened(initial.data['type']);
      }
    } catch (e) {
      debugPrint('Portal notifications unavailable: $e');
    } finally {
      _starting = false;
    }
  }

  /// Unlinks this phone from the account that is signing out.
  static Future<void> stop() async {
    if (!_supported) return;
    _cancelSubscriptions();
    final token = _token;
    _uid = null;
    if (token == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('device_tokens')
          .doc(token)
          .set({'userId': null}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Could not unlink portal device: $e');
    }
  }

  static Future<void> _saveToken(String token) async {
    final uid = _uid;
    if (uid == null) return;
    await FirebaseFirestore.instance
        .collection('device_tokens')
        .doc(token)
        .set({
          'token': token,
          'platform': 'android',
          'app': 'portal',
          'userId': uid,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  static Future<void> _initLocal() async {
    if (_localReady) return;
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) => _opened(response.payload),
      onDidReceiveBackgroundNotificationResponse:
          _portalNotificationTapBackground,
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            _channelName,
            description: _channelDescription,
            importance: Importance.high,
          ),
        );
    _localReady = true;
  }

  static Future<void> _showLocal(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    await _local.show(
      id: Random.secure().nextInt(100000),
      title: notification.title,
      body: notification.body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDescription,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: message.data['type'],
    );
  }

  static void _opened(String? type) {
    if (type == null || type.isEmpty) return;
    // Re-set even when unchanged, so tapping the same kind twice still opens.
    openedType.value = null;
    openedType.value = type;
  }

  static void _cancelSubscriptions() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
  }
}
