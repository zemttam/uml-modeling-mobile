// Unit tests for the consume-only socket service (task 8.1, design D3):
// STATE replaces, OP sequences apply via the reducer, presence updates,
// nothing is ever emitted after `join`, ignored events stay unregistered,
// and disconnect actively hangs up / reconnect re-joins.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/auth/session.dart';
import 'package:mobile/diagram/diagram_types.dart';
import 'package:mobile/environment/environment.dart';
import 'package:mobile/realtime/diagram_socket_service.dart';

class FakeSocketHandle implements DiagramSocketHandle {
  final Map<String, List<void Function(dynamic)>> handlers = {};
  final List<(String, dynamic)> emissions = [];
  final List<String> registeredEvents = [];
  bool disconnected = false;

  @override
  void on(String event, void Function(dynamic payload) handler) {
    registeredEvents.add(event);
    handlers.putIfAbsent(event, () => []).add(handler);
  }

  @override
  void emit(String event, dynamic payload) {
    emissions.add((event, payload));
  }

  @override
  void disconnect() {
    disconnected = true;
  }

  void trigger(String event, dynamic payload) {
    for (final handler in handlers[event] ?? const []) {
      handler(payload);
    }
  }
}

DiagramSocketService _service(FakeSocketHandle handle,
        {String token = 't', String apiBase = 'http://10.0.2.2:3030'}) =>
    DiagramSocketService(
      projectId: 'p1',
      token: token,
      apiBase: apiBase,
      connectFactory: (url, authToken) {
        createdUrls.add(url);
        createdTokens.add(authToken);
        return handle;
      },
    );

final createdUrls = <String>[];
final createdTokens = <String?>[];

const stateDoc = {
  'packageName': 'com.acme',
  'diagramName': 'Orders',
  'elements': [
    {
      'id': 'a',
      'kind': 'class',
      'name': 'Order',
      'x': 10,
      'y': 20,
      'attributes': [
        {'id': 'at1', 'name': 'total', 'type': 'int'}
      ],
      'operations': [],
    },
    {
      'id': 'b',
      'kind': 'class',
      'name': 'Customer',
      'x': 220,
      'y': 40,
      'attributes': [],
      'operations': [],
    },
  ],
  'relationships': [
    {
      'id': 'r1',
      'kind': 'association',
      'name': 'places',
      'sourceId': 'b',
      'targetId': 'a',
      'sourceMultiplicity': '1',
      'targetMultiplicity': '0..*',
    }
  ],
};

