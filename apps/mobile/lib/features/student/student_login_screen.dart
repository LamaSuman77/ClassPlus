import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../widgets/common.dart';
import '../../widgets/inline_banner.dart';
import '../../widgets/labeled_field.dart';
import '../../widgets/primary_button.dart';
import '../auth/auth_controller.dart';
import '../auth/google_sign_in_button.dart';
import '../auth/validators.dart';

class StudentLoginScreen extends ConsumerStatefulWidget {
  const StudentLoginScreen({super.key});

  @override
  ConsumerState<StudentLoginScreen> createState() => _StudentLoginScreenState();
}

class _StudentLoginScreenState extends ConsumerState<StudentLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _googleLoading = false;
  bool _submitted = false;
  ApiException? _error;

  bool get _busy => _loading || _googleLoading;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String _homeRoute() {
    final auth = ref.read(authControllerProvider);
    if (auth.isAdmin) return '/admin';
    if (auth.isTeacher) return '/lecturer';
    return '/student/home';
  }

  Future<void> _submit() async {
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (validateEmail(_email.text) != null || _password.text.isEmpty) return;
    setState(() => _loading = true);
    try {
      await ref.read(authControllerProvider.notifier).login(
            email: _email.text,
            password: _password.text,
            asStudent: true,
          );
      if (mounted) context.go(_homeRoute());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _error = null;
      _googleLoading = true;
    });
    try {
      await ref.read(authControllerProvider.notifier).loginWithGoogle(asStudent: true);
      if (mounted) context.go(_homeRoute());
    } on ApiException catch (e) {
      if (mounted && e.code != 'AUTH_CANCELED') setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      body: SafeArea(
        child: AutofillGroup(
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.s16),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: () => context.canPop() ? context.pop() : context.go('/'),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
              ),
              const AppLogo(size: 40),
              const SizedBox(height: AppSpace.s16),
              Semantics(header: true, child: const Text('Student login', style: AppText.titleLarge)),
              const SizedBox(height: AppSpace.s4),
              const Text('Save your class & test history and favorite questions.', style: AppText.bodySecondary),
              const SizedBox(height: AppSpace.s20),
              if (error != null) ...[
                InlineBanner(
                  kind: error.isNetwork ? BannerKind.offline : BannerKind.error,
                  title: error.code == 'INVALID_CREDENTIALS' ? 'Incorrect email or password' : "Couldn't log in",
                  message: error.code == 'INVALID_CREDENTIALS' ? 'Check your details and try again.' : error.message,
                  actionLabel: 'Retry',
                  onAction: _busy ? null : _submit,
                ),
                const SizedBox(height: AppSpace.s16),
              ],
              LabeledField(
                fieldKey: const ValueKey('student-login-email'),
                label: 'Email',
                controller: _email,
                hint: 'student@university.edu',
                errorText: _submitted ? validateEmail(_email.text) : null,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                enabled: !_busy,
                onChanged: (_) => _submitted ? setState(() {}) : null,
              ),
              const SizedBox(height: AppSpace.s16),
              PasswordField(
                fieldKey: const ValueKey('student-login-password'),
                controller: _password,
                errorText: _submitted && _password.text.isEmpty ? 'Enter your password' : null,
                enabled: !_busy,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: AppSpace.s24),
              PrimaryButton(
                key: const ValueKey('student-login-submit'),
                label: 'Log in as Student',
                loading: _loading,
                loadingLabel: 'Signing in…',
                onPressed: _busy ? null : _submit,
              ),
              const SizedBox(height: AppSpace.s16),
              const OrDivider(),
              const SizedBox(height: AppSpace.s16),
              GoogleSignInButton(
                key: const ValueKey('student-login-google'),
                label: 'Continue with Google',
                loading: _googleLoading,
                onPressed: _busy ? null : _signInWithGoogle,
              ),
              const SizedBox(height: AppSpace.s12),
              Center(
                child: TextButton(
                  onPressed: _busy ? null : () => context.pushReplacement('/student/signup'),
                  child: const Text('New student? Create an account'),
                ),
              ),
              Center(
                child: TextButton(
                  onPressed: _busy ? null : () => context.go('/join'),
                  child: const Text('Or join a session without an account'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

