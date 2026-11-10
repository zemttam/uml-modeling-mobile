// Unit tests for PushNotificationCoordinator (push-notifications change).
// The gateway is faked (PushGateway seam); HTTP is stubbed with a Dio
// adapter capturing method/path/body so the registration contract with
// POST/DELETE /notifications/device-tokens is asserted verbatim.

import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/api/api_client.dart';
import 'package:mobile/auth/session.dart';
import 'package:mobile/environment/environment.dart';
import 'package:mobile/notifications/notification_text.dart';
import 'package:mobile/notifications/push_gateway.dart';
import 'package:mobile/notifications/push_notification_service.dart';

/// Records every request routed through [send] and replies with a canned
/// status code.
class _StubAdapter implements HttpClientAdapter {
  final List<({String method, String path, dynamic body})> requests = [];
  int statusCode = 200;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add((
      method: options.method,
      path: options.uri.path,
      body: options.data,
    ));
    return ResponseBody.fromString('{}', statusCode);
  }
}

/// Fully scripted PushGateway: nothing touches Firebase or the platform
/// channel.
class _FakeGateway implements PushGateway {
  final StreamController<String> tokenRefresh =
      StreamController<String>.broadcast();
  final StreamController<ProjectActivityPush> foreground =
      StreamController<ProjectActivityPush>.broadcast();
  final List<ProjectActivityPush> shown = [];
  void Function(Uri url)? tapHandler;
  PushPermission permission = PushPermission.granted;
  String? token = 'fcm-token-1';
  Uri? launchUrl;
  ProjectActivityPush? initialMessage;
  Object? initializeError;

  @override
  Future<void> initialize() async {
    if (initializeError != null) throw initializeError!;
  }

  @override
  Future<PushPermission> requestPermission() async => permission;

  @override
  Future<String?> getToken() async => token;

  @override
  Stream<String> get onTokenRefresh => tokenRefresh.stream;

  @override
  void onForegroundMessage(void Function(ProjectActivityPush push) handler) {
    foreground.stream.listen(handler);
  }

  @override
  Future<void> showNotification(ProjectActivityPush push) async {
    shown.add(push);
  }

  @override
  void onNotificationTap(void Function(Uri url) handler) {
    tapHandler = handler;
  }

  @override
  Future<ProjectActivityPush?> getInitialMessage() async => initialMessage;

  @override
  Future<Uri?> launchedFromNotification() async => launchUrl;
}

const _push = ProjectActivityPush(
  projectId: 'p1',
  projectName: 'Demo',
  url: 'https://app.example.com/project/p1',
);

void main() {
  late _FakeGateway gateway;
  late _StubAdapter adapter;
  late PushNotificationCoordinator coordinator;
  final routedUrls = <Uri>[];

  void build(SessionState session) {
    coordinator = PushNotificationCoordinator(
      gateway: gateway,
      sessionReader: () => session,
      apiFor: (environment, token) => ApiRestClient(
        environment: environment,
        currentToken: () => token,
        dio: Dio()..httpClientAdapter = adapter,
        apiBaseOverride: 'https://backend.test/api',
      ),
      onTapUrl: (url) async => routedUrls.add(url),
    );
  }

  setUp(() {
    gateway = _FakeGateway();
    adapter = _StubAdapter();
    routedUrls.clear();
  });

  group('registration', () {
    test('granted permission registers the token on login', () async {
      build(const SessionState(
        environment: Environment.production,
        token: 'jwt-1',
      ));
      await coordinator.registerCurrentSession();

      expect(coordinator.permissionGranted, isTrue);
      expect(coordinator.registeredFcmToken, 'fcm-token-1');
      expect(adapter.requests, hasLength(1));
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/api/notifications/device-tokens');
      expect(request.body, {'token': 'fcm-token-1'});
    });

    test('denied permission skips registration', () async {
      gateway.permission = PushPermission.denied;
      build(const SessionState(
        environment: Environment.production,
        token: 'jwt-1',
      ));
      await coordinator.registerCurrentSession();

      expect(coordinator.permissionGranted, isFalse);
      expect(coordinator.registeredFcmToken, isNull);
      expect(adapter.requests, isEmpty);
    });

    test('unauthenticated session skips everything', () async {
      build(const SessionState(environment: Environment.production));
      await coordinator.registerCurrentSession();
      expect(adapter.requests, isEmpty);
    });

    test('registration failure is best-effort (no throw)', () async {
      adapter.statusCode = 500;
      build(const SessionState(
        environment: Environment.production,
        token: 'jwt-1',
      ));
      await coordinator.registerCurrentSession();
      expect(coordinator.registeredFcmToken, isNull);
      expect(adapter.requests, hasLength(1));
    });
  });

  group('token rotation', () {
    test('re-registers with the new token on refresh', () async {
      build(const SessionState(
        environment: Environment.production,
        token: 'jwt-1',
      ));
      await coordinator.initialize();
      await coordinator.registerCurrentSession();
      adapter.requests.clear();

      gateway.token = 'fcm-token-2';
      gateway.tokenRefresh.add('fcm-token-2');
      await pumpEventQueue(times: 20);

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.body, {'token': 'fcm-token-2'});
      expect(coordinator.registeredFcmToken, 'fcm-token-2');
    });
  });

  group('unregistration on logout', () {
    test('uses the pre-clear JWT and the registered token', () async {
      build(const SessionState(
        environment: Environment.production,
        token: 'jwt-1',
      ));
      await coordinator.registerCurrentSession();
      adapter.requests.clear();

      // The session was already cleared; the coordinator receives the
      // PRE-clear state.
      await coordinator.unregisterSession(const SessionState(
        environment: Environment.production,
        token: 'jwt-1',
      ));

      expect(adapter.requests, hasLength(1));
      final request = adapter.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, '/api/notifications/device-tokens');
      expect(request.body, {'token': 'fcm-token-1'});
      expect(coordinator.registeredFcmToken, isNull);
    });
  });

  group('message rendering + taps', () {
    test('foreground message renders a local notification with the '
        'fixed Spanish body', () async {
      build(const SessionState(environment: Environment.production));
      await coordinator.initialize();
      gateway.foreground.add(_push);
      await Future<void>.delayed(Duration.zero);

      expect(gateway.shown, hasLength(1));
      expect(projectActivityBody('Demo'), 'Tu proyecto Demo está siendo '
          'modificado.');
    });

    test('resumed-state tap routes the payload url', () async {
      build(const SessionState(environment: Environment.production));
      await coordinator.initialize();
      final handler = gateway.tapHandler;
      if (handler != null) handler(Uri.parse(_push.url));
      expect(routedUrls, [Uri.parse(_push.url)]);
    });

    test('cold-start via local notification tap routes on initialize',
        () async {
      gateway.launchUrl = Uri.parse(_push.url);
      build(const SessionState(environment: Environment.production));
      await coordinator.initialize();
      expect(routedUrls, [Uri.parse(_push.url)]);
    });

    test('gateway failure at initialize is fail-open', () async {
      gateway.initializeError = StateError('no firebase');
      build(const SessionState(
        environment: Environment.production,
        token: 'jwt-1',
      ));
      // Must not throw and must not leave the app unusable.
      await coordinator.initialize();
      expect(gateway.shown, isEmpty);
    });
  });
}