void main() {
  setUp(() {
    createdUrls.clear();
    createdTokens.clear();
  });

  test('connect targets the /diagrams namespace with the auth token', () {
    final handle = FakeSocketHandle();
    final service = _service(
      handle,
      token: 'jwt-1',
      apiBase: 'https://uml-modeling-backend.onrender.com',
    );
    service.connect();
    handle.trigger('connect', 'socket-id');

    expect(
        createdUrls.single, 'https://uml-modeling-backend.onrender.com/diagrams');
    expect(createdTokens.single, 'jwt-1');
    expect(handle.emissions.single.$1, DiagramEvent.join);
    expect(handle.emissions.single.$2, {'projectId': 'p1'});
    expect(service.state.status, DiagramConnectionStatus.connected);
    service.dispose();
  });

  test('STATE replaces the whole document (authoritative reset)', () {
    final handle = FakeSocketHandle();
    final service = _service(handle);
    service.connect();
    handle.trigger('connect', null);
    handle.trigger(DiagramEvent.state, stateDoc);

    expect(service.state.document.packageName, 'com.acme');
    expect(service.state.document.diagramName, 'Orders');
    expect(service.state.document.elements.length, 2);
    expect(service.state.document.relationships.single.name, 'places');

    // a second STATE (reconnect / replace-in-place import) replaces
    const replaced = {
      'packageName': 'x',
      'diagramName': 'y',
      'elements': [],
      'relationships': [],
    };
    handle.trigger(DiagramEvent.state, replaced);
    expect(service.state.document.elements, isEmpty);
    expect(service.state.document.relationships, isEmpty);
    service.dispose();
  });

  test('OP sequences apply through the reducer', () {
    final handle = FakeSocketHandle();
    final service = _service(handle);
    service.connect();
    handle.trigger('connect', null);
    handle.trigger(DiagramEvent.state, stateDoc);

    // move op re-positions the rendered class
    handle.trigger(DiagramEvent.op, {
      'op': 'move',
      'id': 'a',
      'x': 111,
      'y': 222,
    });
    final order = service.state.document.elements.firstWhere((e) => e.id == 'a');
    expect(order.x, 111);
    expect(order.y, 222);

    // upsertRelationship adds one
    handle.trigger(DiagramEvent.op, {
      'op': 'upsertRelationship',
      'relationship': {
        'id': 'r2',
        'kind': 'generalization',
        'name': '',
        'sourceId': 'a',
        'targetId': 'b',
        'sourceMultiplicity': '',
        'targetMultiplicity': '',
      },
    });
    expect(service.state.document.relationships.length, 2);

    // delete cascade: removing 'b' takes r1 (its endpoint) and r2
    // (endpointGone), neither has a tied class.
    handle.trigger(DiagramEvent.op, {'op': 'delete', 'id': 'b'});
    expect(service.state.document.relationships, isEmpty);
    expect(service.state.document.elements.map((e) => e.id), ['a']);

    // meta update
    handle.trigger(DiagramEvent.op, {
      'op': 'updateMeta',
      'packageName': 'new.pkg',
    });
    expect(service.state.document.packageName, 'new.pkg');
    service.dispose();
  });

  test('presence:count updates the label state', () {
    final handle = FakeSocketHandle();
    final service = _service(handle);
    service.connect();
    handle.trigger('connect', null);

    handle.trigger(DiagramEvent.presenceCount, {'count': 1});
    expect(service.state.presenceCount, 1);
    handle.trigger(DiagramEvent.presenceCount, {'count': 3});
    expect(service.state.presenceCount, 3);
    handle.trigger(DiagramEvent.presenceCount, {'count': 2});
    expect(service.state.presenceCount, 2);
    service.dispose();
  });

  test('nothing is ever emitted on the socket after join', () {
    final handle = FakeSocketHandle();
    final service = _service(handle);
    service.connect();
    handle.trigger('connect', null);
    expect(handle.emissions.length, 1, reason: 'just the join');

    // all viewer-side activity is inbound only
    handle.trigger(DiagramEvent.state, stateDoc);
    handle.trigger(DiagramEvent.op, {'op': 'move', 'id': 'a', 'x': 1, 'y': 2});
    handle.trigger(DiagramEvent.presenceCount, {'count': 2});
    handle.trigger('connect_error', 'boom');
    handle.trigger('disconnect', 'transport close');
    handle.trigger('connect', null); // reconnect: re-join only
    handle.trigger(DiagramEvent.state, stateDoc);

    expect(handle.emissions.map((e) => e.$1), everyElement(DiagramEvent.join));
    expect(
      handle.emissions.length,
      2,
      reason: 'one join per connect, nothing else',
    );
    service.dispose();
  });

  test('lock and assistant events are not registered', () {
    final handle = FakeSocketHandle();
    final service = _service(handle);
    service.connect();
    for (final ignored in viewerIgnoredEvents) {
      expect(
        handle.registeredEvents,
        isNot(contains(ignored)),
        reason: '$ignored must stay unregistered on a viewer',
      );
    }
    service.dispose();
  });

  test('disconnect actively hangs up and resets state', () {
    final handle = FakeSocketHandle();
    final service = _service(handle);
    service.connect();
    handle.trigger('connect', null);
    handle.trigger(DiagramEvent.state, stateDoc);
    handle.trigger(DiagramEvent.presenceCount, {'count': 4});

    service.disconnect();
    expect(handle.disconnected, isTrue,
        reason: 'leaving the screen hangs up the socket');
    expect(service.state, DiagramViewerState.initial);
    service.dispose();
  });

  test('connect_error surfaces the error status (design D7)', () {
    final handle = FakeSocketHandle();
    final service = _service(handle);
    service.connect();
    handle.trigger('connect_error', 'xhr poll error');
    expect(service.state.status, DiagramConnectionStatus.error);
    service.dispose();
  });

  test('page-scoped provider connects on enter and disconnects on dispose '
      '(task 8.2)', () {
    final handle = FakeSocketHandle();
    final container = ProviderContainer(overrides: [
      initialSessionProvider.overrideWithValue(const SessionState(
        environment: Environment.production,
        token: 'jwt-page',
      )),
      diagramSocketConnectProvider.overrideWithValue((url, authToken) {
        createdUrls.add(url);
        createdTokens.add(authToken);
        return handle;
      }),
    ]);
    addTearDown(container.dispose);

    // "entering" the Project screen: the notifier connects + joins.
    final provider = projectViewerProvider('p1');
    final notifier = container.read(provider.notifier);
    notifier.connect('p1');
    handle.trigger('connect', null);
    expect(handle.emissions.single.$1, DiagramEvent.join);
    expect(handle.emissions.single.$2, {'projectId': 'p1'});
    expect(createdUrls.single,
        'https://uml-modeling-backend.onrender.com/diagrams');
    expect(createdTokens.single, 'jwt-page');

    handle.trigger(DiagramEvent.state, stateDoc);
    expect(container.read(provider).document.elements.length, 2);

    // "leaving" the screen: active disconnect.
    notifier.leave();
    expect(handle.disconnected, isTrue);

    // Reconnect resolves via the fresh STATE snapshot.
    handle.disconnected = false;
    handle.trigger('connect', null);
    expect(
      handle.emissions.map((e) => e.$1),
      everyElement(DiagramEvent.join),
    );
  });

  test('provider state streams presence and status to the screen', () {
    final handle = FakeSocketHandle();
    final container = ProviderContainer(overrides: [
      initialSessionProvider.overrideWithValue(const SessionState(
        environment: Environment.production,
        token: 'jwt-page',
      )),
      diagramSocketConnectProvider.overrideWithValue((url, authToken) => handle),
    ]);
    addTearDown(container.dispose);

    final provider = projectViewerProvider('p1');
    container.read(provider.notifier).connect('p1');
    handle.trigger('connect', null);
    handle.trigger(DiagramEvent.presenceCount, {'count': 5});
    expect(container.read(provider).presenceCount, 5);
    expect(container.read(provider).status, DiagramConnectionStatus.connected);
    handle.trigger('connect_error', 'down');
    expect(container.read(provider).status, DiagramConnectionStatus.error);
  });
}
