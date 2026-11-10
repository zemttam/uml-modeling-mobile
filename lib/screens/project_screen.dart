// Project screen (task 8.3): top bar (back button, project name), the
// read-only canvas filling the body, a bottom-right floating connected
// count label, and connection-status display instead of silently
// presenting a stale snapshot (design D7). No editing affordances; the
// socket joins on enter and actively disconnects on leave (design D3).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api/api_client.dart';
import '../canvas/pannable_diagram_canvas.dart';
import '../i18n/app_i18n.dart';
import '../realtime/diagram_socket_service.dart';
import '../i18n/locale_provider.dart';
import '../widgets/app_drawer.dart';

class ProjectScreen extends ConsumerStatefulWidget {
  final String projectId;

  const ProjectScreen({super.key, required this.projectId});

  @override
  ConsumerState<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends ConsumerState<ProjectScreen> {
  String? _projectName;
  bool _loadingName = true;

  @override
  void initState() {
    super.initState();
    // Enter the screen: connect + join the project room (page-scoped
    // provider, design D3), then fetch the project name over REST.
    ref.read(projectViewerProvider(widget.projectId).notifier)
        .connect(widget.projectId);
    _loadProjectName();
  }

  Future<void> _loadProjectName() async {
    final result =
        await ref.read(apiClientProvider).getProject(widget.projectId);
    if (!mounted) return;
    setState(() {
      _loadingName = false;
      _projectName = result.ok ? (result.name ?? '') : null;
    });
  }

  @override
  void dispose() {
    // Leaving the screen: actively disconnect (presence stays honest).
    try {
      ref
          .read(projectViewerProvider(widget.projectId).notifier)
          .leave();
    } catch (_) {
      // provider already disposed with the widget tree
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    String t(String key, {Map<String, String?> params = const {}}) =>
        locale.t(key, params: params);
    final viewer = ref.watch(projectViewerProvider(widget.projectId));
    final title = _loadingName
        ? t('app.projectName')
        : (_projectName == null || _projectName!.isEmpty)
            ? t('app.projectName')
            : _projectName!;

    return Scaffold(
      key: const ValueKey('project-screen'),
      drawer: const AppDrawer(),
      appBar: AppBar(
        leading: BackButton(
          key: const ValueKey('project-back'),
          onPressed: () => context.go('/dashboard'),
        ),
        title: Text(
          title,
          key: const ValueKey('project-title'),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Stack(
        children: [
          // Connection-status banner (design D7): never present stale
          // content as live.
          if (viewer.status != DiagramConnectionStatus.connected)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _ConnectionBanner(status: viewer.status),
              ),
            ),
          Positioned.fill(
            child: PannableDiagramCanvas(
              key: const ValueKey('project-viewer'),
              document: viewer.document,
              brightness: Theme.of(context).brightness,
            ),
          ),
          // Floating connected-count label, bottom right.
          Positioned(
            right: 16,
            bottom: 16,
            child: Container(
              key: const ValueKey('connected-count'),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest
                    .withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.person, size: 14),
                  const SizedBox(width: 4),
                  Text(
                    t('app.connectedCount',
                        params: {'n': '${viewer.presenceCount}'}),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionBanner extends ConsumerWidget {
  final DiagramConnectionStatus status;

  const _ConnectionBanner({required this.status});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    String t(String key, {Map<String, String?> params = const {}}) =>
        locale.t(key, params: params);
    final (label, color, icon) = switch (status) {
      DiagramConnectionStatus.connecting => (
          t('app.connecting'),
          const Color(0xFFD97706),
          Icons.sync,
        ),
      DiagramConnectionStatus.disconnected => (
          t('app.offline'),
          const Color(0xFFD97706),
          Icons.cloud_off,
        ),
      DiagramConnectionStatus.error => (
          t('app.backendUnreachable'),
          const Color(0xFFEF4444),
          Icons.error_outline,
        ),
      DiagramConnectionStatus.connected => (
          t('toolbar.connected'),
          const Color(0xFF16A34A),
          Icons.cloud_done,
        ),
    };
    return Align(
      alignment: Alignment.topCenter,
      child: Material(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(color: color),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
