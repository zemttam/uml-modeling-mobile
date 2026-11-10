// The app drawer (task 5.2): draggable from the left edge on every screen.
// Contains the language toggle at all times; the Logout button appears only
// while authenticated and clears the current environment's session.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session.dart';
import '../i18n/app_i18n.dart';
import '../i18n/locale_provider.dart';

class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final t = translateWith(locale);
    final session = ref.watch(sessionProvider);
    final theme = Theme.of(context);

    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                t('app.drawerLanguage'),
                style: theme.textTheme.titleMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SegmentedButton<AppLocale>(
                segments: [
                  ButtonSegment(
                    value: AppLocale.en,
                    label: Text(AppLocale.en.label),
                  ),
                  ButtonSegment(
                    value: AppLocale.es,
                    label: Text(AppLocale.es.label),
                  ),
                ],
                selected: {locale},
                onSelectionChanged: (selection) =>
                    ref.read(localeProvider.notifier).setLocale(selection.first),
              ),
            ),
            const Spacer(),
            if (session.isAuthenticated)
              Padding(
                padding: const EdgeInsets.all(12),
                child: OutlinedButton.icon(
                  key: const ValueKey('drawer-logout'),
                  icon: const Icon(Icons.logout),
                  label: Text(t('dashboard.logout')),
                  onPressed: () async {
                    await ref.read(sessionProvider.notifier).logout();
                    if (context.mounted) {
                      // Return to the login screen; web sessions for the
                      // same user are unaffected (stateless JWT backend).
                      ScaffoldMessenger.maybeOf(context)
                          ?.hideCurrentSnackBar();
                      Navigator.of(context).pop();
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
