// Live integration test (runs on the Linux host against a real backend).
//
// Validates the mobile client's REAL network stack end to end:
//   - ApiRestClient (dio) against POST /auth/signup, POST /auth/login,
//     GET /projects, GET /projects/:id;
//   - DiagramSocketService with the REAL socket_io_client (the pinned ^3
//     client against the backend's socket.io 4.x server — the design's
//     top risk) joining the /diagrams namespace with the JWT auth
//     payload, receiving diagram:state / presence:count, and live-applying
//     ops emitted by a second (editor) connection.
//
// Skips gracefully when no backend is reachable at localhost:3030 (the
// dev-machine localhost; 10.0.2.2 is the Android-emulator alias of the
// same host and does not resolve here).

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/api/api_client.dart';
import 'package:mobile/diagram/diagram_types.dart';
import 'package:mobile/environment/environment.dart';
import 'package:mobile/realtime/diagram_socket_service.dart';
import 'package:socket_io_client/socket_io_client.dart' as socket_io;

const localApiBase = 'http://localhost:3030';

Future<bool> _backendReachable() async {
  try {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 2),
      receiveTimeout: const Duration(seconds: 2),
    ));
    await dio.get('$localApiBase/auth/me');
    return true;
  } on DioException catch (e) {
    // A 401 means the backend answered — reachable.
    return e.response?.statusCode == 401;
  } catch (_) {
    return false;
  }
}

