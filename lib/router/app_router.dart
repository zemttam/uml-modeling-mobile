// Navigation (design D5): go_router with /login, /signup, /dashboard and
// /project/:id plus the auth redirect. Unauthenticated access to protected
// routes re-encodes the intended location as ?next=..., and POST-login
// navigation resumes it. The router is built only after the session (and
// locale) have been restored from storage — the bootstrap gate guarantees
// an authenticated cold start never flashes Login.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/session.dart';
import '../screens/dashboard_screen.dart';
import '../screens/login_screen.dart';
import '../screens/project_screen.dart';
import '../screens/signup_screen.dart';

const protectedRoutes = ['/dashboard', '/project'];

/// Location for the login route encoding a pending destination.
String loginLocation({String? next}) {
  if (next == null || next.isEmpty) return '/login';
  return '/login?next=${Uri.encodeComponent(next)}';
}

/// Location of the signup route encoding a pending destination.
String signupLocation({String? next}) {
  if (next == null || next.isEmpty) return '/signup';
  return '/signup?next=${Uri.encodeComponent(next)}';
}

/// Extracts the `next` query value from the current URI.
String? nextFromQuery(Uri uri) {
  final next = uri.queryParameters['next'];
  return (next == null || next.isEmpty || !next.startsWith('/'))
      ? null
      : next;
}

GoRouter buildRouter(Ref ref) {
  final router = GoRouter(
    initialLocation: '/dashboard',
    routes: [
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) =>
            LoginScreen(next: nextFromQuery(state.uri)),
      ),
      GoRoute(
        path: '/signup',
        name: 'signup',
        builder: (context, state) =>
            SignupScreen(next: nextFromQuery(state.uri)),
      ),
      GoRoute(
        path: '/dashboard',
        name: 'dashboard',
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/project/:id',
        name: 'project',
        builder: (context, state) => ProjectScreen(
          projectId: state.pathParameters['id']!,
        ),
      ),
    ],
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      final location = state.matchedLocation;
      final authenticated = session.isAuthenticated;

      // Shell of the login/signup created-parameter route.
      final onAuthRoutes = location == '/login' || location == '/signup';

      if (!authenticated && !onAuthRoutes) {
        // Preserve the intended destination: /project/x or /dashboard with
        // any query params re-encoded into ?next=...
        final intended =
            Uri(path: location, query: state.uri.query).toString();
        return loginLocation(next: intended);
      }
      if (authenticated && onAuthRoutes) {
        // Already logged in: auth pages do not apply. If a ?next= was
        // carried (e.g. re-login redirect loops), continue to it.
        final next = nextFromQuery(state.uri);
        return next ?? '/dashboard';
      }
      return null;
    },
  );
  // Re-evaluate redirects whenever the session changes (login, logout,
  // expired-token cleanup) so the gate reacts without manual navigation.
  ref.listen(sessionProvider, (_, __) {
    router.refresh();
  });
  return router;
}

final appRouterProvider = Provider<GoRouter>((ref) {
  return buildRouter(ref);
});
