// Tests for the environment resolver (task 2.1):_host→API-base map,
// deep-link parsing, and the last-used/default cold-start bootstrap.

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/auth/session.dart';
import 'package:mobile/auth/session_store.dart';
import 'package:mobile/environment/environment.dart';

void main() {
  group('host → API base URL mapping (design D2)', () {
    test('production host maps to the Render backend', () {
      expect(
        Environment.fromHost('uml-modeling-frontend.vercel.app'),
        Environment.production,
      );
      expect(
        Environment.production.apiBase,
        'https://uml-modeling-backend.onrender.com',
      );
    });

    test('LAN host maps to the LAN backend', () {
      expect(Environment.fromHost('192.168.0.25'), Environment.lan);
      expect(Environment.lan.apiBase, 'http://192.168.0.25:3030');
    });

    test('localhost hosts map to the emulator-dev backend', () {
      expect(Environment.fromHost('localhost'), Environment.localhost);
      expect(Environment.fromHost('10.0.2.2'), Environment.localhost);
      expect(Environment.localhost.apiBase, 'http://10.0.2.2:3030');
    });

    test('an unknown host falls back to production', () {
      expect(Environment.fromHost('evil.example.com'), Environment.production);
      expect(Environment.fromHost(''), Environment.production);
    });

    test('host matching is case/space insensitive', () {
      expect(Environment.fromHost('LOCALHOST'), Environment.localhost);
      expect(Environment.fromHost(' 192.168.0.25 '), Environment.lan);
    });

    test('link ports are ignored by the mapping', () {
      // Intent filters omit android:port; the env depends on host only.
      final uri = Uri.parse('http://192.168.0.25:3000/project/abc');
      expect(Environment.fromLink(uri), Environment.lan);
      final prod =
          Uri.parse('https://uml-modeling-frontend.vercel.app:443/project/abc');
      expect(Environment.fromLink(prod), Environment.production);
    });
  });

  group('deep link parsing', () {
    test('extracts /project/<id> targets', () {
      expect(
        Environment.projectIdFromLink(
          Uri.parse('https://uml-modeling-frontend.vercel.app/project/abc123'),
        ),
        'abc123',
      );
      expect(
        Environment.projectIdFromLink(
          Uri.parse('http://10.0.2.2:3000/project/xyz'),
        ),
        'xyz',
      );
    });

    test('returns null for non-project links', () {
      expect(
        Environment.projectIdFromLink(
          Uri.parse('https://uml-modeling-frontend.vercel.app/dashboard'),
        ),
        isNull,
      );
      expect(
        Environment.projectIdFromLink(
          Uri.parse('https://uml-modeling-frontend.vercel.app'),
        ),
        isNull,
      );
    });
  });

  group('cold-start environment bootstrap', () {
    test('defaults to production with no stored environment', () async {
      final store = InMemorySessionStore();
      final state = await bootstrapSession(store);
      expect(state.environment, Environment.production);
      expect(state.isAuthenticated, isFalse);
    });

    test('resumes the last-used environment and its stored session',
        () async {
      final store = InMemorySessionStore();
      await store.writeLastEnvironment(Environment.lan);
      await store.writeSession(Environment.lan, 'lan-token',
          username: 'lanUser');
      // a production session exists but must NOT be picked up
      await store.writeSession(Environment.production, 'prod-token',
          username: 'prodUser');

      final state = await bootstrapSession(store);
      expect(state.environment, Environment.lan);
      expect(state.token, 'lan-token');
      expect(state.username, 'lanUser');
    });

    test('resuming an environment without a session yields anonymous state',
        () async {
      final store = InMemorySessionStore();
      await store.writeLastEnvironment(Environment.localhost);
      final state = await bootstrapSession(store);
      expect(state.environment, Environment.localhost);
      expect(state.isAuthenticated, isFalse);
    });
  });
}
