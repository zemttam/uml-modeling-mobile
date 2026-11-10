// Sign Up screen (task 3.4): username/password against POST /auth/signup,
// mirroring the web's post-signup behavior — the returned JWT is stored and
// the user proceeds to the Dashboard (or the pending deep-linked project
// via `?next=`). Backend errors are displayed and the account is not
// created when the username is taken.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api/api_client.dart';
import '../auth/session.dart';
import '../i18n/app_i18n.dart';
import '../i18n/locale_provider.dart';
import '../widgets/app_drawer.dart';

class SignupScreen extends ConsumerStatefulWidget {
  final String? next;

  const SignupScreen({super.key, this.next});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _submitting = false;
  String? _errorMessage;
  bool _backendUnreachable = false;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _errorMessage = null;
      _backendUnreachable = false;
    });

    final client = ref.read(apiClientProvider);
    final result = await client.signup(
      _usernameController.text.trim(),
      _passwordController.text,
    );

    if (!mounted) return;
    if (result.ok && result.token != null) {
      // Web parity: signup success logs the user in with the returned JWT.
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
      _submitting = false;
      // Connectivity failures surface as the retry-able state (design D7).
      _backendUnreachable = result.status == -1 && result.message == null;
      _errorMessage = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    String t(String key, {Map<String, String?> params = const {}}) =>
        locale.t(key, params: params);

    return Scaffold(
      key: const ValueKey('signup-screen'),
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
                    t('auth.signupTitle'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 16),
                  if (_backendUnreachable) ...[
                    Text(
                      t('app.backendUnreachable'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFD97706)),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      key: const ValueKey('signup-retry'),
                      onPressed: _submit,
                      child: Text(t('app.retryLogin')),
                    ),
                    const SizedBox(height: 8),
                  ] else if (_errorMessage != null)
                    Text(
                      _errorMessage!,
                      key: const ValueKey('signup-error'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFEF4444)),
                    ),
                  const SizedBox(height: 8),
                  TextFormField(
                    key: const ValueKey('signup-username'),
                    controller: _usernameController,
                    decoration: InputDecoration(
                      labelText: t('auth.usernamePlaceholder'),
                      border: const OutlineInputBorder(),
                    ),
                    enabled: !_submitting,
                    textInputAction: TextInputAction.next,
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? t('auth.usernamePlaceholder') : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('signup-password'),
                    controller: _passwordController,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: t('auth.passwordPlaceholder'),
                      border: const OutlineInputBorder(),
                    ),
                    enabled: !_submitting,
                    validator: (v) =>
                        (v == null || v.isEmpty) ? t('auth.passwordPlaceholder') : null,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const ValueKey('signup-submit'),
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(t('auth.signupSubmit')),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed:
                        _submitting ? null : () => context.go('/login'),
                    child: Text.rich(
                      TextSpan(
                        text: t('auth.signupLinkPrefix'),
                        children: [
                          TextSpan(
                            text: ' ${t('auth.signupLinkText')}',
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
