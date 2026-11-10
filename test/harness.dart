// Shared widget-test harness: builds the real app (router + screens) with
// overridden providers: in-memory session store, in-memory locale storage,
// and a stubbed HTTP adapter so no test touches the network.

import 'dart:convert' show JsonEncoder;
import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/api/api_client.dart';
import 'package:mobile/auth/session.dart';
import 'package:mobile/auth/session_store.dart';
import 'package:mobile/environment/environment.dart';
import 'package:mobile/i18n/app_i18n.dart';
import 'package:mobile/i18n/locale_provider.dart';
import 'package:mobile/main.dart';
import 'package:mobile/realtime/diagram_socket_service.dart';

/// Fake socket for widget tests: records joins, never actually connects
/// unless the test triggers callbacks.
class WidgetFakeSocket implements DiagramSocketHandle {
  final List<(String, dynamic)> emissions = [];
  bool disconnected = false;

  @override
  void on(String event, void Function(dynamic payload) handler) {}

  @override
  void emit(String event, dynamic payload) => emissions.add((event, payload));

  @override
  void disconnect() => disconnected = true;
}

/// Canned-response HTTP adapter for tests (see test/api_client_test.dart
/// for the reusable variant; kept local to keep the harness self-contained).
class HarnessAdapter implements HttpClientAdapter {
  final Response<Object?> Function(String path, RequestOptions options)
      respond;
  final List<String> paths = [];

  HarnessAdapter(this.respond);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    final response = respond(options.uri.path, options);
    final payload = response.data is String
        ? response.data as String
        : const JsonEncoder().convert(response.data);
    final status = response.statusCode ?? 200;
    if (status >= 400) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<Object?>(
          requestOptions: options,
          statusCode: status,
          data: response.data,
        ),
      );
    }
    return ResponseBody.fromString(payload, status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

class Harness {
  final InMemorySessionStore sessionStore;
  final InMemoryLocaleStorage localeStorage;
  final WidgetFakeSocket socket;
  final HarnessAdapter http;
  final SessionState initialSession;
  final AppLocale initialLocale;
  final DiagramSocketConnect? socketFactory;

  Harness({
    InMemorySessionStore? sessionStore,
    InMemoryLocaleStorage? localeStorage,
    WidgetFakeSocket? socket,
    required this.http,
    this.initialSession = const SessionState(environment: Environment.production),
    this.initialLocale = AppLocale.en,
    this.socketFactory,
  })  : sessionStore = sessionStore ?? InMemorySessionStore(),
        localeStorage = localeStorage ?? InMemoryLocaleStorage(),
        socket = socket ?? WidgetFakeSocket();

  Widget buildApp() {
    final dio = Dio()..httpClientAdapter = http;
    return ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(sessionStore),
        initialSessionProvider.overrideWithValue(initialSession),
        localeStorageProvider.overrideWithValue(localeStorage),
        initialLocaleProvider.overrideWithValue(initialLocale),
        apiClientProvider.overrideWith((ref) {
          final session = ref.watch(sessionProvider);
          return ApiRestClient(
            environment: session.environment,
            currentToken: () => ref.read(sessionProvider).token,
            onUnauthorized: () async {
              await ref.read(sessionProvider.notifier).clearSession();
            },
            dio: dio,
          );
        }),
        diagramSocketConnectProvider.overrideWithValue(
            socketFactory ?? (url, token) => socket),
      ],
      child: const UmlViewerApp(),
    );
  }

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
  }
}
