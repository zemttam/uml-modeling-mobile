// Push-notification coordination (push-notifications change, mobile side).
// Owns the app-level push lifecycle:
//   - permission request + FCM token registration with the CURRENT
//     environment's backend (spec: Device token registration);
//   - re-registration on FCM token rotation (spec: FCM token rotates);
//   - foreground/background/cold-start message rendering (design D1);
//   - tap routing through AppLinkCoordinator via the payload's url
//     (design D7).
//
// Registration and unregistration are BEST-EFFORT: a failure never blocks
// login/logout (the REST calls go through a dedicated client without the
// session-clearing 401 hook).

import 'dart:async';

import '../api/api_client.dart';
import '../auth/session.dart';
import '../environment/environment.dart';
import 'push_gateway.dart';

/// How the coordinator reaches the REST surface. Kept behind a typedef so
/// unit tests inject a client backed by a stub HTTP adapter.
typedef PushApiClientFactory = ApiRestClient Function(
  Environment environment,
  String token,
);

class PushNotificationCoordinator {
  final PushGateway gateway;
  final SessionState Function() sessionReader;
  final PushApiClientFactory apiFor;
  final Future<void> Function(Uri url) onTapUrl;

  bool _initialized = false;
  bool _permissionGranted = false;
  String? _registeredFcmToken;
  StreamSubscription<String>? _tokenRefreshSub;

  PushNotificationCoordinator({
    required this.gateway,
    required this.sessionReader,
    required this.apiFor,
    required this.onTapUrl,
  });

  /// Whether the last permission request was granted (observed by tests).
  bool get permissionGranted => _permissionGranted;

  /// The FCM token currently registered with the backend, if any (tests).
  String? get registeredFcmToken => _registeredFcmToken;

  /// One-time setup: gateway init, foreground-message rendering, tap routing
  /// (resumed + cold-start), token-rotation re-registration, and
  /// registration for an already-active session (cold start with a stored
  /// session). Safe to call repeatedly; failures are fail-open
  /// (notifications off, app unaffected).
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await gateway.initialize();
      gateway.onForegroundMessage(
          (push) => gateway.showNotification(push));
      gateway.onNotificationTap(onTapUrl);
      // Re-register whenever FCM rotates the token (spec: FCM token
      // rotates → the app re-registers and the stored token is replaced).
      _tokenRefreshSub = gateway.onTokenRefresh.listen((_) {
        unawaited(registerCurrentSession());
      });
      // Cold-start tap: the app was launched by tapping a locally rendered
      // notification — route the payload's url (spec: Tapping the
      // notification opens the project).
      final launchUrl = await gateway.launchedFromNotification();
      if (launchUrl != null) {
        await onTapUrl(launchUrl);
      }
      // A cold-start FCM message that opened the app directly is routed too.
      final initial = await gateway.getInitialMessage();
      if (initial != null) {
        await onTapUrl(Uri.parse(initial.url));
      }
      // Session already active (cold start with a stored session): ensure
      // this device is registered for the restored session's environment.
      await registerCurrentSession();
    } catch (_) {
      // Fail-open: an unavailable push stack must not break the app.
    }
  }

  /// Registers the FCM token with the current environment's backend for the
  /// current session (spec: Device token registration). Requests the
  /// Android notification permission as part of reaching the authenticated
  /// state; a denied permission skips registration without breaking usage.
  Future<void> registerCurrentSession() async {
    final session = sessionReader();
    final token = session.token;
    if (!session.isAuthenticated || token == null || token.isEmpty) return;
    try {
      final permission = await gateway.requestPermission();
      _permissionGranted = permission == PushPermission.granted;
      if (!_permissionGranted) return;
      final fcmToken = await gateway.getToken();
      if (fcmToken == null || fcmToken.isEmpty) return;
      final registered =
          await apiFor(session.environment, token).registerDeviceToken(fcmToken);
      if (!registered) return;
      _registeredFcmToken = fcmToken;
    } on ApiException {
      // Best-effort: registration failure never blocks the session.
    } catch (_) {
      // Fail-open on any gateway error (plugin unavailable, etc.).
    }
  }

  /// Removes this device's push registration from the given environment's
  /// backend, authenticated with the session token held BEFORE the session
  /// was cleared (the DELETE endpoint is JWT-guarded) — called best-effort
  /// during logout, after the session clear (spec: Logout unregisters the
  /// device). The FCM token is looked up from the gateway, falling back to
  /// the token registered earlier in this run.
  Future<void> unregisterSession(SessionState session) async {
    final token = session.token;
    if (!session.isAuthenticated || token == null || token.isEmpty) return;
    try {
      final fcmToken =
          _registeredFcmToken ?? await gateway.getToken() ?? '';
      if (fcmToken.isNotEmpty) {
        await apiFor(session.environment, token)
            .unregisterDeviceToken(fcmToken);
      }
    } on ApiException {
      // Best-effort: logout completes even when the request fails.
    } catch (_) {
      // Fail-open.
    } finally {
      _registeredFcmToken = null;
    }
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
  }
}
