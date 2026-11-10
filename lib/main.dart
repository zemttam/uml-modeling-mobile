// App entry (main.dart): bootstrap restores the last-used environment,
// its stored session, and the persisted locale BEFORE the first route
// resolves (design D5 cold-start gate), then mounts the router.

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_client.dart';
import 'auth/session.dart';
import 'auth/session_store.dart';
import 'i18n/app_i18n.dart';
import 'i18n/locale_provider.dart';
import 'notifications/push_gateway.dart';
import 'notifications/push_notification_service.dart';
import 'router/app_links.dart';
import 'router/app_router.dart';

/// Push gateway seam: overridden at bootstrap with the real Firebase
/// gateway. Defaults to null (widget tests / platforms without the push
/// stack) so the app runs without notifications.
final pushGatewayProvider = Provider<PushGateway?>((ref) => null);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Background push handler must be registered before runApp
  // (firebase_messaging contract). Best-effort: platforms without the push
  // stack (e.g. the linux desktop harness) keep working without
  // notifications (fail-open).
  try {
    FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
  } catch (_) {}

  // Storage backend (real secure storage + shared_preferences).
  final prefs = await SharedPreferences.getInstance();
  final sessionStore = SecureSessionStore(
    sharedPreferences: prefs,
  );
  final localeStorage = SharedPreferencesLocaleStorage(prefs);

  // Cold-start gate: restore environment + session + locale first, so an
  // authenticated relaunch never flashes Login (design D5).
  final initialSession = await bootstrapSession(sessionStore);
  final initialLocale = await localeStorage.read() ?? AppLocale.en;

  runApp(
    ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(sessionStore),
        initialSessionProvider.overrideWithValue(initialSession),
        localeStorageProvider.overrideWithValue(localeStorage),
        initialLocaleProvider.overrideWithValue(initialLocale),
        pushGatewayProvider.overrideWithValue(FirebasePushGateway()),
      ],
      child: const UmlViewerApp(),
    ),
  );
}

class UmlViewerApp extends ConsumerStatefulWidget {
  const UmlViewerApp({super.key});

  @override
  ConsumerState<UmlViewerApp> createState() => _UmlViewerAppState();
}

class _UmlViewerAppState extends ConsumerState<UmlViewerApp>
    with WidgetsBindingObserver {
  AppLinkCoordinator? _linkCoordinator;
  PushNotificationCoordinator? _push;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _linkCoordinator = AppLinkCoordinator(
      navigate: (location) async {
        ref.read(appRouterProvider).go(location);
      },
      switchEnvironment: (environment) =>
          ref.read(sessionProvider.notifier).switchEnvironment(environment),
    );
    _setupPushNotifications();
  }

  // Push lifecycle (push-notifications change): the coordinator exists only
  // when a push gateway is configured (bootstrap override; widget tests run
  // without one). Session transitions drive registration: login/signup
  // registers the FCM token with the new environment's backend; logout
  // unregisters best-effort AFTER the session clear, using the pre-clear
  // token (the DELETE endpoint is JWT-guarded).
  void _setupPushNotifications() {
    final gateway = ref.read(pushGatewayProvider);
    if (gateway == null) return;
    final linkCoordinator = _linkCoordinator;
    if (linkCoordinator == null) return;
    final push = PushNotificationCoordinator(
      gateway: gateway,
      sessionReader: () => ref.read(sessionProvider),
      apiFor: (environment, token) => ApiRestClient(
        environment: environment,
        currentToken: () => token,
      ),
      onTapUrl: (url) => linkCoordinator.handle(url),
    );
    _push = push;
    unawaited(push.initialize());
    ref.listenManual<SessionState>(
      sessionProvider,
      (previous, next) => _onSessionChanged(previous, next),
    );
  }

  void _onSessionChanged(SessionState? previous, SessionState next) {
    final push = _push;
    if (push == null || previous == null) return;
    if (!previous.isAuthenticated && next.isAuthenticated) {
      // Login/signup success: register with the new environment's backend
      // (permission prompt included, spec: Device token registration).
      unawaited(push.registerCurrentSession());
    } else if (previous.isAuthenticated && !next.isAuthenticated) {
      // Drawer logout (or a cleared session): unregister AFTER the session
      // clear with the pre-clear token (spec: Logout unregisters the
      // device). Best-effort — logout completes regardless.
      unawaited(push.unregisterSession(previous));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _push?.dispose();
    super.dispose();
  }

  // Deep links delivered while the app is running (Android VIEW intents).
  @override
  Future<bool> didPushRouteInformation(
      RouteInformation routeInformation) async {
    await _linkCoordinator?.handle(routeInformation.uri);
    return true; // the coordinator drives the router explicitly
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'UMLmodeller',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      themeMode: ThemeMode.system,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
    );
  }

  /// Material 3 surface colors; the canvas palette (theme.css values) is
  /// resolved independently per brightness inside DiagramCanvas.
  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF2563EB),
      brightness: brightness,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: scheme.surface,
    );
  }
}
