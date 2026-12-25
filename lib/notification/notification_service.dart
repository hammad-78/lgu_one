import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:lgu_one/auth/lgu_email_gate.dart';
import 'package:lgu_one/ventures/share_idea_screen.dart';
import 'package:lgu_one/ventures/ventures_screen.dart';
import 'package:lgu_one/Lost_Found/listing_screen.dart';
import 'package:lgu_one/jobs/jobs_board_screen.dart';
import 'package:lgu_one/news_section/news_detail_screen.dart';
import 'package:lgu_one/news_section/news_model.dart';
import 'package:lgu_one/timetable/alarm_screen.dart';
import 'package:lgu_one/timetable/class_alarms.dart';
import 'package:lgu_one/timetable/timetable_screen.dart';

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse notificationResponse) {
  ClassAlarms.onAction(notificationResponse);
}

class NotificationService {
  static const _esocietyIdeaType = 'esociety_idea';
  static const _androidChannelId = 'high_importance_channel';
  static const _androidChannelName = 'High Importance Notifications';
  static const _androidChannelDescription =
      'Important updates from LGU Connect.';

  FirebaseMessaging messaging = FirebaseMessaging.instance;
  bool _isRequestingPermission = false;
  static bool _launchChecked = false;
  static final Set<int> _openAlarms = {};

  static final FlutterLocalNotificationsPlugin
  _flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

  /// Returns true if notification permission is currently granted.
  Future<bool> isNotificationPermissionGranted() async {
    final status = await Permission.notification.status;
    return status.isGranted;
  }

  /// Requests notification permission.
  ///
  /// This only requests the permission. Opening the system settings page is
  /// handled by the calling screen (see HomeScreen._enableNotifications), so
  /// settings never open unexpectedly at app launch.
  Future<bool> requestNotificationPermission() async {
    if (_isRequestingPermission) return false;
    _isRequestingPermission = true;

    try {
      final status = await Permission.notification.status;
      if (status.isGranted) return true;
      if (status.isPermanentlyDenied) return false;

      if (Platform.isAndroid) {
        final updated = await Permission.notification.request();
        return updated.isGranted;
      }

      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (e) {
      debugPrint("Error requesting permission: $e");
      return false;
    } finally {
      _isRequestingPermission = false;
    }
  }

  Future<void> initLocalNotification(BuildContext context) async {
    const AndroidInitializationSettings androidInitializationSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    final InitializationSettings initializationSettings =
        InitializationSettings(android: androidInitializationSettings);

    await _flutterLocalNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        debugPrint("Notification tapped: ${response.payload}");
        handleMessageByPayload(context, response.payload);
      },
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    // Android notification channels are persistent. Create one stable channel
    // that matches the channel configured for FCM in AndroidManifest.xml.
    final androidImplementation = _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidImplementation?.createNotificationChannel(
      const AndroidNotificationChannel(
        _androidChannelId,
        _androidChannelName,
        description: _androidChannelDescription,
        importance: Importance.high,
      ),
    );

    ClassAlarms.start();
    debugPrint("Local notifications initialized");
  }

  void firebaseInit(BuildContext context) {
    FirebaseMessaging.onMessage.listen((message) {
      debugPrint("Message title: ${message.notification?.title}");
      debugPrint("Message body: ${message.notification?.body}");
      debugPrint("Message data: ${message.data.toString()}");
      debugPrint("Message data Type: ${message.data['type']}");
      debugPrint("Message data id: ${message.data['id']}");

      showNotification(message);
    });
  }

  static Future<void> showNotification(RemoteMessage message) async {
    debugPrint("showNotification called: ${message.notification?.title}");
    final int id = Random.secure().nextInt(100000);
    // News carries a picture. In the background Android shows it itself;
    // in the foreground this local notification shows it.
    final picture = await _downloadPicture(message.data['image']);
    final body = message.notification?.body;
    final AndroidNotificationDetails androidNotificationDetails =
        AndroidNotificationDetails(
          _androidChannelId,
          _androidChannelName,
          channelDescription: _androidChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          ticker: 'ticker',
          largeIcon: picture == null ? null : ByteArrayAndroidBitmap(picture),
          styleInformation: picture == null
              ? BigTextStyleInformation(body ?? '')
              : BigPictureStyleInformation(
                  ByteArrayAndroidBitmap(picture),
                  hideExpandedLargeIcon: true,
                  summaryText: body,
                ),
        );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidNotificationDetails,
    );

