// Tests for per-environment session realms (task 2.2): a token stored for
// one environment must not surface as another environment's session, and
// session lifecycle operations hit only the active environment's realm.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/auth/session.dart';
import 'package:mobile/auth/session_store.dart';
import 'package:mobile/environment/environment.dart';

ProviderContainer _container(SessionStore store, SessionState initial) {
  return ProviderContainer(
    overrides: [
      sessionStoreProvider.overrideWithValue(store),
      initialSessionProvider.overrideWithValue(initial),
    ],
  );
}

void main() {
  test('a token stored for one environment does not surface as another '
      'environment\'s session', () async {
    final store = InMemorySessionStore();
    final container = _container(
      store,
      const SessionState(environment: Environment.production),
    );
    addTearDown(container.dispose);

    // Login into the LAN realm.
    final ses = container.read(sessionProvider.notifier);
    await ses.switchEnvironment(Environment.lan);
    await ses.applyAuthSuccess('lan-token', username: 'lanUser');
    expect(container.read(sessionProvider).isAuthenticated, isTrue);
    expect(store.tokens[Environment.lan.name], 'lan-token');

    // Switching to production must not reuse the LAN session.
    await ses.switchEnvironment(Environment.production);
    expect(container.read(sessionProvider).isAuthenticated, isFalse);
    expect(container.read(sessionProvider).token, isNull);
    expect(store.tokens[Environment.production.name], isNull);

    // Switching back to LAN restores the still-stored LAN session.
    await ses.switchEnvironment(Environment.lan);
    expect(container.read(sessionProvider).token, 'lan-token');
    expect(container.read(sessionProvider).username, 'lanUser');
  });

  test('logout clears only the current environment\'s stored session',
      () async {
    final store = InMemorySessionStore();
    final container = _container(
      store,
      const SessionState(environment: Environment.production),
    );
    addTearDown(container.dispose);

    final ses = container.read(sessionProvider.notifier);
    await ses.applyAuthSuccess('prod-token', username: 'prodUser');
    await ses.logout();
    expect(store.tokens[Environment.production.name], isNull);
    expect(container.read(sessionProvider).isAuthenticated, isFalse);
  });

  test('applyAuthSuccess stores username with the token in the realm',
      () async {
    final store = InMemorySessionStore();
    final container = _container(
      store,
      const SessionState(environment: Environment.localhost),
    );
    addTearDown(container.dispose);

    await container.read(sessionProvider.notifier).applyAuthSuccess(
          'local-token',
          username: 'localUser',
        );
    final stored = await store.readSession(Environment.localhost);
    expect(stored?.token, 'local-token');
    expect(stored?.username, 'localUser');
    expect(container.read(sessionProvider).isAuthenticated, isTrue);
  });

  test('switchEnvironment persists the last-used environment', () async {
    final store = InMemorySessionStore();
    final container = _container(
      store,
      const SessionState(environment: Environment.production),
    );
    addTearDown(container.dispose);

    await container
        .read(sessionProvider.notifier)
        .switchEnvironment(Environment.localhost);
    expect(store.lastEnvironment, Environment.localhost);
  });
}
