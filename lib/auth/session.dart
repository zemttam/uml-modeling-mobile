// Current-session state (task 2.2): environment + per-environment token
// and username. The controller is constructed from the session restored
// synchronously at bootstrap (before the first route resolves, design D5)
// and applies login/signup success, logout, and expired-token cleanup.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../environment/environment.dart';
import 'session_store.dart';

class SessionState {
  final Environment environment;
  final String? token;
  final String? username;

  const SessionState({
    required this.environment,
    this.token,
    this.username,
  });

  bool get isAuthenticated => token != null && token!.isNotEmpty;
}

/// Overridden at bootstrap with the pre-loaded state.
final initialSessionProvider = Provider<SessionState>(
  (ref) => const SessionState(environment: Environment.production),
);

/// Overridden at bootstrap with the real (secure) store; tests substitute
/// [InMemorySessionStore].
final sessionStoreProvider = Provider<SessionStore>(
  (ref) => throw UnimplementedError(
      'sessionStoreProvider must be overridden at bootstrap'),
);

final sessionProvider =
    NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);

/// Cold-start restore (task 2.1): resumes the last-used environment,
/// defaulting to production, and loads that environment's stored session.
/// Runs before the first route resolves (design D5).
Future<SessionState> bootstrapSession(SessionStore store) async {
  final lastEnv = await store.readLastEnvironment();
  final environment =
      lastEnv ?? Environment.production;
  final stored = await store.readSession(environment);
  return SessionState(
    environment: environment,
    token: stored?.token,
    username: stored?.username,
  );
}

class SessionController extends Notifier<SessionState> {
  @override
  SessionState build() => ref.watch(initialSessionProvider);

  /// Switches the active environment: session realm follows the
  /// environment, the previously stored session (if any) is reloaded, and
  /// the choice becomes the last-used environment for the next cold start.
  Future<void> switchEnvironment(Environment environment) async {
    final store = ref.read(sessionStoreProvider);
    final stored = await store.readSession(environment);
    await store.writeLastEnvironment(environment);
    state = SessionState(
      environment: environment,
      token: stored?.token,
      username: stored?.username,
    );
  }

  /// Called on successful login/signup: stores the returned JWT and
  /// username in the current environment's realm.
  Future<void> applyAuthSuccess(
    String token, {
    String? username,
  }) async {
    final store = ref.read(sessionStoreProvider);
    await store.writeSession(
      state.environment,
      token,
      username: username,
    );
    state = SessionState(
      environment: state.environment,
      token: token,
      username: username ?? state.username,
    );
  }

  /// Drawer logout: clears only this environment's stored session
  /// (server-side JWTs are stateless, so other devices stay logged in).
  Future<void> logout() async {
    final store = ref.read(sessionStoreProvider);
    await store.clearSession(state.environment);
    state = SessionState(environment: state.environment);
  }

  /// Stored token discarded without clearing the realm (startup /auth/me
  /// rejection and any 401): returns to an anonymous session so protected
  /// routes redirect to Login.
  Future<void> clearSession() async {
    final store = ref.read(sessionStoreProvider);
    await store.clearSession(state.environment);
    state = SessionState(environment: state.environment);
  }
}