Future<T> waitFor<T>(
  FutureOr<T?> Function() probe,
  Duration timeout, {
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final result = await probe();
    if (result != null) return result;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('timed out waiting: ${reason ?? 'condition'}');
}

void main() {
  late bool backendUp;

  setUpAll(() async {
    backendUp = await _backendReachable();
  });

  test('mobile client stack against the live local backend '
      '(REST + realtime viewer)', () async {
    if (!backendUp) {
      // ignore: avoid_print
      print('SKIP: no backend at $localApiBase — start it with '
          '`cd backend && npm run start`');
      return;
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final username = 'mobile_it_$stamp';
    const password = 'secret-pass-1';

    // --- REST: signup → login (real dio client) ---
    final anonymous = ApiRestClient(
      environment: Environment.localhost,
      currentToken: () => null,
      dio: Dio(),
      apiBaseOverride: localApiBase,
    );

    final signup = await anonymous.signup(username, password);
    expect(signup.ok, isTrue,
        reason: 'signup should succeed: ${signup.message}');
    expect(signup.token, isNotNull);

    final login = await anonymous.login(username, password);
    expect(login.ok, isTrue,
        reason: 'login should succeed: ${login.message}');
    expect(login.token, isNotNull);
    expect(login.username, username);

    // Fixture: a project owned by the test user. Project creation is a
    // web/editor feature — the mobile app has no such affordance — so the
    // test creates it directly (setup only, not app code).
    final fixtureDio = Dio(BaseOptions(baseUrl: localApiBase))
      ..options.headers['Authorization'] = 'Bearer ${login.token}';
    final created = await fixtureDio.post<Object>('/projects', data: {
      'name': 'Mobile IT diagram $stamp',
    });
    final projectId =
        (created.data as Map)['id']?.toString() ?? '';
    expect(projectId, isNotEmpty);

    // --- REST: project list + fetch (Bearer attached automatically) ---
    final authed = ApiRestClient(
      environment: Environment.localhost,
      currentToken: () => login.token,
      dio: Dio(),
      apiBaseOverride: localApiBase,
    );

    final projects = await authed.listProjects();
    expect(projects.ok, isTrue);
    expect(projects.projects.map((p) => p.id), contains(projectId));

    final fetched = await authed.getProject(projectId);
    expect(fetched.ok, isTrue);
    expect(fetched.name, 'Mobile IT diagram $stamp');

    // --- Realtime: the viewer joins via the REAL socket_io_client ---
    final states = <DiagramViewerState>[];
    final viewerService = DiagramSocketService(
      projectId: projectId,
      token: login.token,
      apiBase: localApiBase,
      connectFactory: SocketIoConnect.create(), // real client, not a fake
    );
    final sub = viewerService.stream.listen(states.add);
    viewerService.connect();

    await waitFor(
      () => viewerService.state.status == DiagramConnectionStatus.connected
          ? viewerService.state as DiagramViewerState?
          : null,
      const Duration(seconds: 15),
      reason: 'socket should connect (socket_io_client ^3 ↔ server 4.8.1)',
    );
    await waitFor(
      () => viewerService.state.document != DiagramDocument.empty
          ? viewerService.state as DiagramViewerState?
          : null,
      const Duration(seconds: 15),
      reason: 'diagram:state snapshot should arrive on join',
    );

    // --- a second connection plays the web editor (emit-only) ---
    final editor = await _EditorSocket.connect(localApiBase, login.token!);
    await editor.join(projectId);

    await waitFor(
      () => viewerService.state.presenceCount >= 2
          ? viewerService.state as DiagramViewerState?
          : null,
      const Duration(seconds: 15),
      reason: 'presence:count should reach 2 (viewer + editor)',
    );
    // the editor emits an op; the viewer applies it live
    await editor.emitOp({
      'op': 'upsertElement',
      'element': {
        'id': 'e1',
        'kind': 'class',
        'name': 'LiveClass',
        'x': 40,
        'y': 60,
        'attributes': [
          {'id': 'at1', 'name': 'total', 'type': 'int'}
        ],
        'operations': [],
      },
    });
    await waitFor(
      () => viewerService.state.document.elements
              .any((e) => e.id == 'e1' && e.name == 'LiveClass')
          ? viewerService.state as DiagramViewerState?
          : null,
      const Duration(seconds: 15),
      reason: 'diagram:op from the editor should appear in the viewer doc',
    );
    expect(
      viewerService.state.document.elements
          .singleWhere((e) => e.id == 'e1')
          .x,
      40,
    );

    // a move op re-positions the rendered class live
    await editor.emitOp({'op': 'move', 'id': 'e1', 'x': 111, 'y': 222});
    await waitFor(
      () => viewerService.state.document.elements
              .any((e) => e.id == 'e1' && e.x == 111 && e.y == 222)
          ? viewerService.state as DiagramViewerState?
          : null,
      const Duration(seconds: 15),
      reason: 'move op should re-position the element',
    );

    // leaving hangs up (active disconnect) and resets the viewer state
    viewerService.disconnect();
    await waitFor(
      () => viewerService.state == DiagramViewerState.initial
          ? viewerService.state as DiagramViewerState?
          : null,
      const Duration(seconds: 5),
      reason: 'disconnect resets the viewer state',
    );

    await sub.cancel();
    viewerService.dispose();
    await editor.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}

/// A raw second connection playing the web editor's role (emit-only).
class _EditorSocket {
  final socket_io.Socket _socket;

  _EditorSocket._(this._socket);

  static Future<_EditorSocket> connect(String apiBase, String token) async {
    final socket = socket_io.io(
      '$apiBase/diagrams', // the /diagrams namespace, like the viewer
      socket_io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': token})
          .build(),
    );
    final connected = Completer<void>();
    socket.onConnect((_) {
      if (!connected.isCompleted) connected.complete();
    });
    socket.onConnectError((e) {
      if (!connected.isCompleted) {
        connected.completeError(StateError('editor connect error: $e'));
      }
    });
    await connected.future.timeout(const Duration(seconds: 15));
    return _EditorSocket._(socket);
  }

  Future<void> join(String projectId) async {
    _socket.emit('join', {'projectId': projectId});
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  Future<void> emitOp(Map<String, dynamic> op) async {
    _socket.emit('diagram:op', op);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  Future<void> close() async {
    _socket.disconnect();
  }
}
