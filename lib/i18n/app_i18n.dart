// Design D6: Dart mirror of the web i18n dictionaries
// (frontend/src/lib/i18n/en.ts and es.ts), restricted to the strings the
// mobile app uses (ported values kept verbatim), plus app-specific
// strings: welcome title, "Projects created", connected-count label,
// drawer/logout labels, and connection/retry messages (design D7).
// Keys are flat; {n} and {username} are interpolation slots.

library;

const Map<String, String> en = {
  'language.current': 'English',

  // Auth pages (ported from the web dictionary, values unchanged).
  'auth.loginTitle': 'Log in',
  'auth.loginSubmit': 'Log in',
  'auth.signupTitle': 'Sign up',
  'auth.signupSubmit': 'Sign up',
  'auth.usernamePlaceholder': 'Username',
  'auth.passwordPlaceholder': 'Password',
  'auth.incorrectCredentials': 'incorrect credentials',
  'auth.accountCreated': 'Account created successfully. Please log in.',
  'auth.loginLinkPrefix': "Don't have an account?",
  'auth.loginLinkText': 'Sign up',
  'auth.signupLinkPrefix': 'Have an account?',
  'auth.signupLinkText': 'Log in',

  // Dashboard (web chrome minus the edit affordances).
  'dashboard.heading': 'Dashboard',
  'dashboard.logout': 'Logout',

  // Project screen (web toolbar wording kept).
  'toolbar.connected': 'connected',
  'toolbar.disconnected': 'disconnected',
  'toolbar.userCount': 'User count: {n}',

  // App-specific strings.
  'app.welcomeTitle': 'Welcome {username}',
  'app.projectsCreated': 'Projects created',
  'app.noProjects': 'No projects yet.',
  'app.connectedCount': '{n} connected',
  'app.connecting': 'Connecting…',
  'app.offline': 'disconnected',
  'app.backendUnreachable':
      'The backend is starting up or unreachable. Check your connection and try again.',
  'app.retry': 'Retry',
  'app.retryLogin': 'Try again',
  'app.drawerLanguage': 'Language',
  'app.projectsLoadFailed': 'Projects could not be loaded.',
  'app.projectName': 'Project',
  'app.viewOnly': 'View only',
};

const Map<String, String> es = {
  'language.current': 'Español',

  'auth.loginTitle': 'Iniciar sesión',
  'auth.loginSubmit': 'Iniciar sesión',
  'auth.signupTitle': 'Registrarse',
  'auth.signupSubmit': 'Registrarse',
  'auth.usernamePlaceholder': 'Usuario',
  'auth.passwordPlaceholder': 'Contraseña',
  'auth.incorrectCredentials': 'credenciales incorrectas',
  'auth.accountCreated': 'Cuenta creada con éxito. Inicia sesión.',
  'auth.loginLinkPrefix': 'No tienes una cuenta?',
  'auth.loginLinkText': 'Regístrate',
  'auth.signupLinkPrefix': 'Tienes una cuenta?',
  'auth.signupLinkText': 'Inicia sesión',

  'dashboard.heading': 'Panel de control',
  'dashboard.logout': 'Cerrar sesión',

  'toolbar.connected': 'conectado',
  'toolbar.disconnected': 'desconectado',
  'toolbar.userCount': 'Número de usuarios: {n}',

  'app.welcomeTitle': 'Bienvenido {username}',
  'app.projectsCreated': 'Proyectos creados',
  'app.noProjects': 'Aún no hay proyectos.',
  'app.connectedCount': '{n} conectados',
  'app.connecting': 'Conectando…',
  'app.offline': 'desconectado',
  'app.backendUnreachable':
      'El servidor está arrancando o es inaccesible. Revisa tu conexión y reintenta.',
  'app.retry': 'Reintentar',
  'app.retryLogin': 'Reintentar',
  'app.drawerLanguage': 'Idioma',
  'app.projectsLoadFailed': 'No se pudieron cargar los proyectos.',
  'app.projectName': 'Proyecto',
  'app.viewOnly': 'Solo vista',
};

enum AppLocale { en, es }

extension AppLocaleX on AppLocale {
  Map<String, String> get strings => this == AppLocale.en ? en : es;
  String get label => strings['language.current']!;
  String get storageName => name;
  AppLocale get next => this == AppLocale.en ? AppLocale.es : AppLocale.en;

  static AppLocale? fromStorageName(String? value) =>
      AppLocale.values.asNameMap()[value];

  /// Resolves a string with `{slot}` interpolation (e.g. `Welcome
  /// {username}`, `User count: {n}`), falling back to the other dictionary
  /// and finally to the key itself so a missing string is visible.
  String t(String key, {Map<String, String?> params = const {}}) {
    var text = strings[key] ?? en[key] ?? key;
    for (final entry in params.entries) {
      final replacement = entry.value ?? '';
      text = text.replaceAll('{${entry.key}}', replacement);
    }
    return text;
  }
}

String translate(
  AppLocale locale,
  String key, {
  Map<String, String?> params = const {},
}) =>
    locale.t(key, params: params);

/// A locally bound `t(key, params)` closure for a widget's resolved locale.
String Function(String key, {Map<String, String?> params}) translateWith(
  AppLocale locale,
) {
  String tr(String key, {Map<String, String?> params = const {}}) =>
      locale.t(key, params: params);
  return tr;
}