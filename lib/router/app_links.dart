// Deep-link coordination (task 4.2): an incoming project link's host
// selects the environment (design D2) and its `/project/<id>` path becomes
// the router target. Cold-start links ride the framework's initial route;
// runtime links arrive via didPushRouteInformation (wired in main.dart).

import '../environment/environment.dart';

class AppLinkCoordinator {
  final Future<void> Function(String location) navigate;
  final Future<void> Function(Environment environment) switchEnvironment;

  AppLinkCoordinator({
    required this.navigate,
    required this.switchEnvironment,
  });

  /// Handles a VIEW-intent URL: switches the environment realm when the
  /// link's host maps to a different environment, then opens the project
  /// (or falls through to the router's default destination).
  Future<Uri> handle(Uri link) async {
    final projectId = Environment.projectIdFromLink(link);
    if (projectId == null) {
      return link;
    }
    // Host → environment (D2). Links without a host (path-only cold-start
    // routes) keep the last-used environment.
    if (link.host.isNotEmpty) {
      final environment = Environment.fromHost(link.host);
      await switchEnvironment(environment);
    }
    await navigate('/project/$projectId');
    return link;
  }
}
