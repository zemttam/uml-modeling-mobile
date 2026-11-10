// View-only realtime service (design D3 / task 8.1): wraps the /diagrams
// Socket.IO namespace with the session JWT in the connection auth payload.
// It consumes `diagram:state` (authoritative full reset), `diagram:op`
// (applied via the reducer), and `presence:count`; element-lock and AI
// assistant events are explicitly ignored; it emits nothing after `join`.
//
// The actual socket work sits behind [DiagramSocketHandle] so unit tests
// can drive a fake; the socket_io_client adapter is [SocketIoConnect].

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:socket_io_client/socket_io_client.dart' as socket_io;

import '../diagram/diagram_reducer.dart';
import '../diagram/diagram_types.dart';
import '../auth/session.dart';

/// The subset of a socket the service actually uses.
abstract class DiagramSocketHandle {
  void on(String event, void Function(dynamic payload) handler);
  void emit(String event, dynamic payload);
  void disconnect();
}

/// Factory: (api base URL with /diagrams namespace, auth token) → handle.
typedef DiagramSocketConnect = DiagramSocketHandle Function(
  String url,
  String? token,
);

/// socket_io_client adapter. Transports: websocket only — the Dart
/// client's long-polling transport hangs silently against the backend's
/// engine.io 4.x server (verified against the live dev backend; the web
/// client keeps polling for browser compatibility, but the Dart polling
/// implementation is the known limitation). The JWT rides the connection
/// auth payload like the web.
class SocketIoConnect {
  static DiagramSocketConnect create() => (url, token) {
        // url is "<apiBase>/diagrams" (the namespace as a path segment).
        final socket = socket_io.io(
          url,
          socket_io.OptionBuilder()
              .setTransports(['websocket'])
              .setAuth({'token': token})
              .build(),
        );
        return _SocketIoHandle(socket);
      };
}

class _SocketIoHandle implements DiagramSocketHandle {
  final socket_io.Socket _socket;

  _SocketIoHandle(this._socket);

  @override
  void on(String event, void Function(dynamic payload) handler) =>
      _socket.on(event, handler);

  @override
  void emit(String event, dynamic payload) => _socket.emit(event, payload);

  @override
  void disconnect() => _socket.disconnect();
}

/// Connection-level status exposed to the Project screen (design D7:
/// show connection status instead of silently presenting stale content).
enum DiagramConnectionStatus { connecting, connected, disconnected, error }

/// Observed state of a project session: document, presence count, status.
class DiagramViewerState {
  final DiagramDocument document;
  final int presenceCount;
  final DiagramConnectionStatus status;

  const DiagramViewerState({
    required this.document,
    required this.presenceCount,
    required this.status,
  });

  static const initial = DiagramViewerState(
    document: DiagramDocument.empty,
    presenceCount: 0,
    status: DiagramConnectionStatus.connecting,
  );

  DiagramViewerState copyWith({
    DiagramDocument? document,
    int? presenceCount,
    DiagramConnectionStatus? status,
  }) =>
      DiagramViewerState(
        document: document ?? this.document,
        presenceCount: presenceCount ?? this.presenceCount,
        status: status ?? this.status,
      );
}

/// Events the viewer never acts on (editor-side features): element locks
/// and the AI assistant slice. Documented here; registered nowhere.
const viewerIgnoredEvents = [
  DiagramEvent.saveRequest,
  DiagramEvent.elementLock,
  DiagramEvent.elementUnlock,
  DiagramEvent.elementLocked,
  DiagramEvent.elementUnlocked,
  DiagramEvent.elementLockDenied,
  DiagramEvent.assistantHistory,
  DiagramEvent.assistantMessage,
  DiagramEvent.assistantTyping,
  DiagramEvent.assistantConsumed,
  DiagramEvent.assistantChat,
  DiagramEvent.assistantConsume,
];

/// The consume-only service. Nothing is ever emitted after `join`; a
/// disconnect actively hangs up the socket (design D3).
class DiagramSocketService {
  final String projectId;
  final String? token;
  final String apiBase;
  final DiagramSocketConnect connectFactory;

  final _state = StreamController<DiagramViewerState>.broadcast(sync: true);
  DiagramViewerState _current = DiagramViewerState.initial;
  DiagramSocketHandle? _handle;

