// Unit tests against a stubbed dio adapter (tasks 3.1/3.2): success and
// error response shapes, Bearer header attachment, 401 clearing the stored
// token, and connectivity failures mapping to the distinct retry state.

import 'dart:convert' show JsonEncoder;
import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/api/api_client.dart';
import 'package:mobile/environment/environment.dart';

/// Deterministic adapter returning canned responses or throwing canned
/// transport errors, recording outgoing headers and paths.
class StubAdapter implements HttpClientAdapter {
  final Response<Object?> Function(String path, RequestOptions options)
      respond;
  final List<String> sentPaths = [];
  final List<String?> sentAuthHeaders = [];

  StubAdapter(this.respond);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sentPaths.add(options.uri.toString());
    sentAuthHeaders.add(options.headers['Authorization'] as String?);

    try {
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
      return ResponseBody.fromString(
        payload,
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        rethrow;
      }
      final response = e.response;
      if (response != null && (response.statusCode ?? 0) >= 400) {
        return ResponseBody.fromString(
          (response.data is String)
              ? response.data as String
              : const JsonEncoder().convert(response.data),
          response.statusCode!,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      rethrow;
    }
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Response<Object?> Function(String, RequestOptions) json(
    int status,
    Object? body,
  ) =>
      (_, __) => Response<Object?>(
            requestOptions: RequestOptions(path: ''),
            statusCode: status,
            data: body,
          );

  group('success + error shapes', () {
    test('login success returns token, username and ok status', () async {
      final dio = Dio()
        ..httpClientAdapter = StubAdapter(
          json(200, {'token': 'jwt-token', 'username': 'ana'}),
        );
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => null,
        dio: dio,
      );
      final res = await client.login('ana', 'secret');
      expect(res.ok, isTrue);
      expect(res.status, 200);
      expect(res.token, 'jwt-token');
      expect(res.username, 'ana');
      expect(res.message, isNull);
    });

    test('signup success shape mirrors the web AuthResult', () async {
      final dio = Dio()
        ..httpClientAdapter = StubAdapter(
          json(201, {
            'token': 'new-token',
            'username': 'ben',
          }),
        );
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => null,
        dio: dio,
      );
      final res = await client.signup('ben', 'secret');
      expect(res.ok, isTrue);
      expect(res.token, 'new-token');
      expect(res.username, 'ben');
    });

    test('login wrong credentials keeps ok=false and backend message',
        () async {
      final dio = Dio()
        ..httpClientAdapter = StubAdapter(
          json(401, {'message': 'incorrect credentials'}),
        );
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => null,
        dio: dio,
      );
      final res = await client.login('ana', 'wrong');
      expect(res.ok, isFalse);
      expect(res.status, 401);
      expect(res.message, 'incorrect credentials');
      expect(res.token, isNull);
    });

    test('listProjects maps the projects list', () async {
      final dio = Dio()
        ..httpClientAdapter = StubAdapter(
          json(200, {
            'projects': [
              {
                'id': 'p1',
                'name': 'Payments model',
                'ownerId': 'u-ana',
                'createdAt': '2026-01-01T00:00:00.000Z',
              },
              {
                'id': 'p2',
                'name': 'Orders model',
                'ownerId': 'u-ana',
                'createdAt': '2026-01-02T00:00:00.000Z',
              },
            ],
          }),
        );
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => null,
        dio: dio,
      );
      final res = await client.listProjects();
      expect(res.ok, isTrue);
      expect(res.projects.length, 2);
      expect(res.projects[0].id, 'p1');
      expect(res.projects[0].name, 'Payments model');
      expect(res.projects[1].name, 'Orders model');
    });

    test('getProject maps id and name', () async {
      final dio = Dio()
        ..httpClientAdapter = StubAdapter(
          json(200, {'id': 'p1', 'name': 'Payments model'}),
        );
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => null,
        dio: dio,
      );
      final res = await client.getProject('p1');
      expect(res.ok, isTrue);
      expect(res.id, 'p1');
      expect(res.name, 'Payments model');
    });
  });

  group('Authorization header + base URL', () {
    test('attaches the current token as Bearer header', () async {
      final stub = StubAdapter(json(200, {'token': 't'}));
      final dio = Dio()..httpClientAdapter = stub;
      final client = ApiRestClient(
        environment: Environment.lan,
        currentToken: () => 'stored-token',
        dio: dio,
      );
      await client.me();
      expect(stub.sentPaths.first, 'http://192.168.0.25:3030/auth/me');
      expect(stub.sentAuthHeaders.first, 'Bearer stored-token');
    });

    test('sends no Authorization header when anonymous', () async {
      final stub = StubAdapter(json(200, {'projects': []}));
      final dio = Dio()..httpClientAdapter = stub;
      final client = ApiRestClient(
        environment: Environment.localhost,
        currentToken: () => null,
        dio: dio,
      );
      await client.listProjects();
      expect(stub.sentPaths.first, 'http://10.0.2.2:3030/projects');
      expect(stub.sentAuthHeaders.first, isNull);
    });
  });

  group('failure mapping (task 3.2, design D7)', () {
    test('connection exception maps to the retryable connectivity state',
        () async {
      final dio = Dio()..httpClientAdapter = StubAdapter((path, options) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'connection refused',
        );
      });
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => null,
        dio: dio,
      );
      final res = await client.login('ana', 'pass');
      expect(res.ok, isFalse);
      expect(res.status, -1);
      // no invented message: the UI decides the copy for connectivity
      expect(res.message, isNull);
    });

    test('connect timeout also maps to the retryable state', () async {
      final dio = Dio()
        ..httpClientAdapter = StubAdapter((path, options) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionTimeout,
        );
      });
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => null,
        dio: dio,
      );
      final res = await client.listProjects();
      expect(res.ok, isFalse);
      expect(res.message, isNull);
    });

    test('a backend 400 (wrong credentials) surfaces the backend message',
        () async {
      final dio = Dio()
        ..httpClientAdapter = StubAdapter(
          json(400, {'message': 'incorrect credentials'}),
        );
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => 'stored-token',
        dio: dio,
      );
      final res = await client.login('ana', 'bad');
      expect(res.ok, isFalse);
      expect(res.status, 400);
      expect(res.message, 'incorrect credentials');
    });

    test('HTTP 401 clears the stored token and maps to the auth error',
        () async {
      var cleared = false;
      final dio = Dio()
        ..httpClientAdapter = StubAdapter(
          json(401, {'message': 'session expired'}),
        );
      final client = ApiRestClient(
        environment: Environment.production,
        currentToken: () => 'stored-token',
        onUnauthorized: () async {
          cleared = true;
        },
        dio: dio,
      );
      final res = await client.listProjects();
      expect(res.ok, isFalse);
      expect(res.status, 401);
      expect(res.message, 'session expired');
      expect(cleared, isTrue, reason: '401 discards the stored session');
    });
  });
}