    await _flutterLocalNotificationsPlugin.show(
      id: id,
      title: message.notification?.title,
      body: body,
      notificationDetails: notificationDetails,
      payload: jsonEncode({
        'type': message.data['type'],
        if (message.data['id'] != null) 'id': message.data['id'],
      }),
    );
  }

  /// Downloads a notification picture, or null if there is none, it is too
  /// big (over 2 MB) or it can't be fetched within a few seconds.
  static Future<Uint8List?> _downloadPicture(String? url) async {
    final uri = Uri.tryParse(url?.trim() ?? '');
    if (uri == null || uri.scheme != 'https') return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final response = await (await client.getUrl(
        uri,
      )).close().timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 8))) {
        builder.add(chunk);
        if (builder.length > 2 * 1024 * 1024) return null;
      }
      return builder.takeBytes();
    } catch (e) {
      debugPrint('Could not load notification picture: $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> getDeviceToken() async {
    String? token = await messaging.getToken();
    if (token != null) {
      debugPrint("Device Token: $token");
      await _saveTokenToFirestore(token);
    } else {
      debugPrint("FCM token is null — permission may not be granted");
    }
    return token;
  }

  Future<void> _saveTokenToFirestore(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    await FirebaseFirestore.instance
        .collection('device_tokens')
        .doc(token) // token as doc ID = auto deduplication
        .set(
          {
            'token': token,
            'createdAt': FieldValue.serverTimestamp(),
            'platform': Platform.operatingSystem, // 'android' or 'ios'
            // Only set when someone is signed in: at launch the session may
            // not be restored yet, and writing null here would unlink the
            // student. Sign-out clears it through linkTokenToUser(null).
            if (user != null) 'userId': user.uid,
          },
          SetOptions(merge: true),
        ); // merge so createdAt isn't overwritten on refresh
  }

  /// Points this device's token at [uid] (or at nobody when null), so
  /// personal notifications such as Venture Hub meeting times reach the
  /// signed-in student or society member and stop after they sign out. Never prompts for permission.
  static Future<void> linkTokenToUser(String? uid) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) return;
      await FirebaseFirestore.instance
          .collection('device_tokens')
          .doc(token)
          .set({
            'token': token,
            'platform': Platform.operatingSystem,
            'userId': uid,
          }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Could not link device token: $e');
    }
  }

  void isTokenRefreshed() {
    // Keeps this device linked to whoever is signed in, including a session
    // restored at launch, so personal notifications (Venture Hub meeting
    // times) reach students who signed in before or on another app run.
    FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) linkTokenToUser(user.uid);
    });
    messaging.onTokenRefresh.listen((newToken) {
      debugPrint("Token Refresh: $newToken");
      _saveTokenToFirestore(newToken);
    });
  }

  /// Opens the screen a notification is about. Lost & Found, Ventures and the
  /// timetable need a signed-in student, so those ask for sign-in first.
  static Future<void> _openForType(
    BuildContext context,
    String? type, [
    String? id,
  ]) async {
    if (type == 'news') {
      await _openNews(context, id);
      return;
    }
    if (type == 'ventures_promo') {
      await _openVenturesPromo(context, id);
      return;
    }
    final (Widget? screen, bool studentOnly) = switch (type) {
      _esocietyIdeaType => (
        const VenturesScreen(initialTab: VenturesTab.mine),
        true,
      ),
      'collaboration' => (const VenturesScreen(), true),
      'lost_found' => (const ListingsScreen(), true),
      // Approval or rejection of the student's own post.
      'lost_found_mine' => (const ListingsScreen(showMine: true), true),
      'jobs' => (const JobsBoardScreen(), false),
      'timetable' => (const TimetableScreen(), true),
      _ => (null, false),
    };
    if (screen == null) return;
    if (studentOnly && !await LguEmailGate.ensureVerified(context)) return;
    if (!context.mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  /// The Ventures promotion: [action] 'share' opens the idea form (which can
  /// also send it to the Entrepreneurship Society), anything else the board.
  static Future<void> _openVenturesPromo(
    BuildContext context,
    String? action,
  ) async {
    if (!await LguEmailGate.ensureVerified(context)) return;
    if (!context.mounted) return;
    final student = FirebaseAuth.instance.currentUser;
    if (action == 'share' && student != null) {
      await shareIdea(context, student);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const VenturesScreen()),
    );
  }

  /// Opens the news item [id], if it still exists.
  static Future<void> _openNews(BuildContext context, String? id) async {
    if (id == null || id.isEmpty) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('news')
          .doc(id)
          .get();
      if (!doc.exists || !context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => NewsDetailScreen(news: NewsModel.fromDocument(doc)),
        ),
      );
    } catch (e) {
      debugPrint('Could not open news $id: $e');
    }
  }

  /// A local notification's payload: JSON with type and id, or (older
  /// notifications) just the type.
  Future<void> handleMessageByPayload(
    BuildContext context,
    String? payload,
  ) async {
    final alarm = ClassAlarm.fromPayload(payload);
    if (alarm != null) {
      // Tapping a ringing notification again.
      if (!_openAlarms.add(alarm.id)) return;
      final navigator = Navigator.of(context);
      late final PageRoute<void> route;
      route = PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => AlarmScreen(
          alarm: alarm,
          // Not pop: a second alarm may be on top.
          onDone: () {
            if (route.isActive) navigator.removeRoute(route);
          },
        ),
      );
      await navigator.push(route);
      _openAlarms.remove(alarm.id);
      return;
    }
    String? type = payload;
    String? id;
    try {
      final decoded = jsonDecode(payload ?? '');
      if (decoded is Map) {
        type = decoded['type']?.toString();
        id = decoded['id']?.toString();
      }
    } catch (_) {}
    return _openForType(context, type, id);
  }

  Future<void> handleMessage(BuildContext context, RemoteMessage message) =>
      _openForType(context, message.data['type'], message.data['id']);

  Future<void> setupInteractMessage(BuildContext context) async {
    // terminated state
    RemoteMessage? initialMessage = await FirebaseMessaging.instance
        .getInitialMessage();
    if (initialMessage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          handleMessage(context, initialMessage);
        }
      });
    }

    // Also terminated: a notification shown while the app was open, tapped
    // after it was closed. Android keeps reporting it, so check once.
    if (!kIsWeb && !_launchChecked) {
      _launchChecked = true;
      final launch = await _flutterLocalNotificationsPlugin
          .getNotificationAppLaunchDetails();
      if (launch != null &&
          launch.didNotificationLaunchApp &&
          // main() shows a ringing alarm before the app starts.
          ClassAlarm.fromPayload(launch.notificationResponse?.payload) ==
              null &&
          context.mounted) {
        handleMessageByPayload(context, launch.notificationResponse?.payload);
      }
    }

    // background state
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      if (context.mounted) {
        handleMessage(context, message);
      }
    });
  }
}
