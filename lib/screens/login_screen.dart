// Log In screen (task 3.3): username/password against POST /auth/login.
// On success the session JWT and username are stored and the user
// continues to the intended destination (`?next=` carried by the router)
// or the Dashboard. On failure the backend's error message is shown and
// the entered fields are preserved. Connectivity failures surface as a
// retry-able state instead of a credential error (design D7).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api/api_client.dart';
import '../auth/session.dart';
import '../i18n/app_i18n.dart';
import '../i18n/locale_provider.dart';
import '../widgets/app_drawer.dart';

enum LoginPhase { idle, submitting, backendUnreachable }

class LoginScreen extends ConsumerStatefulWidget {
  final String? next;

  const LoginScreen({super.key, this.next});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  LoginPhase _phase = LoginPhase.idle;
  String? _errorMessage;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _phase = LoginPhase.submitting;
      _errorMessage = null;
    });

    final client = ref.read(apiClientProvider);
    final result = await client.login(
      _usernameController.text.trim(),
      _passwordController.text,
    );

    if (!mounted) return;
    if (result.ok && result.token != null) {
      await ref.read(sessionProvider.notifier).applyAuthSuccess(
            result.token!,
            username: result.username ?? _usernameController.text.trim(),
          );
      if (!mounted) return;
      final target = widget.next != null && widget.next!.startsWith('/')
          ? widget.next!
          : '/dashboard';
      context.go(target);
      return;
    }
    setState(() {
      // Connectivity failures (status sentinel -1, no backend message)
      // surface as the retry-able backend-unreachable state (design D7).
      if (result.status == -1 && result.message == null) {
        _phase = LoginPhase.backendUnreachable;
      } else {
        _phase = LoginPhase.idle;
        _errorMessage = result.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    String t(String key, {Map<String, String?> params = const {}}) =>
        locale.t(key, params: params);

    final isBusy = _phase == LoginPhase.submitting;
    final backendUnreachable = _phase == LoginPhase.backendUnreachable;

    return Scaffold(
      key: const ValueKey('login-screen'),
      drawer: const AppDrawer(),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    t('auth.loginTitle'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 16),
                  // Backend messages surface verbatim (spec: "the error
                  // returned by the backend").
                  if (backendUnreachable) ...[
                    Text(
                      t('app.backendUnreachable'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFD97706)),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      key: const ValueKey('login-retry'),
                      onPressed: _submit,
                      child: Text(t('app.retryLogin')),
                    ),
                    const SizedBox(height: 8),
                  ] else if (_errorMessage != null)
                    Text(
                      _errorMessage!,
                      key: const ValueKey('login-error'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFEF4444)),
                    ),
                  const SizedBox(height: 8),
                  TextFormField(
                    key: const ValueKey('login-username'),
                    controller: _usernameController,
                    decoration: InputDecoration(
                      labelText: t('auth.usernamePlaceholder'),
                      border: const OutlineInputBorder(),
                    ),
                    enabled: !isBusy,
                    textInputAction: TextInputAction.next,
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? t('auth.usernamePlaceholder') : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('login-password'),
                    controller: _passwordController,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: t('auth.passwordPlaceholder'),
                      border: const OutlineInputBorder(),
                    ),
                    enabled: !isBusy,
                    validator: (v) =>
                        (v == null || v.isEmpty) ? t('auth.passwordPlaceholder') : null,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const ValueKey('login-submit'),
                    onPressed: isBusy ? null : _submit,
                    child: isBusy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(t('auth.loginSubmit')),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: isBusy ? null : () => context.go('/signup'),
                    child: Text.rich(
                      TextSpan(
                        text: t('auth.loginLinkPrefix'),
                        children: [
                          TextSpan(
                            text: ' ${t('auth.loginLinkText')}',
                            style: const TextStyle(
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
