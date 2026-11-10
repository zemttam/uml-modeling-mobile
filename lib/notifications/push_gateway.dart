// Push-notification platform gateway (push-notifications change). All
// Firebase / flutter_local_notifications work sits behind [PushGateway] so
// the coordinator logic is unit-testable with a fake (the same seam the
// socket client keeps via `diagramSocketConnectProvider`).
//
// Delivery model (design D1): the backend sends DATA-ONLY FCM messages; the
// app renders them through flutter_local_notifications on ONE code path in
// both the foreground and the background, and routes taps through
// AppLinkCoordinator using the payload's deep-link `url` (design D7).

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'notification_text.dart';

/// Result of requesting the Android POST_NOTIFICATIONS runtime permission.
enum PushPermission { granted, denied }

/// A parsed data-only push for project activity. `url` is the deep link
/// composed server-side (design D7) and is fed to AppLinkCoordinator on tap.
@immutable
class ProjectActivityPush {
  final String projectId;
  final String projectName;
  final String url;

  const ProjectActivityPush({
    required this.projectId,
    required this.projectName,
    required this.url,
  });

  /// Parses the backend's data payload: { projectName, projectId, url }.
  /// Null when the message is not a project-activity push.
  static ProjectActivityPush? fromData(Map<String, dynamic> data) {
    final projectId = data['projectId'];
    final projectName = data['projectName'];
    final url = data['url'];
    if (projectId is! String ||
        projectName is! String ||
        url is! String ||
        projectId.isEmpty ||
        url.isEmpty) {
      return null;
    }
    return ProjectActivityPush(
      projectId: projectId,
      projectName: projectName,
      url: url,
    );
  }
}

/// Platform seam: Firebase init, permission, token, message streams, local
/// notification rendering, and tap plumbing.
abstract class PushGateway {
  /// Idempotently initializes Firebase and the local-notifications plugin.
  Future<void> initialize();

  /// Requests the Android POST_NOTIFICATIONS runtime permission.
  Future<PushPermission> requestPermission();

  /// The current FCM registration token (null when unavailable).
  Future<String?> getToken();

  /// FCM token rotations: the app must re-register the new token.
  Stream<String> get onTokenRefresh;

  /// Registers the foreground-message handler. (Background messages are
  /// delivered to a top-level handler registered in main(); see
  /// [pushBackgroundHandler].)
  void onForegroundMessage(void Function(ProjectActivityPush push) handler);

  /// Renders the notification (foreground path; the background handler calls
  /// [showNotification] directly in its own isolate).
  Future<void> showNotification(ProjectActivityPush push);

  /// Registers the resumed-state tap handler: the user tapped a locally
  /// rendered notification while the app was alive.
  void onNotificationTap(void Function(Uri url) handler);

  /// The message that cold-started the app via a notification tap, if any.
  Future<ProjectActivityPush?> getInitialMessage();

  /// True when the app was cold-started by tapping a locally rendered
  /// notification; `url` is the notification's payload.
  Future<Uri?> launchedFromNotification();
}

/// Real gateway backed by firebase_messaging + flutter_local_notifications.
class FirebasePushGateway implements PushGateway {
  static const _channelId = 'project-activity';
  static const _channelName = 'Project activity';
  static const _channelDescription =
      'Notifications about guests modifying your projects';
  static const _notificationTitle = 'UMLmodeller';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final void Function(String message)? debugLog;
  bool _initialized = false;
  void Function(Uri url)? _tapHandler;

  FirebasePushGateway({this.debugLog});

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    await Firebase.initializeApp();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _localNotifications.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: _onNotificationResponse,
    );
    const channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: _channelDescription,
      importance: Importance.high,
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
    _initialized = true;
  }

  void _onNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    final uri = Uri.tryParse(payload);
    if (uri == null) return;
    _tapHandler?.call(uri);
  }

  @override
  Future<PushPermission> requestPermission() async {
    final settings = await FirebaseMessaging.instance.requestPermission(
      // The app is a read-only viewer: alerts suffice, no sound/vibration
      // customization is requested.
      alert: true,
      badge: true,
      sound: true,
    );
    final granted =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
    return granted ? PushPermission.granted : PushPermission.denied;
  }

  @override
  Future<String?> getToken() => FirebaseMessaging.instance.getToken();

  @override
  Stream<String> get onTokenRefresh => FirebaseMessaging.instance.onTokenRefresh;

  @override
  void onForegroundMessage(
      void Function(ProjectActivityPush push) handler) {
    FirebaseMessaging.onMessage.listen((message) {
      final push = ProjectActivityPush.fromData(message.data);
      if (push != null) handler(push);
    });
  }

  @override
  Future<void> showNotification(ProjectActivityPush push) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    // The payload IS the deep-link url: taps route through
    // AppLinkCoordinator (design D7) with no extra state.
    await _localNotifications.show(
      id: push.projectId.hashCode,
      title: _notificationTitle,
      body: projectActivityBody(push.projectName),
      notificationDetails: details,
      payload: push.url,
    );
  }

  @override
  void onNotificationTap(void Function(Uri url) handler) {
    _tapHandler = handler;
  }

  @override
  Future<ProjectActivityPush?> getInitialMessage() async {
    final message = await FirebaseMessaging.instance.getInitialMessage();
    if (message == null) return null;
    return ProjectActivityPush.fromData(message.data);
  }

  @override
  Future<Uri?> launchedFromNotification() async {
    final details =
        await _localNotifications.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    final payload = details.notificationResponse?.payload;
    if (payload == null || payload.isEmpty) return null;
    return Uri.tryParse(payload);
  }
}

/// Top-level background handler (firebase_messaging requires a top-level
/// function registered before runApp). Runs in a background isolate: it may
/// not touch the app's providers; it only renders the local notification.
/// The background isolate initializes the local-notifications plugin itself;
/// taps on background-rendered notifications are routed by the main isolate
/// (resumed tap callback or cold-start launch details).
@pragma('vm:entry-point')
Future<void> pushBackgroundHandler(RemoteMessage message) async {
  final push = ProjectActivityPush.fromData(message.data);
  if (push == null) return;
  try {
    // Firebase must be initialized in this isolate before plugin calls.
    await Firebase.initializeApp();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await FlutterLocalNotificationsPlugin().initialize(settings: settings);
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        FirebasePushGateway._channelId,
        FirebasePushGateway._channelName,
        channelDescription: FirebasePushGateway._channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    await FlutterLocalNotificationsPlugin().show(
      id: push.projectId.hashCode,
      title: FirebasePushGateway._notificationTitle,
      body: projectActivityBody(push.projectName),
      notificationDetails: details,
      payload: push.url,
    );
  } catch (_) {
    // Best-effort: a background delivery failure must never crash the app.
  }
}