  DiagramSocketService({
    required this.projectId,
    required this.token,
    required this.apiBase,
    DiagramSocketConnect? connectFactory,
  }) : connectFactory = connectFactory ?? SocketIoConnect.create();

  DiagramViewerState get state => _current;

  Stream<DiagramViewerState> get stream => _state.stream;

  void _update(DiagramViewerState next) {
    _current = next;
    if (!_state.isClosed) {
      _state.add(next);
    }
  }

  /// Opens the connection and joins the project room. On (re)connect the
  /// room is re-joined and a fresh `diagram:state` snapshot resolves any
  /// gap (design D3).
  void connect() {
    final handle = connectFactory('$apiBase/diagrams', token);
    _handle = handle;

    handle.on('connect', _onConnect);
    handle.on('disconnect', (dynamic _) {
      _update(_current.copyWith(
        status: DiagramConnectionStatus.disconnected,
      ));
    });
    handle.on('connect_error', (dynamic _) {
      _update(_current.copyWith(
        status: DiagramConnectionStatus.error,
      ));
    });
    handle.on(DiagramEvent.state, (dynamic payload) {
      // STATE payload IS the document: authoritative full reset (on join,
      // on reconnect, or after a replace-in-place import).
      final doc = payload is Map
          ? DiagramDocument.fromJson(Map<String, dynamic>.from(payload))
          : DiagramDocument.empty;
      _update(_current.copyWith(document: doc));
    });
    handle.on(DiagramEvent.op, (dynamic payload) {
      // Every inbound op is the viewer's first copy (the viewer applies
      // nothing optimistically → no echo handling). Apply via the reducer.
      if (payload is! Map) return;
      final op = DiagramOp.fromJson(Map<String, dynamic>.from(payload));
      _update(_current.copyWith(
        document: applyOp(_current.document, op),
      ));
    });
    handle.on(DiagramEvent.presenceCount, (dynamic payload) {
      final count =
          payload is Map ? (payload['count'] as num?)?.toInt() : null;
      _update(_current.copyWith(presenceCount: count ?? 0));
    });
    // Lock and assistant events are intentionally not registered (see
    // viewerIgnoredEvents): a viewer holds no lock or assistant state and
    // never emits anything for them.
  }

  void _onConnect(dynamic socketId) {
    _update(_current.copyWith(
      status: DiagramConnectionStatus.connected,
    ));
    _handle?.emit(DiagramEvent.join, {'projectId': projectId});
  }

  /// Actively hangs up: leaving the Project screen leaves the room and the
  /// presence count stays honest on the web side (design D3).
  void disconnect() {
    _handle?.disconnect();
    _handle = null;
    _update(DiagramViewerState.initial);
  }

  void dispose() {
    _handle?.disconnect();
    _handle = null;
    _state.close();
  }
}

/// Provider surface (task 8.2): page-scoped autoDispose family keyed by the
/// project id — the connection exists only while its screen exists, and
/// dispose actively disconnects (design D3).
final projectViewerProvider = NotifierProvider.autoDispose
    .family<ProjectViewerController, DiagramViewerState, String>(
  ProjectViewerController.new,
);

/// Overridable socket factory so tests can drive fake sockets.
final diagramSocketConnectProvider = Provider<DiagramSocketConnect>(
  (ref) => SocketIoConnect.create(),
);

class ProjectViewerController
    extends AutoDisposeFamilyNotifier<DiagramViewerState, String> {
  DiagramSocketService? _service;

  @override
  DiagramViewerState build(String arg) {
    return DiagramViewerState.initial;
  }

  /// Opens the connection for this page and keeps the state fed from the
  /// service stream.
  void connect(String projectId) {
    final session = ref.read(sessionProvider);
    final service = DiagramSocketService(
      projectId: projectId,
      token: session.token,
      apiBase: session.environment.apiBase,
      connectFactory: ref.read(diagramSocketConnectProvider),
    );
    _service = service;
    service.stream.listen((s) => state = s);
    ref.onDispose(service.dispose);
    service.connect();
  }

  /// The owning screen calls this when the Project screen is left; the
  /// socket actively disconnects so the room's presence count is honest.
  void leave() {
    _service?.disconnect();
  }

  @override
  bool updateShouldNotify(
    DiagramViewerState previous,
    DiagramViewerState next,
  ) =>
      previous.document != next.document ||
      previous.presenceCount != next.presenceCount ||
      previous.status != next.status;
}
