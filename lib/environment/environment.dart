// Design D2: a static host map from a deep link's web host (or the
// last-used environment on a plain cold start) to the backend API base.
//
//   production   web: uml-modeling-frontend.vercel.app -> https://uml-modeling-backend.onrender.com
//   lan          web: 192.168.0.25                    -> http://192.168.0.25:3030
//   localhost    web: localhost, 10.0.2.2             -> http://10.0.2.2:3030   (emulator dev)
//
// Links carry no port into the mapping (Android intent filters omit
// android:port), so port changes never break host matching.

enum Environment {
  production,
  lan,
  localhost;

  /// Deep-link web hosts (without scheme/port) that select this environment.
  static const hosts = {
    Environment.production: ['uml-modeling-frontend.vercel.app'],
    Environment.lan: ['192.168.0.25'],
    Environment.localhost: ['localhost', '10.0.2.2'],
  };

  static const apiBases = {
    Environment.production: 'https://uml-modeling-backend.onrender.com',
    Environment.lan: 'http://192.168.0.25:3030',
    Environment.localhost: 'http://10.0.2.2:3030',
  };

  String get apiBase => apiBases[this]!;

  /// Resolves a deep-link (or web) host to its environment. Unmatched hosts
  /// fall back to production.
  static Environment fromHost(String host) {
    final normalized = host.toLowerCase().trim();
    for (final env in Environment.values) {
      if (hosts[env]!.contains(normalized)) {
        return env;
      }
    }
    return Environment.production;
  }

  /// Parses a full deep link URL (`<scheme>://<host>/project/<id>`) and
  /// returns its environment, falling back to production.
  static Environment fromLink(Uri uri) => fromHost(uri.host);

  /// Extracts the `/project/<id>` target path segment from a deep link,
  /// or null when the link does not point at a project screen.
  static String? projectIdFromLink(Uri uri) {
    final segments =
        uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length >= 2 && segments[0] == 'project') {
      return segments[1];
    }
    return null;
  }

  static const storageKey = 'lastEnvironment';

  /// Stable string for storage/resume (shared_preferences).
  String get storageName => name;

  static Environment fromStorageName(String? value) =>
      Environment.values.asNameMap()[value] ?? Environment.production;
}
