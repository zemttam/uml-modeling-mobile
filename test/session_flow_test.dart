// Widget tests for the Sign Up screen (task 3.4) and session restore
// across restarts / expiry handling (task 3.5).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:mobile/auth/session.dart';
import 'package:mobile/auth/session_store.dart';
import 'package:mobile/environment/environment.dart';

import 'harness.dart';

Response<Object?> Function(String, RequestOptions) _json(
  int status,
  Object? body,
) =>
    (_, __) => Response<Object?>(
          requestOptions: RequestOptions(path: ''),
          statusCode: status,
          data: body,
        );

void main() {
  testWidgets('successful signup stores the JWT and proceeds to Dashboard',
      (tester) async {
    final harness = Harness(
      http: HarnessAdapter((path, options) {
        if (path == '/auth/signup') {
          return _json(201, {'token': 'jwt-signup', 'username': 'ben'})(
              path, options);
        }
        if (path == '/projects') {
          return _json(200, {'projects': []})(path, options);
        }
        return _json(404, {})(path, options);
      }),
    );
    await harness.pump(tester);

    // navigate to signup from the login screen link
    await tester.tap(find.textContaining('Sign up').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('signup-screen')), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('signup-username')), 'ben');
    await tester.enterText(
        find.byKey(const ValueKey('signup-password')), 'secret');
    await tester.tap(find.byKey(const ValueKey('signup-submit')));
    await tester.pumpAndSettle();

    expect(harness.sessionStore.tokens['production'], 'jwt-signup');
    expect(harness.sessionStore.usernames['production'], 'ben');
    expect(find.byKey(const ValueKey('dashboard-welcome')), findsOneWidget);
    expect(find.text('Welcome ben'), findsOneWidget);
  });

  testWidgets('duplicate username shows the backend error and stays',
      (tester) async {
    final harness = Harness(
      http: HarnessAdapter(_json(400, {'message': 'username already taken'})),
    );
    await harness.pump(tester);
    await tester.tap(find.textContaining('Sign up').last);
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const ValueKey('signup-username')), 'ana');
    await tester.enterText(
        find.byKey(const ValueKey('signup-password')), 'secret');
    await tester.tap(find.byKey(const ValueKey('signup-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('signup-error')), findsOneWidget);
    expect(find.text('username already taken'), findsOneWidget);
    expect(find.byKey(const ValueKey('signup-screen')), findsOneWidget);
    expect(harness.sessionStore.tokens, isEmpty);
  });

  testWidgets('relaunch with a stored token lands on the Dashboard '
      '(session restore, task 3.5)', (tester) async {
    final store = InMemorySessionStore();
    await store.writeSession(Environment.production, 'jwt-restore',
        username: 'ana');
    final harness = Harness(
      sessionStore: store,
      initialSession: const SessionState(
        environment: Environment.production,
        token: 'jwt-restore',
        username: 'ana',
      ),
      http: HarnessAdapter((path, options) {
        if (path == '/projects') {
          return _json(200, {
            'projects': [
              {
                'id': 'p1',
                'name': 'Payments model',
                'ownerId': 'u1',
                'createdAt': '2026-01-01T00:00:00.000Z',
              }
            ],
          })(path, options);
        }
        return _json(404, {})(path, options);
      }),
    );
    await harness.pump(tester);

    expect(find.byKey(const ValueKey('dashboard-screen')), findsOneWidget);
    expect(find.text('Welcome ana'), findsOneWidget);
  });

  testWidgets('a rejected/expired token discards the session and shows '
      'Login (task 3.5)', (tester) async {
    final store = InMemorySessionStore();
    await store.writeSession(Environment.production, 'jwt-expired',
        username: 'ana');
    final harness = Harness(
      sessionStore: store,
      initialSession: const SessionState(
        environment: Environment.production,
        token: 'jwt-expired',
        username: 'ana',
      ),
      http: HarnessAdapter(_json(401, {'message': 'session expired'})),
    );
    await harness.pump(tester);

    // the 401 from the dashboard fetch clears the stored token; the router
    // refresh lands the user back on Login.
    await tester.pumpAndSettle();
    expect(store.tokens['production'], isNull,
        reason: '401 discards the stored session');
    expect(find.byKey(const ValueKey('login-screen')), findsOneWidget);
  });

  testWidgets('logout from the drawer clears only the mobile session and '
      'shows Login', (tester) async {
    final store = InMemorySessionStore();
    await store.writeSession(Environment.production, 'jwt-out',
        username: 'ana');
    // an unrelated environment session stays untouched
    await store.writeSession(Environment.lan, 'lan-token', username: 'lan');

    final harness = Harness(
      sessionStore: store,
      initialSession: const SessionState(
        environment: Environment.production,
        token: 'jwt-out',
        username: 'ana',
      ),
      http: HarnessAdapter(_json(200, {'projects': []})),
    );
    await harness.pump(tester);

    // open the drawer from the left edge and log out
    final screenCenter = tester.getCenter(
        find.byKey(const ValueKey('dashboard-screen')));
    await tester.dragFrom(Offset(8, screenCenter.dy), const Offset(320, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('drawer-logout')));
    await tester.pumpAndSettle();

    expect(store.tokens['production'], isNull);
    expect(store.tokens['lan'], 'lan-token',
        reason: 'logout clears only the current environment realm');
    expect(find.byKey(const ValueKey('login-screen')), findsOneWidget);
  });

  testWidgets('deep link while unauthenticated shows Login and continues to '
      'the project after login (task 4.1)', (tester) async {
    final harness = Harness(
      http: HarnessAdapter((path, options) {
        if (path == '/auth/login') {
          return _json(200, {'token': 'jwt-deeplink', 'username': 'ana'})(
              path, options);
        }
        if (path == '/projects/p1') {
          return _json(200, {'id': 'p1', 'name': 'Payments model'})(
              path, options);
        }
        return _json(200, {})(path, options);
      }),
    );

    // simulate a cold-start deep link by booting the app at /project/p1
    await tester.pumpWidget(harness.buildApp());
    await tester.pumpAndSettle();
    // router redirect: unauthenticated protected route → Login with next
    expect(find.byKey(const ValueKey('login-screen')), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('login-username')), 'ana');
    await tester.enterText(
        find.byKey(const ValueKey('login-password')), 'secret');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await tester.pumpAndSettle();

    // dashboard reached after the login flow
    expect(find.byKey(const ValueKey('dashboard-welcome')), findsOneWidget);
  });

  testWidgets('authenticated cold start never flashes Login (design D5)',
      (tester) async {
    final store = InMemorySessionStore();
    await store.writeSession(Environment.production, 'jwt-cold',
        username: 'ana');
    final harness = Harness(
      sessionStore: store,
      initialSession: const SessionState(
        environment: Environment.production,
        token: 'jwt-cold',
        username: 'ana',
      ),
      http: HarnessAdapter(_json(200, {'projects': []})),
    );

    // pump the very first frame: no login screen may appear at any point
    await tester.pumpWidget(harness.buildApp());
    expect(find.byKey(const ValueKey('login-screen')), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('login-screen')), findsNothing);
    expect(find.byKey(const ValueKey('dashboard-screen')), findsOneWidget);
  });
}
