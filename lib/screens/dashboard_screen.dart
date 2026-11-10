// Dashboard (task 6.1): "Welcome <username>" title, the read-only
// "Projects created" list from GET /projects, and a tap-opening Project
// screen. No creation, import, rename, or delete affordances exist.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api/api_client.dart';
import '../api/api_models.dart';
import '../auth/session.dart';
import '../i18n/app_i18n.dart';
import '../i18n/locale_provider.dart';
import '../widgets/app_drawer.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  List<Project>? _projects;
  String? _loadError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  Future<void> _loadProjects() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await ref.read(apiClientProvider).listProjects();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.ok) {
        _projects = result.projects;
      } else {
        // Keep any previous list visible; the error replaces the spinner.
        _projects ??= [];
        _loadError = result.message?.isNotEmpty == true
            ? result.message
            : null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    String t(String key, {Map<String, String?> params = const {}}) =>
        locale.t(key, params: params);
    final session = ref.watch(sessionProvider);
    final username = session.username ?? '';
    final projects = _projects;

    return Scaffold(
      key: const ValueKey('dashboard-screen'),
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: Text(t('dashboard.heading')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                child: Text(
                  t('app.welcomeTitle', params: {'username': username}),
                  key: const ValueKey('dashboard-welcome'),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Text(
                  t('app.projectsCreated'),
                  key: const ValueKey('dashboard-subtitle'),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant,
                      ),
                ),
              ),
              Expanded(
                child: _loading || projects == null
                    ? const Center(child: CircularProgressIndicator())
                    : _loadError != null
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_loadError!),
                                OutlinedButton(
                                  onPressed: _loadProjects,
                                  child: Text(t('app.retry')),
                                ),
                              ],
                            ),
                          )
                        : projects.isEmpty
                            ? Center(
                                child: Text(
                                  t('app.noProjects'),
                                  key: const ValueKey('dashboard-empty'),
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: _loadProjects,
                                child: ListView.builder(
                                  itemCount: projects.length,
                                  itemBuilder: (context, index) {
                                    final project = projects[index];
                                    return ListTile(
                                      key: ValueKey('project-tile-${project.id}'),
                                      leading: const Icon(
                                          Icons.schema_outlined),
                                      title: Text(project.name),
                                      onTap: () =>
                                          context.go('/project/${project.id}'),
                                    );
                                  },
                                ),
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
