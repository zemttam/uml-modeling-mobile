// dio REST client mirroring frontend/src/lib/api.ts for the used subset:
// POST /auth/signup, POST /auth/login, GET /auth/me, GET /projects,
// GET /projects/:id — with the Bearer header and the per-environment base
// URL (design D2). Every endpoint used by the mobile app is here.

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session.dart';
import '../environment/environment.dart';
import 'api_models.dart';

/// Failure kinds for request handling. Network failures surface as a
/// retry-able connectivity problem (design D7) instead of the web's
/// "incorrect credentials" catch-all; HTTP 401 is the auth failure.
enum ApiErrorKind {
  /// Backend unreachable / cold starting / no connectivity → retryable.
  connectivity,

  /// Token rejected, expired, or missing (HTTP 401). The client clears the
  /// stored session so the user lands back on Login.
  auth,

  /// Any other backend-reported failure; `message` carries the backend text.
  server,
}

/// Thrown by [ApiRestClient] methods on failure. `message` carries the
/// backend's error text for auth failures, null for connectivity problems.
class ApiException implements Exception {
  final ApiErrorKind kind;
  final int? status;
  final String? message;

  ApiException({required this.kind, this.status, this.message});

  bool get isConnectivity => kind == ApiErrorKind.connectivity;
  bool get isAuthFailure => kind == ApiErrorKind.auth;

  @override
  String toString() =>
      'ApiException(kind: $kind, status: $status, message: $message)';
}

class ApiRestClient {
  final Environment _environment;
  final Dio _dio;
  final String? Function() _currentToken;
  final Future<void> Function()? _onUnauthorized;

      ApiRestClient({
    required Environment environment,
    required String? Function() currentToken,
    Future<void> Function()? onUnauthorized,
    Dio? dio,
    Duration connectTimeout = const Duration(seconds: 30),
    Duration receiveTimeout = const Duration(seconds: 60),
    Duration sendTimeout = const Duration(seconds: 60),
    String? apiBaseOverride,
  })  : _environment = environment,
        // ignore: prefer_initializing_formals
        _currentToken = currentToken,
        // ignore: prefer_initializing_formals
        _onUnauthorized = onUnauthorized,
        _dio = dio ??
            Dio(BaseOptions(
              baseUrl: environment.apiBase,
              connectTimeout: connectTimeout,
              receiveTimeout: receiveTimeout,
              sendTimeout: sendTimeout,
              // Generous connect timeout: Render cold starts can take
              // tens of seconds (design D7), so hanging is expected and
              // surfaces as a retryable connectivity problem.
              contentType: 'application/json',
            )) {
    // Custom dio instances (tests) get the per-environment base URL too.
    // Tests on the dev machine's localhost (where the emulator alias
    // 10.0.2.2 does not resolve) can pass apiBaseOverride instead.
    _dio.options.baseUrl = apiBaseOverride ?? environment.apiBase;
  }

  Environment get environment => _environment;

  Map<String, String> _authHeader() {
    final token = _currentToken();
    return token == null || token.isEmpty
        ? const {}
        : {'Authorization': 'Bearer $token'};
  }

  /// Central request handler mirroring the web's `request()`:
  /// 401 clears the stored token; connection failures surface distinctly.
  Future<dynamic> _request(
    String path,
    String method,
    Map<String, dynamic>? body,
  ) async {
    try {
      final response = await _dio.request<Object>(
        path,
        data: body,
        options: Options(
          method: method,
          headers: _authHeader(),
        ),
      );
      return response.data;
    } on DioException catch (e) {
      throw _mapDioException(e);
    }
  }

