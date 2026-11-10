// Per-environment session storage (design D2): the session JWT lives in
// secure storage under `umt:token:<env>`, the visible username under
// `umt:username:<env>`, so environments keep isolated session realms and
// the JWT is never stored in cleartext. The last-used environment is
// persisted in shared_preferences for plain cold starts.
//
// The store and the controller are kept behind interfaces so unit/widget
// tests can substitute the in-memory implementations.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../environment/environment.dart';

class StoredSession {
  final String token;
  final String? username;
  const StoredSession({required this.token, this.username});
}

abstract class SessionStore {
  Future<StoredSession?> readSession(Environment environment);
  Future<void> writeSession(
    Environment environment,
    String token, {
    String? username,
  });
  Future<void> clearSession(Environment environment);
  Future<String?> readToken(Environment environment);
  Future<String?> readUsername(Environment environment);
  Future<Environment?> readLastEnvironment();
  Future<void> writeLastEnvironment(Environment environment);
}

const _tokenKeyPrefix = 'umt:token:';
const _usernameKeyPrefix = 'umt:username:';

String tokenKey(Environment environment) => '$_tokenKeyPrefix${environment.name}';

String usernameKey(Environment environment) =>
    '$_usernameKeyPrefix${environment.name}';

/// Real implementation backed by flutter_secure_storage (token/username)
/// and shared_preferences (last-used environment).
class SecureSessionStore implements SessionStore {
  final FlutterSecureStorage _secure;
  final SharedPreferences _prefs;

  SecureSessionStore({
    FlutterSecureStorage? secureStorage,
    SharedPreferences? sharedPreferences,
  })  : _secure = secureStorage ?? const FlutterSecureStorage(),
        _prefs = sharedPreferences!;

  @override
  Future<StoredSession?> readSession(Environment environment) async {
    final token = await readToken(environment);
    if (token == null) return null;
    return StoredSession(token: token,
        username: await readUsername(environment));
  }

  @override
  Future<void> writeSession(
    Environment environment,
    String token, {
    String? username,
  }) async {
    await _secure.write(key: tokenKey(environment), value: token);
    if (username != null) {
      await _secure.write(key: usernameKey(environment), value: username);
    } else {
      await _secure.delete(key: usernameKey(environment));
    }
  }

  @override
  Future<void> clearSession(Environment environment) async {
    await _secure.delete(key: tokenKey(environment));
    await _secure.delete(key: usernameKey(environment));
  }

  @override
  Future<String?> readToken(Environment environment) =>
      _secure.read(key: tokenKey(environment));

  @override
  Future<String?> readUsername(Environment environment) =>
      _secure.read(key: usernameKey(environment));

  @override
  Future<Environment?> readLastEnvironment() async {
    final name = _prefs.getString(Environment.storageKey);
    if (name == null) return null;
    return Environment.values.asNameMap()[name];
  }

  @override
  Future<void> writeLastEnvironment(Environment environment) =>
      _prefs.setString(Environment.storageKey, environment.name);
}

/// Deterministic in-memory replacement for tests (flutter_secure_storage's
/// platform bindings are unavailable under `flutter test`).
class InMemorySessionStore implements SessionStore {
  final Map<String, String> tokens = {};
  final Map<String, String> usernames = {};
  Environment? lastEnvironment;

  @override
  Future<StoredSession?> readSession(Environment environment) async {
    final token = tokens[environment.name];
    if (token == null) return null;
    return StoredSession(
      token: token,
      username: usernames[environment.name],
    );
  }

  @override
  Future<void> writeSession(
    Environment environment,
    String token, {
    String? username,
  }) {
    tokens[environment.name] = token;
    if (username == null) {
      usernames.remove(environment.name);
    } else {
      usernames[environment.name] = username;
    }
    return Future.value();
  }

  @override
  Future<void> clearSession(Environment environment) {
    tokens.remove(environment.name);
    usernames.remove(environment.name);
    return Future.value();
  }

  @override
  Future<String?> readToken(Environment environment) =>
      Future.value(tokens[environment.name]);

  @override
  Future<String?> readUsername(Environment environment) =>
      Future.value(usernames[environment.name]);

  @override
  Future<Environment?> readLastEnvironment() =>
      Future.value(lastEnvironment);

  @override
  Future<void> writeLastEnvironment(Environment environment) async {
    lastEnvironment = environment;
  }
}
