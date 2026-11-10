// Widget tests for the Log In screen (task 3.3): renders, submits, shows
// the backend error on failure, populates the session store on success,
// and surfaces the retry-able backend-unreachable state (design D7).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';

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
  testWidgets('renders title, fields and submit', (tester) async {
    final harness = Harness(http: HarnessAdapter(_json(200, {})));
    await harness.pump(tester);

    expect(find.byKey(const ValueKey('login-screen')), findsOneWidget);
    expect(find.text('Log in'), findsWidgets);
    expect(find.byKey(const ValueKey('login-username')), findsOneWidget);
    expect(find.byKey(const ValueKey('login-password')), findsOneWidget);
    expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
  });

  testWidgets('failed login shows the backend error and keeps the fields',
      (tester) async {
    final harness = Harness(
      http: HarnessAdapter(_json(401, {'message': 'incorrect credentials'})),
    );
    await harness.pump(tester);

    await tester.enterText(
        find.byKey(const ValueKey('login-username')), 'ana');
    await tester.enterText(
        find.byKey(const ValueKey('login-password')), 'wrong');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('login-error')), findsOneWidget);
    expect(find.text('incorrect credentials'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(
          find.byKey(const ValueKey('login-username'))),
      isA<TextFormField>()
          .having((f) => f.controller?.text, 'username kept', 'ana'),
    );
    // session untouched
    expect(harness.sessionStore.tokens, isEmpty);
  });

  testWidgets('successful login stores the session and opens the Dashboard',
      (tester) async {
    final harness = Harness(
      http: HarnessAdapter((path, options) {
        if (path == '/auth/login') {
          return _json(200, {'token': 'jwt-login', 'username': 'ana'})(
              path, options);
        }
        if (path == '/projects') {
          return _json(200, {'projects': []})(path, options);
        }
        return _json(404, {'message': 'nope'})(path, options);
      }),
    );
    await harness.pump(tester);

    await tester.enterText(
        find.byKey(const ValueKey('login-username')), 'ana');
    await tester.enterText(
        find.byKey(const ValueKey('login-password')), 'secret');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await tester.pumpAndSettle();

    // session store populated (widget-test usable realm)
    expect(harness.sessionStore.tokens['production'], 'jwt-login');
    expect(harness.sessionStore.usernames['production'], 'ana');
    // Dashboard visible with the welcome title
    expect(find.byKey(const ValueKey('dashboard-welcome')), findsOneWidget);
    expect(find.text('Welcome ana'), findsOneWidget);
  });

  testWidgets('login continues to the pending deep-linked project',
      (tester) async {
    final harness = Harness(
      http: HarnessAdapter((path, options) {
        if (path == '/auth/login') {
          return _json(200, {'token': 'jwt-2', 'username': 'ana'})(
              path, options);
        }
        if (path == '/projects/p1') {
          return _json(200, {'id': 'p1', 'name': 'Payments model'})(
              path, options);
        }
        return _json(200, {})(path, options);
      }),
    );
    await harness.pump(tester);

    await tester.enterText(
        find.byKey(const ValueKey('login-username')), 'ana');
    await tester.enterText(
        find.byKey(const ValueKey('login-password')), 'secret');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dashboard-welcome')), findsOneWidget);
  });

  testWidgets('backend unreachable surfaces the retry state (design D7)',
      (tester) async {
    final harness = Harness(
      http: HarnessAdapter((path, options) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'network unreachable',
        );
      }),
    );
    await harness.pump(tester);

    await tester.enterText(
        find.byKey(const ValueKey('login-username')), 'ana');
    await tester.enterText(
        find.byKey(const ValueKey('login-password')), 'secret');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await tester.pumpAndSettle();

    // NOT a credential error: the retry-able state with a Retry button
    expect(find.byKey(const ValueKey('login-error')), findsNothing);
    expect(find.byKey(const ValueKey('login-retry')), findsOneWidget);
    expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
  });
}