  ApiException _mapDioException(DioException e) {
    final status = e.response?.statusCode;
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        // Render cold start or an unreachable host → retry-able.
        return ApiException(
          kind: ApiErrorKind.connectivity,
          status: status,
        );
      case DioExceptionType.badResponse:
        if (status == 401) {
          // Expired/invalid token: discard the stored session so the
          // user is shown Login (and other calls see no token).
          _onUnauthorized?.call();
          return ApiException(
            kind: ApiErrorKind.auth,
            status: 401,
            message: (e.response?.data is Map &&
                    (e.response!.data as Map)['message'] is String)
                ? (e.response!.data as Map)['message'] as String
                : null,
          );
        }
        // Wrong credentials and other backend-reported failures: carry the
        // backend's message verbatim so screens display it (spec: "the
        // error returned by the backend").
        return ApiException(
          kind: ApiErrorKind.server,
          status: status,
          message: (e.response?.data is Map &&
                  (e.response!.data as Map)['message'] is String)
              ? (e.response!.data as Map)['message'] as String
              : null,
        );
      default:
        return ApiException(kind: ApiErrorKind.connectivity, status: status);
    }
  }

  Map<String, dynamic> _asMap(Object? data) =>
      data is Map<String, dynamic> ? data : <String, dynamic>{};

  Future<AuthResponse> signup(String username, String password) async {
    try {
      final body = await _request(
        '/auth/signup',
        'POST',
        {'username': username, 'password': password},
      );
      return AuthResponse.fromJson(_asMap(body), 200);
    } on ApiException catch (e) {
      return AuthResponse(
        ok: false,
        status: e.status ?? -1,
        message: e.message,
      );
    }
  }

  Future<AuthResponse> login(String username, String password) async {
    try {
      final body = await _request(
        '/auth/login',
        'POST',
        {'username': username, 'password': password},
      );
      return AuthResponse.fromJson(_asMap(body), 200);
    } on ApiException catch (e) {
      return AuthResponse(
        ok: false,
        status: e.status ?? -1,
        message: e.message,
      );
    }
  }

  Future<AuthResponse> me() async {
    try {
      final body = await _request('/auth/me', 'GET', null);
      return AuthResponse.fromJson(_asMap(body), 200);
    } on ApiException catch (e) {
      return AuthResponse(ok: false, status: e.status ?? -1, message: e.message);
    }
  }

  Future<ProjectListResponse> listProjects() async {
    try {
      final body = await _request('/projects', 'GET', null);
      return ProjectListResponse.fromJson(_asMap(body), 200);
    } on ApiException catch (e) {
      return ProjectListResponse(
        ok: false,
        status: e.status ?? -1,
        message: e.message,
      );
    }
  }

  Future<ProjectResponse> getProject(String id) async {
    try {
      final body = await _request('/projects/$id', 'GET', null);
      return ProjectResponse.fromJson(_asMap(body), 200);
    } on ApiException catch (e) {
      return ProjectResponse(
        ok: false,
        status: e.status ?? -1,
        message: e.message,
      );
    }
  }

  // --- push device-token registration (push-notifications change) ---

  /// Registers the FCM token for the authenticated user
  /// (POST /notifications/device-tokens). Returns true on success; false on
  /// any failure (best-effort — registration never blocks the session).
  Future<bool> registerDeviceToken(String fcmToken) async {
    try {
      await _request('/notifications/device-tokens', 'POST', {
        'token': fcmToken,
      });
      return true;
    } on ApiException {
      return false;
    }
  }

  /// Removes the FCM token registration
  /// (DELETE /notifications/device-tokens). Best-effort during logout: a
  /// failure still returns false and the caller proceeds.
  Future<bool> unregisterDeviceToken(String fcmToken) async {
    try {
      await _request('/notifications/device-tokens', 'DELETE', {
        'token': fcmToken,
      });
      return true;
    } on ApiException {
      return false;
    }
  }
}

/// A provider for the rest client tracking the active session
/// (environment determines the base URL; token is read lazily so the
/// latest session state is used per request).
final apiClientProvider = Provider<ApiRestClient>((ref) {
  final session = ref.watch(sessionProvider);
  return ApiRestClient(
    environment: session.environment,
    currentToken: () => ref.read(sessionProvider).token,
    onUnauthorized: () async {
      // 401 from any REST call discards the stored token and session
      // (task 3.1/3.5: expired tokens land the user back on Login).
      await ref.read(sessionProvider.notifier).clearSession();
    },
  );
});
