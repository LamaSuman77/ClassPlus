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
import 'auth_controller.dart';
import 'google_sign_in_button.dart';
import 'validators.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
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

  String? get _emailError => _submitted ? validateEmail(_email.text) : null;
  String? get _passwordError => _submitted && _password.text.isEmpty ? 'Enter your password' : null;

  String _homeRoute() => ref.read(authControllerProvider).isAdmin ? '/admin' : '/lecturer';

  Future<void> _submit() async {
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (_emailError != null || _passwordError != null) return;
    setState(() => _loading = true);
    try {
      await ref.read(authControllerProvider.notifier).login(email: _email.text, password: _password.text);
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
      await ref.read(authControllerProvider.notifier).loginWithGoogle();
      if (mounted) context.go(_homeRoute());
    } on ApiException catch (e) {
      if (mounted && e.code != 'AUTH_CANCELED') setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final expired = ref.watch(authControllerProvider).sessionExpired;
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
              Semantics(header: true, child: const Text('Welcome back', style: AppText.titleLarge)),
              const SizedBox(height: AppSpace.s4),
              const Text('Log in as a teacher or system admin.', style: AppText.bodySecondary),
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
              ] else if (expired) ...[
                const InlineBanner(
                  kind: BannerKind.info,
                  title: 'You were logged out',
                  message: 'Your session expired. Please log in again.',
                ),
                const SizedBox(height: AppSpace.s16),
              ],
              LabeledField(
                fieldKey: const ValueKey('login-email'),
                label: 'Email',
                controller: _email,
                hint: 'name@university.edu',
                helper: 'Use your school or personal email',
                errorText: _emailError,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                enabled: !_busy,
                onChanged: (_) => _submitted ? setState(() {}) : null,
              ),
              const SizedBox(height: AppSpace.s16),
              PasswordField(
                fieldKey: const ValueKey('login-password'),
                controller: _password,
                helper: 'At least 8 characters',
                errorText: _passwordError,
                enabled: !_busy,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: AppSpace.s24),
              PrimaryButton(
                key: const ValueKey('login-submit'),
                label: 'Log in',
                loading: _loading,
                loadingLabel: 'Signing in…',
                onPressed: _busy ? null : _submit,
              ),
              const SizedBox(height: AppSpace.s16),
              const OrDivider(),
              const SizedBox(height: AppSpace.s16),
              GoogleSignInButton(
                key: const ValueKey('login-google'),
                label: 'Continue with Google',
                loading: _googleLoading,
                onPressed: _busy ? null : _signInWithGoogle,
              ),
              const SizedBox(height: AppSpace.s12),
              Center(
                child: TextButton(
                  onPressed: _busy ? null : () => context.pushReplacement('/signup'),
                  child: const Text('New here? Create an account'),
                ),
              ),
              const SizedBox(height: AppSpace.s24),
              _StudentShortcut(onTap: () => context.go('/join')),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudentShortcut extends StatelessWidget {
  const _StudentShortcut({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.brandTint,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Row(
            children: [
              const Icon(Icons.groups_outlined, color: AppColors.brand),
              const SizedBox(width: AppSpace.s12),
              Expanded(
                child: Text(
                  'Student? Join with a code, no account needed',
                  style: AppText.bodyStrong.copyWith(color: AppColors.brand),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.brand),
            ],
          ),
        ),
      ),
    );
  }
}
