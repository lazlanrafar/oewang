import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// The platform half of push: FCM and the local notification plugin. The
/// rules live in PushService; this is faked in tests.
abstract class PushMessaging {
  /// `ios` or `android`, as `POST /v1/device-tokens` names it.
  String get platform;

  /// Asks to show notifications. False when the person said no.
  Future<bool> requestPermission();

  /// This device's FCM token. A credential for pushing to it: never logged.
  Future<String?> token();

  Stream<String> get tokenRefresh;

  /// `data.route` of each push tapped while the app is running, in the
  /// background or the foreground.
  Stream<String?> get tapped;

  /// `data.route` of the push whose tap launched the app, if one did.
  Future<String?> launchedFrom();

  /// Shows a notification every day at [minute] after midnight, made by the
  /// phone itself. Replaces the one set before.
  Future<void> scheduleDaily({
    required int minute,
    required String title,
    required String body,
    required String route,
  });

  Future<void> cancelDaily();
}

class FirebasePushMessaging implements PushMessaging {
  final _local = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String?>.broadcast();
  Future<void>? _localReady;

  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  @override
  String get platform => Platform.isIOS ? 'ios' : 'android';

  @override
  Future<bool> requestPermission() async {
    final settings = await _fcm.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      return false;
    }
    await (_localReady ??= _initLocal());
    return true;
  }

  @override
  Future<String?> token() => _fcm.getToken();

  @override
  Stream<String> get tokenRefresh => _fcm.onTokenRefresh;

  @override
  late final Stream<String?> tapped = () {
    FirebaseMessaging.onMessageOpenedApp.map(_route).listen(_taps.add);
    return _taps.stream;
  }();

  @override
  Future<String?> launchedFrom() async {
    final message = await _fcm.getInitialMessage();
    if (message != null) return _route(message);
    // A foreground notification this app showed, tapped after it was closed.
    final details = await _local.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp ?? false
        ? details!.notificationResponse?.payload
        : null;
  }

  Future<void> _initLocal() async {
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        // Permission was asked through FCM already.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) => _taps.add(r.payload),
    );
    // Made up front, not on the first foreground push: FCM shows background
    // pushes in the manifest's default channel, and falls back to
    // "Miscellaneous" while that channel does not exist.
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);
    if (Platform.isIOS) {
      // On iOS the Firebase plugin decides for every notification, the daily
      // reminder included, and hides them all while the app is open unless
      // told otherwise. Told so, it shows a push itself.
      await _fcm.setForegroundNotificationPresentationOptions(
        alert: true,
        sound: true,
      );
    } else {
      FirebaseMessaging.onMessage.listen(_showForeground);
    }
  }

  /// On Android FCM shows nothing while the app is open; the local plugin
  /// does, with the route as its payload so a tap opens the same screen.
  Future<void> _showForeground(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    await _local.show(
      id: message.messageId?.hashCode ?? message.hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: _route(message),
    );
  }

  // shortcut: the time is fixed in UTC, so after a clock change (DST or
  // travel) it is off until the app next opens and PushService sets it again.
  // Take the zone from flutter_timezone if that matters.
  @override
  Future<void> scheduleDaily({
    required int minute,
    required String title,
    required String body,
    required String route,
  }) {
    final now = DateTime.now();
    DateTime at(int day) =>
        DateTime(now.year, now.month, day, minute ~/ 60, minute % 60);
    final today = at(now.day);
    return _local.zonedSchedule(
      id: _dailyId,
      scheduledDate: tz.TZDateTime.from(
        today.isAfter(now) ? today : at(now.day + 1),
        tz.UTC,
      ),
      title: title,
      body: body,
      payload: route,
      matchDateTimeComponents: DateTimeComponents.time,
      // A few minutes late is fine, and exact alarms need a permission.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'oewang_channel_reminder',
          'Daily reminder',
          channelDescription: 'A daily reminder to record transactions',
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  @override
  Future<void> cancelDaily() => _local.cancel(id: _dailyId);

  static const _dailyId = 1;

  /// Also named in AndroidManifest.xml as FCM's default channel.
  static const _channel = AndroidNotificationChannel(
    'oewang_channel_default',
    'General Notifications',
    description: 'Receipts, imports, budgets and invitations',
    importance: Importance.high,
  );

  static String? _route(RemoteMessage message) =>
      message.data['route'] as String?;
}
