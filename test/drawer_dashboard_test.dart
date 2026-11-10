// Widget tests for the drawer (task 5.2) and the Dashboard (task 6.1),
// plus the deep-link coordinator (task 4.2).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:mobile/auth/session.dart';
import 'package:mobile/environment/environment.dart';
import 'package:mobile/i18n/app_i18n.dart';
import 'package:mobile/router/app_links.dart';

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

Future<void> _openDrawer(WidgetTester tester, Key screenKey) async {
  final center = tester.getCenter(find.byKey(screenKey));
  await tester.dragFrom(Offset(8, center.dy), const Offset(320, 0));
  await tester.pumpAndSettle();
}

void main() {
  group('drawer (task 5.2)', () {
    testWidgets('unauthenticated drawer shows only the language toggle',
        (tester) async {
      final harness = Harness(http: HarnessAdapter(_json(200, {})));
      await harness.pump(tester);
      expect(find.byKey(const ValueKey('login-screen')), findsOneWidget);

      await _openDrawer(tester, const ValueKey('login-screen'));

      expect(find.byKey(const ValueKey('drawer-logout')), findsNothing);
      // language toggle: the two segmented options
      expect(find.text('English'), findsOneWidget);
      expect(find.text('Español'), findsOneWidget);
    });

    testWidgets('authenticated drawer shows the language toggle and Logout',
        (tester) async {
      final harness = Harness(
        initialSession: const SessionState(
          environment: Environment.production,
          token: 'jwt',
          username: 'ana',
        ),
        http: HarnessAdapter(_json(200, {'projects': []})),
      );
      await harness.pump(tester);

      await _openDrawer(tester, const ValueKey('dashboard-screen'));
      expect(find.byKey(const ValueKey('drawer-logout')), findsOneWidget);
      expect(find.text('Logout'), findsOneWidget);
    });

    testWidgets('language toggle switches visible text immediately and '
        'persists', (tester) async {
      final harness = Harness(http: HarnessAdapter(_json(200, {})));
      await harness.pump(tester);

      await _openDrawer(tester, const ValueKey('login-screen'));
      await tester.tap(find.text('Español'));
      await tester.pumpAndSettle();

      // immediate switch (login title in Spanish)
      expect(find.text('Iniciar sesión'), findsWidgets);
      expect(harness.localeStorage.stored, AppLocale.es);
    });
  });

  group('dashboard (task 6.1)', () {
    testWidgets('shows welcome title, subtitle, items, and taps navigate',
        (tester) async {
      final harness = Harness(
        initialSession: const SessionState(
          environment: Environment.production,
          token: 'jwt',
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
                },
                {
                  'id': 'p2',
                  'name': 'Orders model',
                  'ownerId': 'u1',
                  'createdAt': '2026-01-02T00:00:00.000Z',
                },
              ],
            })(path, options);
          }
          if (path == '/projects/p1') {
            return _json(
                200, {'id': 'p1', 'name': 'Payments model'})(path, options);
          }
          return _json(404, {})(path, options);
        }),
      );
      await harness.pump(tester);

      expect(find.text('Welcome ana'), findsOneWidget);
      expect(find.text('Projects created'), findsOneWidget);
      expect(find.text('Payments model'), findsOneWidget);
      expect(find.text('Orders model'), findsOneWidget);

      // tap → project screen (top bar back + project name)
      await tester.tap(find.text('Payments model'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('project-screen')), findsOneWidget);
      expect(find.byKey(const ValueKey('project-back')), findsOneWidget);
      expect(find.byKey(const ValueKey('connected-count')), findsOneWidget);
    });

    testWidgets('a project-less account shows an empty list gracefully',
        (tester) async {
      final harness = Harness(
        initialSession: const SessionState(
          environment: Environment.production,
          token: 'jwt',
          username: 'ana',
        ),
        http: HarnessAdapter(_json(200, {'projects': []})),
      );
      await harness.pump(tester);

      expect(find.byKey(const ValueKey('dashboard-empty')), findsOneWidget);
      expect(find.text('No projects yet.'), findsOneWidget);
    });

    testWidgets('no creation/import/delete affordances exist',
        (tester) async {
      final harness = Harness(
        initialSession: const SessionState(
          environment: Environment.production,
          token: 'jwt',
          username: 'ana',
        ),
        http: HarnessAdapter(_json(200, {'projects': []})),
      );
      await harness.pump(tester);

      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byIcon(Icons.add), findsNothing);
      expect(find.byIcon(Icons.upload_file), findsNothing);
      expect(find.byIcon(Icons.delete), findsNothing);
      expect(find.byIcon(Icons.edit), findsNothing);
      expect(find.text('New Project'), findsNothing);
      expect(find.text('Import XMI'), findsNothing);
      expect(find.text('AI Creator'), findsNothing);
    });
  });

  group('deep link coordination (task 4.2)', () {
    test('host selects the environment and the path opens the project',
        () async {
      final navigated = <String>[];
      Environment? switchedTo;
      final coordinator = AppLinkCoordinator(
        navigate: (location) async {
          navigated.add(location);
        },
        switchEnvironment: (env) async {
          switchedTo = env;
        },
      );

      await coordinator.handle(Uri.parse(
          'https://uml-modeling-frontend.vercel.app/project/abc123'));
      expect(switchedTo, Environment.production);
      expect(navigated.last, '/project/abc123');

      await coordinator.handle(Uri.parse('http://192.168.0.25:3000/project/xyz'));
      expect(switchedTo, Environment.lan);
      expect(navigated.last, '/project/xyz');

      await coordinator.handle(Uri.parse('http://10.0.2.2:3000/project/em1'));
      expect(switchedTo, Environment.localhost);
      expect(navigated.last, '/project/em1');
    });

    test('non-project links do not switch environments or navigate',
        () async {
      final navigated = <String>[];
      var switched = 0;
      final coordinator = AppLinkCoordinator(
        navigate: (location) async {
          navigated.add(location);
        },
        switchEnvironment: (env) async {
          switched++;
        },
      );

      await coordinator.handle(Uri.parse(
          'https://uml-modeling-frontend.vercel.app/dashboard'));
      expect(switched, 0);
      expect(navigated, isEmpty);
    });
  });
}
