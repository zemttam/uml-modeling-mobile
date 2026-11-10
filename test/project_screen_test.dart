// Widget tests for the Project screen (task 8.3): layout (top bar with
// back button + project name, canvas body, bottom-right connected-count
// label) and live reflection of presence/connection states (design D7).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/auth/session.dart';
import 'package:mobile/canvas/diagram_canvas.dart';
import 'package:mobile/diagram/diagram_types.dart';
import 'package:mobile/diagram/diagram_types.dart' show DiagramEvent;
import 'package:mobile/environment/environment.dart';
import 'package:mobile/realtime/diagram_socket_service.dart'
    show DiagramSocketHandle;

import 'harness.dart';

class CapturingSocket implements DiagramSocketHandle {
  final Map<String, List<void Function(dynamic)>> handlers = {};
  final List<(String, dynamic)> emissions = [];

  @override
  void on(String event, void Function(dynamic payload) handler) {
    handlers.putIfAbsent(event, () => []).add(handler);
  }

  @override
  void emit(String event, dynamic payload) => emissions.add((event, payload));

  @override
  void disconnect() {}

  void trigger(String event, dynamic payload) {
    for (final h in handlers[event] ?? const []) {
      h(payload);
    }
  }
}

const docPayload = {
  'packageName': 'com.acme',
  'diagramName': 'Orders',
  'elements': [
    {
      'id': 'a',
      'kind': 'class',
      'name': 'Order',
      'x': 10,
      'y': 10,
      'attributes': [],
      'operations': [],
    }
  ],
  'relationships': [],
};

Harness _harness(CapturingSocket handle) => Harness(
      initialSession: const SessionState(
        environment: Environment.production,
        token: 'jwt-ui',
        username: 'ana',
      ),
      socketFactory: (url, token) => handle,
      http: HarnessAdapter((path, options) {
        if (path == '/projects/p1') {
          return Response<Object?>(
            requestOptions: options,
            statusCode: 200,
            data: {'id': 'p1', 'name': 'Payments model'},
          );
        }
        return Response<Object?>(
          requestOptions: options,
          statusCode: 200,
          data: <String, dynamic>{},
        );
      }),
    );

Future<void> _openProject(WidgetTester tester) async {
  final context = tester.state(find.byType(Navigator)).context;
  GoRouter.of(context).go('/project/p1');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'renders top bar (back + project name), canvas and connected-count '
      'label; joins the room on enter', (tester) async {
    final handle = CapturingSocket();
    final harness = _harness(handle);

    await tester.pumpWidget(harness.buildApp());
    await tester.pumpAndSettle();
    await _openProject(tester);

    expect(find.byKey(const ValueKey('project-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('project-back')), findsOneWidget);
    expect(find.text('Payments model'), findsOneWidget);
    expect(find.byKey(const ValueKey('connected-count')), findsOneWidget);
    expect(find.text('0 connected'), findsOneWidget);
    expect(find.byKey(const ValueKey('project-viewer')), findsOneWidget);

    // join emitted for the right project on entering the screen
    handle.trigger('connect', null);
    expect(handle.emissions.single.$1, DiagramEvent.join);
    expect(handle.emissions.single.$2, {'projectId': 'p1'});

    // no editing affordances anywhere on the screen
    expect(find.byIcon(Icons.edit), findsNothing);
    expect(find.byIcon(Icons.add), findsNothing);
  });

  testWidgets('reflects the live diagram and presence count as events '
      'arrive', (tester) async {
    final handle = CapturingSocket();
    final harness = _harness(handle);

    await tester.pumpWidget(harness.buildApp());
    await tester.pumpAndSettle();
    await _openProject(tester);
    handle.trigger('connect', null);

    // full state snapshot arrives → the canvas renders that document
    handle.trigger(DiagramEvent.state, docPayload);
    await tester.pumpAndSettle();
    final canvas = tester.widget<DiagramCanvas>(
      find.byType(DiagramCanvas),
    );
    expect(canvas.document.packageName, 'com.acme');
    expect(canvas.document.elements.single.name, 'Order');

    // presence arrives → label updates in place
    handle.trigger(DiagramEvent.presenceCount, {'count': 3});
    await tester.pumpAndSettle();
    expect(find.text('3 connected'), findsOneWidget);
    handle.trigger(DiagramEvent.presenceCount, {'count': 2});
    await tester.pumpAndSettle();
    expect(find.text('2 connected'), findsOneWidget);
  });

  testWidgets('shows the connection status instead of stale content '
      '(design D7)', (tester) async {
    final handle = CapturingSocket();
    final harness = _harness(handle);

    await tester.pumpWidget(harness.buildApp());
    await tester.pumpAndSettle();
    await _openProject(tester);
    handle.trigger('connect', null);
    handle.trigger(DiagramEvent.state, docPayload);
    handle.trigger(DiagramEvent.presenceCount, {'count': 2});
    await tester.pumpAndSettle();
    // connected: no banner
    expect(find.byType(Banner), findsNothing);

    // connection drops → status becomes visible
    handle.trigger('disconnect', 'transport close');
    await tester.pumpAndSettle();
    expect(find.text('disconnected'), findsOneWidget);

    // reconnect error → explicit backend-unreachable message
    handle.trigger('connect_error', 'down');
    await tester.pumpAndSettle();
    expect(find.textContaining('backend is starting up or unreachable'),
        findsOneWidget);
  });

  testWidgets('back button returns to the Dashboard', (tester) async {
    final handle = CapturingSocket();
    final harness = _harness(handle);

    await tester.pumpWidget(harness.buildApp());
    await tester.pumpAndSettle();
    await _openProject(tester);
    expect(find.byKey(const ValueKey('project-screen')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('project-back')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('dashboard-screen')), findsOneWidget);
  });
}
